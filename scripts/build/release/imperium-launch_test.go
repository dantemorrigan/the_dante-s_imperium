package main

import (
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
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

func TestLanguagePackArgumentIsOptInAndSingle(t *testing.T) {
	folder := t.TempDir()
	path := filepath.Join(folder, "Русский пакет & друзья.big")
	data := []byte{'B', 'I', 'G', 'F', 32, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 31}
	data = append(data, make([]byte, 16)...)
	if err := os.WriteFile(path, data, 0600); err != nil {
		t.Fatal(err)
	}
	settings := launcherSettings{UILanguage: "ru", GameLanguage: "en", Generals: folder, ZeroHour: folder, Pack: path}
	args, err := launcherArgs(settings)
	if err != nil || len(args) != 4 {
		t.Fatalf("English must not mount the pack even with Russian launcher: %q, %v", args, err)
	}
	settings.GameLanguage, settings.UILanguage = "ru", "en"
	args, err = launcherArgs(settings)
	if err != nil || len(args) != 6 || args[4] != "-imperium-language-pack" || args[5] != path {
		t.Fatalf("expected literal absolute argument for Russian game: %q, %v", args, err)
	}
	if err := os.WriteFile(path, []byte("not-a-big-archive"), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := launcherArgs(settings); err == nil {
		t.Fatal("invalid archive accepted")
	}
}

func TestLauncherSettingsPersistChoiceAndNotLaunchIntent(t *testing.T) {
	dir := t.TempDir()
	settings := launcherSettings{UILanguage: "ru", GameLanguage: "en", Launch: true}
	if err := saveLauncherSettings(dir, settings); err != nil {
		t.Fatal(err)
	}
	settings.UILanguage = "en"
	if err := saveLauncherSettings(dir, settings); err != nil {
		t.Fatal(err)
	}
	loaded := loadLauncherSettings(t.TempDir(), dir)
	if loaded.UILanguage != "en" || loaded.GameLanguage != "en" || loaded.Launch {
		t.Fatalf("unexpected persisted result: %+v", loaded)
	}
}

func TestLauncherScriptFitsWindowsCommandLine(t *testing.T) {
	const overhead = 100
	if got := len(encodedPowerShell(windowsLauncherForm)) + overhead; got >= 32767 {
		t.Fatalf("encoded launcher too long for Windows: %d", got)
	}
}

func TestDownloadRussianPackVerifiesSizeHashAndHeader(t *testing.T) {
	payload := []byte{'B', 'I', 'G', 'F', 32, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 31}
	payload = append(payload, make([]byte, 16)...)
	goodSHA := fmt.Sprintf("%x", sha256.Sum256(payload))
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write(payload)
	}))
	defer srv.Close()

	dir := t.TempDir()
	dest := filepath.Join(dir, russianPackName)
	if err := downloadRussianPackFrom(srv.Client(), srv.URL, int64(len(payload)), "0000", dest); err == nil {
		t.Fatal("mismatched SHA-256 was accepted")
	}
	if _, err := os.Stat(dest); !os.IsNotExist(err) {
		t.Fatal("failed download left destination file behind")
	}
	if err := downloadRussianPackFrom(srv.Client(), srv.URL, int64(len(payload)), goodSHA, dest); err != nil {
		t.Fatalf("valid download failed: %v", err)
	}
	loaded := loadLauncherSettings(t.TempDir(), dir)
	if loaded.Pack != dest {
		t.Fatalf("expected auto-detected default pack %q, got %q", dest, loaded.Pack)
	}
}
