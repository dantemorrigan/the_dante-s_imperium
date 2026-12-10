// SPDX-License-Identifier: GPL-3.0-only
// Unpack an already publisher-verified Imperium ZIP into a private directory.
package main

import (
	"archive/zip"
	"errors"
	"fmt"
	"io"
	"os"
	"path"
	"strings"
)

const bundleName = "Imperium Zero Hour.app"
const archiveLimit = 750 * 1024 * 1024

type extractEntry struct {
	z          *zip.File
	name, link string
}

func validZIPPath(name string) bool {
	if name == "" || len(name) > 1024 || path.Clean(name) != name || strings.HasPrefix(name, "/") {
		return false
	}
	for _, part := range strings.Split(name, "/") {
		if part == "" || part == "." || part == ".." {
			return false
		}
		for _, c := range part {
			// Distribution bundle paths are ASCII. Reject case/Unicode filesystem
			// aliases and Windows-style escapes rather than normalizing them.
			if c < 32 || c > 126 || c == ':' || c == '\\' {
				return false
			}
		}
	}
	return true
}

func contentsForInstall(files []*zip.File) ([]extractEntry, error) {
	if len(files) == 0 || len(files) > 8192 {
		return nil, errors.New("invalid number of ZIP entries")
	}
	cases := make(map[string]string)
	entries := make(map[string]extractEntry)
	var out []extractEntry
	var total uint64
	for _, z := range files {
		name := strings.TrimSuffix(z.Name, "/")
		if !validZIPPath(name) || z.Flags&1 != 0 {
			return nil, fmt.Errorf("unsafe ZIP entry: %q", name)
		}
		mode := z.Mode()
		if name == "__MACOSX" || strings.HasPrefix(name, "__MACOSX/") {
			// AppleDouble metadata is not executable or part of the signed tree.
			continue
		}
		if name == "Unlock-Imperium.sh" || name == "START-MAC.txt" {
			if !mode.IsRegular() {
				return nil, errors.New("unexpected auxiliary entry type")
			}
			// Do not install or run the manual download instructions or script.
			continue
		}
		if name != bundleName && !strings.HasPrefix(name, bundleName+"/Contents/") && name != bundleName+"/Contents" {
			return nil, fmt.Errorf("unexpected ZIP entry: %q", name)
		}
		if (name == bundleName || name == bundleName+"/Contents") && !mode.IsDir() {
			return nil, errors.New("expected bundle directories")
		}
		if _, seen := entries[name]; seen {
			return nil, fmt.Errorf("duplicate ZIP entry: %q", name)
		}
		for part := name; part != "."; part = path.Dir(part) {
			fold := strings.ToLower(part)
			if prev, exists := cases[fold]; exists && prev != part {
				return nil, fmt.Errorf("case-insensitive ZIP collision: %q and %q", prev, part)
			}
			cases[fold] = part
		}
		if z.UncompressedSize64 > archiveLimit-total || z.UncompressedSize64 > 256*1024*1024 {
			return nil, errors.New("archive expands beyond installation limits")
		}
		total += z.UncompressedSize64
		e := extractEntry{z: z, name: name}
		switch {
		case mode.IsDir(), mode.IsRegular():
		case mode.Type() == os.ModeSymlink:
			if z.UncompressedSize64 > 1024 {
				return nil, errors.New("invalid bundle symbolic link")
			}
			read, err := z.Open()
			if err != nil {
				return nil, err
			}
			value, err := io.ReadAll(io.LimitReader(read, 1025))
			closeErr := read.Close()
			if err != nil || closeErr != nil || uint64(len(value)) != z.UncompressedSize64 {
				return nil, errors.New("could not read bundle symbolic link")
			}
			e.link = string(value)
			target := path.Join(path.Dir(name), e.link)
			if e.link == "" || strings.HasPrefix(e.link, "/") || !validZIPPath(target) ||
				!strings.HasPrefix(target, bundleName+"/Contents/") {
				return nil, errors.New("bundle symbolic link leaves Contents")
			}
			for _, c := range e.link {
				if c < 32 || c > 126 || c == ':' || c == '\\' {
					return nil, errors.New("invalid bundle symbolic link target")
				}
			}
		default:
			return nil, fmt.Errorf("unsupported ZIP entry type: %q", name)
		}
		out = append(out, e)
		entries[name] = e
	}
	for _, e := range out {
		for parent := path.Dir(e.name); parent != "."; parent = path.Dir(parent) {
			if other, ok := entries[parent]; ok && !other.z.Mode().IsDir() {
				return nil, errors.New("file or symbolic link used as ZIP directory")
			}
		}
		if e.link != "" {
			seen := map[string]bool{e.name: true}
			cur := e
			for cur.link != "" {
				target := path.Join(path.Dir(cur.name), cur.link)
				next, ok := entries[target]
				if !ok || seen[target] {
					return nil, errors.New("unresolved or cyclic bundle symbolic link")
				}
				seen[target] = true
				cur = next
			}
		}
	}
	for _, file := range []string{"Contents/Info.plist", "Contents/MacOS/ImperiumLauncher", "Contents/Resources/ImperiumReleaseTag.txt", "Contents/_CodeSignature/CodeResources"} {
		e, ok := entries[bundleName+"/"+file]
		if !ok || !e.z.Mode().IsRegular() {
			return nil, fmt.Errorf("missing required bundle file: %q", file)
		}
	}
	return out, nil
}

func extract(archive, target string) error {
	z, err := zip.OpenReader(archive)
	if err != nil {
		return err
	}
	defer z.Close()
	entries, err := contentsForInstall(z.File)
	if err != nil {
		return err
	}
	root, err := os.OpenRoot(target)
	if err != nil {
		return err
	}
	defer root.Close()
	if err := root.Mkdir(bundleName, 0755); err != nil {
		return err
	}
	for _, e := range entries {
		if e.link != "" {
			continue
		}
		if e.z.Mode().IsDir() {
			if err := root.MkdirAll(e.name, 0755); err != nil {
				return err
			}
			continue
		}
		if err := root.MkdirAll(path.Dir(e.name), 0755); err != nil {
			return err
		}
		r, err := e.z.Open()
		if err != nil {
			return err
		}
		mode := os.FileMode(0644)
		if e.z.Mode().Perm()&0111 != 0 {
			mode = 0755
		}
		w, err := root.OpenFile(e.name, os.O_WRONLY|os.O_CREATE|os.O_EXCL, mode)
		if err != nil {
			r.Close()
			return err
		}
		n, copyErr := io.Copy(w, io.LimitReader(r, int64(e.z.UncompressedSize64)+1))
		readErr, writeErr := r.Close(), w.Close()
		if copyErr != nil || readErr != nil || writeErr != nil || n != int64(e.z.UncompressedSize64) {
			return fmt.Errorf("incomplete ZIP entry: %q", e.name)
		}
	}
	for _, e := range entries {
		if e.link == "" {
			continue
		}
		if err := root.MkdirAll(path.Dir(e.name), 0755); err != nil {
			return err
		}
		if err := root.Symlink(e.link, e.name); err != nil {
			return err
		}
	}
	return nil
}

func main() {
	if len(os.Args) != 3 {
		fmt.Fprintln(os.Stderr, "usage: ImperiumUpdateExtract verified.zip empty-private-directory")
		os.Exit(2)
	}
	if err := extract(os.Args[1], os.Args[2]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
