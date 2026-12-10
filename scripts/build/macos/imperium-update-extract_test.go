// SPDX-License-Identifier: GPL-3.0-only
package main

import (
	"archive/zip"
	"os"
	"path/filepath"
	"testing"
)

type testZIPEntry struct {
	name string
	body string
	mode os.FileMode
}

func makeTestZIP(t *testing.T, extra ...testZIPEntry) string {
	t.Helper()
	p := filepath.Join(t.TempDir(), "fixture.zip")
	f, err := os.Create(p)
	if err != nil {
		t.Fatal(err)
	}
	z := zip.NewWriter(f)
	entries := append([]testZIPEntry{
		{bundleName + "/Contents/Info.plist", "fixture", 0644},
		{bundleName + "/Contents/MacOS/ImperiumLauncher", "fixture", 0755},
		{bundleName + "/Contents/Resources/ImperiumReleaseTag.txt", "v1.1.1", 0644},
		{bundleName + "/Contents/_CodeSignature/CodeResources", "fixture", 0644},
	}, extra...)
	for _, e := range entries {
		h := &zip.FileHeader{Name: e.name}
		h.SetMode(e.mode)
		w, err := z.CreateHeader(h)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := w.Write([]byte(e.body)); err != nil {
			t.Fatal(err)
		}
	}
	if err := z.Close(); err != nil {
		t.Fatal(err)
	}
	if err := f.Close(); err != nil {
		t.Fatal(err)
	}
	return p
}

func TestValidBundleWithInternalLink(t *testing.T) {
	archive := makeTestZIP(t,
		testZIPEntry{bundleName + "/Contents/Resources/run.sh", "run", 0755},
		testZIPEntry{bundleName + "/Contents/MacOS/run.sh", "../Resources/run.sh", os.ModeSymlink | 0755},
		testZIPEntry{"__MACOSX/metadata", "not copied", 0644},
		testZIPEntry{"Unlock-Imperium.sh", "not copied", 0755})
	out := t.TempDir()
	if err := extract(archive, out); err != nil {
		t.Fatal(err)
	}
	b, err := os.ReadFile(filepath.Join(out, bundleName, "Contents/MacOS/run.sh"))
	if err != nil || string(b) != "run" {
		t.Fatalf("internal link: %q, %v", b, err)
	}
	for _, omitted := range []string{"__MACOSX", "Unlock-Imperium.sh"} {
		if _, err := os.Stat(filepath.Join(out, omitted)); !os.IsNotExist(err) {
			t.Fatalf("%s was extracted", omitted)
		}
	}
}

func TestRejectUnsafeLayout(t *testing.T) {
	for name, extra := range map[string][]testZIPEntry{
		"parent path":     {{bundleName + "/Contents/../../outside", "invalid", 0644}},
		"escaped link":    {{bundleName + "/Contents/MacOS/run.sh", "../../../outside", os.ModeSymlink | 0755}},
		"duplicate entry": {{bundleName + "/Contents/Info.plist", "duplicate", 0644}},
		"case alias":      {{bundleName + "/contents/MacOS/run.sh", "alias", 0644}},
		"foreign root":    {{"Unrelated.app/Contents/Info.plist", "invalid", 0644}},
		"symlink cycle": {
			{bundleName + "/Contents/MacOS/first", "second", os.ModeSymlink | 0755},
			{bundleName + "/Contents/MacOS/second", "first", os.ModeSymlink | 0755},
		},
	} {
		t.Run(name, func(t *testing.T) {
			out := t.TempDir()
			if err := extract(makeTestZIP(t, extra...), out); err == nil {
				t.Fatal("unsafe ZIP accepted")
			}
			entries, err := os.ReadDir(out)
			if err != nil || len(entries) != 0 {
				t.Fatal("failed ZIP wrote staging files")
			}
		})
	}
}
