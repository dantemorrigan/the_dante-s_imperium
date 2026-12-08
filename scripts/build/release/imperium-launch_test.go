package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"testing"
)

func TestPackMarkerRequiresAllMapFiles(t *testing.T) {
	maps := t.TempDir()
	names := make([]string, packMapCount)
	for i := range names {
		name := fmt.Sprintf("Map %d", i)
		names[i] = name
		dir := filepath.Join(maps, name)
		if err := os.Mkdir(dir, 0755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, name+".map"), []byte("fixture"), 0644); err != nil {
			t.Fatal(err)
		}
	}
	marker := filepath.Join(maps, ".imperium-quickmatch-"+packSHA)
	if err := os.WriteFile(marker, []byte("QuickMatch map pack installed\n"), 0644); err != nil {
		t.Fatal(err)
	}
	if packInstalled(maps, marker) {
		t.Fatal("legacy marker without a map inventory was accepted")
	}
	manifest, err := json.Marshal(names)
	if err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(marker, manifest, 0644); err != nil {
		t.Fatal(err)
	}
	if !packInstalled(maps, marker) {
		t.Fatal("complete pack was not found")
	}
	if err = os.Remove(filepath.Join(maps, names[0], names[0]+".map")); err != nil {
		t.Fatal(err)
	}
	if packInstalled(maps, marker) {
		t.Fatal("present marker hid a missing map")
	}
}

func TestWindowsMapsDirUsesEngineProfile(t *testing.T) {
	docs := filepath.Join(t.TempDir(), "OneDrive", "Dokumente")
	profile := func(leaf *string) string {
		t.Helper()
		b, err := json.Marshal(map[string]any{"documents": docs, "leaf": leaf})
		if err != nil {
			t.Fatal(err)
		}
		return string(b)
	}
	custom := "Die Stunde Null-Daten"
	for _, tc := range []struct {
		leaf *string
		want string
	}{
		{nil, "Command and Conquer Generals Zero Hour Data"},
		{&custom, custom},
	} {
		got, err := windowsMapsDir(profile(tc.leaf))
		if want := filepath.Join(docs, tc.want, "Maps"); err != nil || got != want {
			t.Fatalf("got %q, %v; want %q", got, err, want)
		}
	}
	invalid := ".."
	if _, err := windowsMapsDir(profile(&invalid)); err == nil {
		t.Fatal("invalid Windows user data folder was accepted")
	}
}
