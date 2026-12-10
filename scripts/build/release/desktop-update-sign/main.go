// SPDX-License-Identifier: GPL-3.0-only
// Sign the exact release payload accepted by the Imperium desktop launchers.
package main

import (
	"crypto/ed25519"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"strings"
)

var versionTag = regexp.MustCompile(`^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$`)

func payload(tag, archive string) ([]byte, error) {
	name := filepath.Base(archive)
	switch name {
	case "Imperium-Zero-Hour-macOS-arm64.zip", "Imperium-Zero-Hour-macOS-arm64-Firestorm.zip", "Imperium-Zero-Hour-Windows-x64.zip":
	default:
		return nil, errors.New("unexpected desktop release asset name")
	}
	if len(tag) > 100 || !versionTag.MatchString(tag) {
		return nil, errors.New("invalid release tag")
	}
	f, err := os.Open(archive)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	fi, err := f.Stat()
	if err != nil || !fi.Mode().IsRegular() || fi.Size() <= 0 {
		return nil, errors.New("archive must be a nonempty regular file")
	}
	digest := sha256.New()
	size, err := io.Copy(digest, f)
	if err != nil || size != fi.Size() {
		return nil, errors.New("archive could not be hashed completely")
	}
	return []byte(fmt.Sprintf("Imperium Desktop Update v1\n%s\n%s\n%d\n%x\n", tag, name, size, digest.Sum(nil))), nil
}

func readKey(path string) (ed25519.PrivateKey, error) {
	info, err := os.Lstat(path)
	if err != nil || !info.Mode().IsRegular() || info.Mode().Perm()&0077 != 0 || info.Size() > 256 {
		return nil, errors.New("publisher key must be a private regular file (chmod 600)")
	}
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	p, err := base64.StdEncoding.DecodeString(strings.TrimSpace(string(raw)))
	if err != nil || len(p) != ed25519.PrivateKeySize {
		return nil, errors.New("invalid publisher key")
	}
	derived := ed25519.NewKeyFromSeed(p[:ed25519.SeedSize])
	if !derived.Equal(ed25519.PrivateKey(p)) {
		return nil, errors.New("inconsistent publisher key")
	}
	return derived, nil
}

func writeNew(path string, data []byte, perm os.FileMode) error {
	f, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, perm)
	if err != nil {
		return err
	}
	if _, err = f.Write(data); err == nil {
		err = f.Sync()
	}
	closeErr := f.Close()
	if err == nil {
		err = closeErr
	}
	if err != nil {
		_ = os.Remove(path)
	}
	return err
}

func run() error {
	if len(os.Args) < 2 {
		return errors.New("usage: desktop-update-sign {keygen|public|sign|verify} [flags]")
	}
	f := flag.NewFlagSet(os.Args[1], flag.ContinueOnError)
	key := f.String("key", "", "private publisher key path")
	pub := f.String("public", "", "pinned public key, base64")
	tag := f.String("tag", "", "release version tag")
	if err := f.Parse(os.Args[2:]); err != nil {
		return err
	}
	switch os.Args[1] {
	case "keygen":
		if *key == "" || f.NArg() != 0 {
			return errors.New("keygen needs -key")
		}
		public, private, err := ed25519.GenerateKey(rand.Reader)
		if err != nil {
			return err
		}
		if err := writeNew(*key, []byte(base64.StdEncoding.EncodeToString(private)+"\n"), 0600); err != nil {
			return err
		}
		fmt.Println(base64.StdEncoding.EncodeToString(public))
	case "public", "sign":
		p, err := readKey(*key)
		if err != nil {
			return err
		}
		if os.Args[1] == "public" {
			fmt.Println(base64.StdEncoding.EncodeToString(p.Public().(ed25519.PublicKey)))
			return nil
		}
		if f.NArg() == 0 {
			return errors.New("sign needs at least one ZIP")
		}
		for _, archive := range f.Args() {
			message, err := payload(*tag, archive)
			if err != nil {
				return err
			}
			sig := ed25519.Sign(p, message)
			if err := writeNew(archive+".ed25519", []byte(base64.StdEncoding.EncodeToString(sig)+"\n"), 0644); err != nil {
				return err
			}
		}
	case "verify":
		public, err := base64.StdEncoding.DecodeString(strings.TrimSpace(*pub))
		if err != nil || len(public) != ed25519.PublicKeySize || f.NArg() == 0 {
			return errors.New("verify needs a valid -public and at least one ZIP")
		}
		for _, archive := range f.Args() {
			message, err := payload(*tag, archive)
			if err != nil {
				return err
			}
			raw, err := os.ReadFile(archive + ".ed25519")
			if err != nil || len(raw) > 128 {
				return errors.New("signature is not available")
			}
			sig, err := base64.StdEncoding.DecodeString(strings.TrimSpace(string(raw)))
			if err != nil || !ed25519.Verify(public, message, sig) {
				return errors.New("publisher signature mismatch")
			}
			fmt.Println("Publisher signature verified:", filepath.Base(archive))
		}
	default:
		return errors.New("unknown command")
	}
	return nil
}

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, "desktop-update-sign:", err)
		os.Exit(1)
	}
}
