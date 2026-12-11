package main

import (
	"archive/zip"
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"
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
	settings := launcherSettings{UILanguage: "ru", GameLanguage: "en", Launch: true, ControlProfile: "classic"}
	if err := saveLauncherSettings(dir, settings); err != nil {
		t.Fatal(err)
	}
	settings.UILanguage = "en"
	if err := saveLauncherSettings(dir, settings); err != nil {
		t.Fatal(err)
	}
	loaded := loadLauncherSettings(t.TempDir(), dir)
	if loaded.UILanguage != "en" || loaded.GameLanguage != "en" || loaded.ControlProfile != "classic" || loaded.Launch {
		t.Fatalf("unexpected persisted result: %+v", loaded)
	}
}

func TestLauncherControlProfileArgument(t *testing.T) {
	dir := t.TempDir()
	validBig := append([]byte{'B', 'I', 'G', 'F', 32, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 31}, make([]byte, 16)...)
	for _, name := range ofsRequiredArchives {
		if err := os.WriteFile(filepath.Join(dir, name), validBig, 0600); err != nil {
			t.Fatal(err)
		}
	}
	for _, mod := range []bool{false, true} {
		for _, profile := range []string{"", "modern", "classic", "invalid"} {
			settings := launcherSettings{ControlProfile: profile, OFSEnabled: mod, OFSPath: dir}
			args, err := launcherArgs(settings)
			if err != nil {
				t.Fatalf("profile %q, mod %t: %v", profile, mod, err)
			}
			got := strings.Count(strings.Join(args, " "), "-imperium-control-profile classic")
			want := 0
			if profile == "classic" {
				want = 1
			}
			if got != want {
				t.Fatalf("profile %q, mod %t: got %q", profile, mod, args)
			}
		}
	}
}

func TestLauncherScriptFitsWindowsCommandLine(t *testing.T) {
	const overhead = 100
	cmd, _, err := packedLauncherCommand(windowsLauncherForm, nil)
	if err != nil {
		t.Fatal(err)
	}
	if got := len(cmd) + overhead; got >= 32767 {
		t.Fatalf("encoded launcher too long for Windows: %d", got)
	}
}

func TestSafeZipPathRejectsTraversal(t *testing.T) {
	for _, n := range []string{"../evil", "a/../../evil", "/abs", "C:\\x", "a\\b", "", "./x", "a/./b"} {
		if safeZipPath(n) {
			t.Fatalf("accepted %q", n)
		}
	}
	for _, n := range []string{"Generals/INI.big", "Zero Hour/Data/INIZH.big", "dir/", "a/b/c.txt"} {
		if !safeZipPath(n) {
			t.Fatalf("rejected %q", n)
		}
	}
}

func TestExtractGameZipAndDetectDirs(t *testing.T) {
	var buf bytes.Buffer
	zw := zip.NewWriter(&buf)
	for name, data := range map[string]string{
		"CNC/Generals/INI.big":              "gen",
		"CNC/Zero Hour/INIZH.big":           "zh",
		"CNC/Zero Hour/Data/Scripts/AI.ini": "x",
	} {
		w, err := zw.Create(name)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := w.Write([]byte(data)); err != nil {
			t.Fatal(err)
		}
	}
	if err := zw.Close(); err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	archive := filepath.Join(dir, gamePackName)
	if err := os.WriteFile(archive, buf.Bytes(), 0644); err != nil {
		t.Fatal(err)
	}
	root := filepath.Join(dir, "Game")
	if err := extractGameZip(archive, root, nil); err != nil {
		t.Fatalf("extract: %v", err)
	}
	gen, zh := detectGameDirs(root)
	if gen != filepath.Join(root, "CNC", "Generals") || zh != filepath.Join(root, "CNC", "Zero Hour") {
		t.Fatalf("detect got %q / %q", gen, zh)
	}
}

func TestExtractGameZipRejectsTraversalEntry(t *testing.T) {
	var buf bytes.Buffer
	zw := zip.NewWriter(&buf)
	w, err := zw.Create("../evil.txt")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := w.Write([]byte("x")); err != nil {
		t.Fatal(err)
	}
	if err := zw.Close(); err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	archive := filepath.Join(dir, gamePackName)
	if err := os.WriteFile(archive, buf.Bytes(), 0644); err != nil {
		t.Fatal(err)
	}
	if err := extractGameZip(archive, filepath.Join(dir, "Game"), nil); err == nil {
		t.Fatal("traversal entry was accepted")
	}
}

func TestGameDownloadResumesPartialFile(t *testing.T) {
	payload := make([]byte, 8192)
	for i := range payload {
		payload[i] = byte(i * 7)
	}
	sum := fmt.Sprintf("%x", sha256.Sum256(payload))
	var sawRange string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if rng := r.Header.Get("Range"); strings.HasPrefix(rng, "bytes=") {
			var off int64
			fmt.Sscanf(rng, "bytes=%d-", &off)
			sawRange = rng
			w.Header().Set("Content-Range", fmt.Sprintf("bytes %d-%d/%d", off, len(payload)-1, len(payload)))
			w.WriteHeader(http.StatusPartialContent)
			_, _ = w.Write(payload[off:])
			return
		}
		_, _ = w.Write(payload)
	}))
	defer srv.Close()
	dir := t.TempDir()
	dst := filepath.Join(dir, gamePackName)
	if err := os.WriteFile(dst+".part", payload[:1000], 0644); err != nil {
		t.Fatal(err)
	}
	link := func() (string, error) { return srv.URL, nil }
	if err := downloadGameArchiveWith(srv.Client(), link, int64(len(payload)), sum, dst, nil); err != nil {
		t.Fatalf("resume download failed: %v", err)
	}
	if sawRange != "bytes=1000-" {
		t.Fatalf("expected resume Range, got %q", sawRange)
	}
	got, err := os.ReadFile(dst)
	if err != nil || !bytes.Equal(got, payload) {
		t.Fatal("resumed archive bytes differ")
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
	if err := downloadRussianPackFrom(srv.Client(), srv.URL, int64(len(payload)), "0000", dest, nil); err == nil {
		t.Fatal("mismatched SHA-256 was accepted")
	}
	if _, err := os.Stat(dest); !os.IsNotExist(err) {
		t.Fatal("failed download left destination file behind")
	}
	if err := downloadRussianPackFrom(srv.Client(), srv.URL, int64(len(payload)), goodSHA, dest, nil); err != nil {
		t.Fatalf("valid download failed: %v", err)
	}
	loaded := loadLauncherSettings(t.TempDir(), dir)
	if loaded.Pack != dest {
		t.Fatalf("expected auto-detected default pack %q, got %q", dest, loaded.Pack)
	}
}

func TestYandexStorageRedirectRequiresTrustedHTTPSHost(t *testing.T) {
	for _, test := range []struct {
		url     string
		allowed bool
	}{
		{"https://mds.storage.yandex.net/rdisk/archive", true},
		{"http://mds.storage.yandex.net/rdisk/archive", false},
		{"https://mds.storage.yandex.net.example.org/rdisk/archive", false},
		{"https://user@mds.storage.yandex.net/rdisk/archive", false},
	} {
		req, err := http.NewRequest(http.MethodGet, test.url, nil)
		if err != nil {
			t.Fatal(err)
		}
		got := yandexClient().CheckRedirect(req, nil) == nil
		if got != test.allowed {
			t.Errorf("redirect to %s allowed = %v, want %v", test.url, got, test.allowed)
		}
	}
}

func TestLoadLauncherRecoversCompleteDownloadsWithoutReplacingManualFolders(t *testing.T) {
	root := t.TempDir()
	cache := filepath.Join(root, "cache")
	t.Setenv("IMPERIUM_GAME_DATA_DIR", cache)
	t.Setenv("CNC_GENERALS_PATH", "")
	t.Setenv("CNC_GENERALS_ZH_PATH", "")
	gen := filepath.Join(cache, "Готово [Generals]", "Generals")
	zh := filepath.Join(cache, "Загруженное", "Zero Hour")
	manual := filepath.Join(root, "My imported Generals")
	add := func(dir string, names ...string) {
		t.Helper()
		if err := os.MkdirAll(dir, 0700); err != nil {
			t.Fatal(err)
		}
		for _, name := range names {
			if err := os.WriteFile(filepath.Join(dir, name), []byte("test archive"), 0600); err != nil {
				t.Fatal(err)
			}
		}
	}
	add(cache, "INI.big", "INIZH.big") // left over from an incomplete extraction
	add(gen, "INI.big", "W3D.big", "Textures.big", "Maps.big")
	add(zh, "INIZH.big", "W3DZH.big", "TexturesZH.big", "MapsZH.big")
	add(manual, "INI.big")
	base, config := filepath.Join(root, "release"), filepath.Join(root, "prefs")
	got := loadLauncherSettings(base, config)
	if got.Generals != gen || got.ZeroHour != zh || got.Launch {
		t.Fatalf("downloaded folders were not discovered: %+v", got)
	}
	if err := saveLauncherSettings(config, launcherSettings{Generals: manual, ZeroHour: filepath.Join(root, "missing")}); err != nil {
		t.Fatal(err)
	}
	got = loadLauncherSettings(base, config)
	if got.Generals != manual || got.ZeroHour != zh {
		t.Fatalf("manual and auto-discovered folders were not combined: %+v", got)
	}
}

func TestDownloadTerminalStatusDoesNotReplaceProgress(t *testing.T) {
	dir := t.TempDir()
	st := &statusWriter{path: filepath.Join(dir, "progress.json"), terminalPath: filepath.Join(dir, "result.json")}
	st.emit(downloadStatus{Type: "progress", Stage: "extract", Done: 10, Total: 20})
	st.emit(downloadStatus{Type: "done", Generals: "Генералы [установлено]"})
	for path, want := range map[string]string{st.path: "progress", st.terminalPath: "done"} {
		var got downloadStatus
		data, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		if err := json.Unmarshal(data, &got); err != nil || got.Type != want {
			t.Fatalf("bad status %s: %s (%v)", want, data, err)
		}
	}
}

func TestWindowsLauncherDownloadSmoke(t *testing.T) {
	launcher := os.Getenv("IMPERIUM_SMOKE_LAUNCHER")
	if runtime.GOOS != "windows" || launcher == "" {
		t.Skip("requires the Windows release launcher and network")
	}
	root := filepath.Join(t.TempDir(), "Матвей [игра]")
	if err := os.Mkdir(root, 0700); err != nil {
		t.Fatal(err)
	}
	t.Setenv("IMPERIUM_LAUNCHER_EXE", launcher)
	t.Setenv("IMPERIUM_GAME_DATA_DIR", filepath.Join(root, "Game"))
	t.Setenv("IMPERIUM_STATUS_FILE", filepath.Join(root, "[status].json"))
	t.Setenv("IMPERIUM_STATUS_TERMINAL_FILE", filepath.Join(root, "[status].result.json"))
	t.Setenv("APPDATA", root)

	const actions = `
$script:smokeCancelled = $false
$script:smokeResumed = $false
$script:smokeOffset = 0
$smokeTimer = New-Object Windows.Forms.Timer
$smokeTimer.Interval = 200
$smokeTimer.Add_Tick({
  $status = Read-Status
  if (-not $script:smokeCancelled -and $status.stage -eq 'download' -and $status.done -ge 8MB) {
    $script:smokeCancelled = $true
    $dlCancelButton.PerformClick()
  } elseif ($script:smokeCancelled -and -not $script:smokeResumed -and $dlGameButton.Enabled) {
    $part = Join-Path $env:IMPERIUM_GAME_DATA_DIR 'cnc.zip.part'
    if (Test-Path -LiteralPath $part) { $script:smokeOffset = (Get-Item -LiteralPath $part).Length }
    $script:smokeResumed = $true
    $dlGameButton.PerformClick()
  } elseif ($script:smokeResumed -and $status.type -eq 'done' -and $nextButton.Enabled) {
    $smokeTimer.Stop()
    foreach ($expected in @('russian','firestorm','finish','home')) {
      $nextButton.PerformClick()
      if ($script:page -ne $expected) { throw ('Unexpected wizard page: '+$script:page) }
    }
    $playButton.PerformClick()
  }
})
$form.Add_Shown({
  if ($script:page -ne 'welcome') { $form.Close(); return }
  $nextButton.PerformClick()
  if ($script:page -ne 'files' -or $nextButton.Enabled -or -not $dlGameButton.Enabled) { $form.Close(); return }
  $dlGameButton.PerformClick()
  $smokeTimer.Start()
})
Translate
try { [void]$form.ShowDialog() } finally { $form.Dispose() }
if ($script:smokeOffset -lt 8MB) { throw 'No partial data was retained after cancellation' }
`
	const show = "Translate\ntry { [void]$form.ShowDialog() } finally { $form.Dispose() }"
	script := strings.Replace(windowsLauncherForm, show, actions, 1)
	if script == windowsLauncherForm {
		t.Fatal("could not attach smoke actions to the launcher window")
	}
	input := []byte(`{"UILanguage":"en","GameLanguage":"en","Generals":"","ZeroHour":"","Pack":"","Launch":false}`)
	packed, stdin, err := packedLauncherCommand(script, input)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, "powershell.exe", "-NoProfile", "-STA", "-EncodedCommand", packed)
	cmd.Stdin = stdin
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	output, err := cmd.Output()
	if err != nil {
		t.Fatalf("launcher smoke failed: %v (%v): %s", err, ctx.Err(), stderr.String())
	}
	var result launcherSettings
	if err := json.Unmarshal(bytes.TrimSpace(output), &result); err != nil {
		t.Fatal(err)
	}
	if !result.Launch || !exists(result.Generals, "INI.big") || !exists(result.ZeroHour, "INIZH.big") {
		t.Fatalf("downloaded game folders were not accepted: %+v", result)
	}
	// Fresh launcher preferences must still find the finished download.
	recovered := loadLauncherSettings(filepath.Join(root, "fresh-release"), filepath.Join(root, "fresh-prefs"))
	if !sameGamePath(recovered.Generals, result.Generals) || !sameGamePath(recovered.ZeroHour, result.ZeroHour) {
		t.Fatalf("reopened launcher did not recover downloaded files: %+v", recovered)
	}
	if _, err := os.Stat(filepath.Join(root, "Game", "cnc.zip")); !os.IsNotExist(err) {
		t.Fatalf("archive should be removed after extraction, stat returned %v", err)
	}
}

func TestManagedGameRemovalOwnership(t *testing.T) {
	work, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	root := filepath.Join(work, "Game")
	archive := filepath.Join(work, "source.zip")
	var contents bytes.Buffer
	zw := zip.NewWriter(&contents)
	for name, data := range map[string]string{"Generals/INI.big": "test-generals", "Zero Hour/INIZH.big": "test-zero-hour"} {
		f, err := zw.Create(name)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := f.Write([]byte(data)); err != nil {
			t.Fatal(err)
		}
	}
	if err := zw.Close(); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(archive, contents.Bytes(), 0600); err != nil {
		t.Fatal(err)
	}
	if err := extractGameZip(archive, root, nil); err != nil {
		t.Fatal(err)
	}
	gen, zh := detectGameDirs(root)
	if gen == "" || zh == "" {
		t.Fatal("missing test game directories")
	}
	if err := validateManagedGame(root, gen, zh, true); err == nil {
		t.Fatal("missing receipt must not grant removal")
	}
	if err := writeManagedGameReceipt(root, archive, gen, zh); err != nil {
		t.Fatal(err)
	}
	if err := validateManagedGame(root, gen, zh, true); err != nil {
		t.Fatalf("managed game refused: %v", err)
	}
	if err := validateManagedGame(root, filepath.Join(work, "external"), zh, true); err == nil {
		t.Fatal("external selection granted removal")
	}
	extra := filepath.Join(root, "unrelated.dat")
	if err := os.WriteFile(extra, []byte("user files"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := validateManagedGame(root, gen, zh, true); err == nil {
		t.Fatal("mixed game folder granted removal")
	}
	if err := os.Remove(extra); err != nil {
		t.Fatal(err)
	}
	marker := filepath.Join(zh, "INIZH.big")
	before, err := os.Stat(marker)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(marker, []byte("test-frag-data"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := writeManagedGameReceipt(root, archive, gen, zh); err == nil {
		t.Fatal("same-size unrelated file was claimed")
	}
	if err := os.Chtimes(marker, before.ModTime(), before.ModTime()); err != nil {
		t.Fatal(err)
	}
	if err := validateManagedGame(root, gen, zh, true); err == nil {
		t.Fatal("modified game file granted removal despite same length and timestamps")
	}
}

func TestWindowsUpdateSelectionAndTrustedAsset(t *testing.T) {
	makeRelease := func(tag string, preview bool) windowsRelease {
		return windowsRelease{Tag: tag, Prerelease: preview, Assets: []windowsReleaseAsset{{
			Name: winUpdateAsset, State: "uploaded", Size: 100, Digest: "sha256:" + strings.Repeat("a", 64),
			URL: "https://github.com/" + winUpdateRepo + "/releases/download/" + tag + "/" + winUpdateAsset,
		}}}
	}
	stable := makeRelease("v1.0.2", false)
	draft := makeRelease("v4.0.0", false)
	draft.Draft = true
	noWindows := windowsRelease{Tag: "v3.0.0", Assets: []windowsReleaseAsset{{Name: "foreign.apk"}}}
	invalid := makeRelease("lang-ru-v1", false)
	releases := []windowsRelease{makeRelease("v1.1.0-firestorm-pre.10", true), stable,
		draft, noWindows, invalid, makeRelease("v1.1.0-firestorm-pre.3", true)}
	for _, row := range []struct {
		current string
		preview bool
		want    string
	}{
		{"v1.0.1", false, "v1.0.2"},
		{"v1.0.1", true, "v1.1.0-firestorm-pre.10"},
		{"v1.1.0-firestorm-pre.3", false, ""},
		{"v1.1.0-firestorm-pre.3", true, "v1.1.0-firestorm-pre.10"},
		{"v1.1.0-firestorm-pre.10", true, ""},
		{"v1.1.0", true, ""},
	} {
		got, a, err := chooseWindowsUpdate(row.current, row.preview, releases)
		if got != row.want || err != nil || (got != "" && !validWindowsUpdateAsset(got, a)) {
			t.Fatalf("%+v => %s, %+v, %v", row, got, a, err)
		}
	}
	if _, _, err := chooseWindowsUpdate("unknown", true, releases); err == nil {
		t.Fatal("unknown builds must never update")
	}
	for _, tag := range []string{"v1.1.0-..", "v1.1.0-01", "v01.1.0", "v1.1.0-../other", "v1.1.0+build"} {
		if _, ok := parseUpdateVersion(tag); ok {
			t.Fatalf("unexpected valid tag: %q", tag)
		}
	}
	bad := stable.Assets[0]
	bad.Digest = ""
	if validWindowsUpdateAsset(stable.Tag, bad) {
		t.Fatal("digest is required")
	}
	bad = stable.Assets[0]
	bad.URL = strings.Replace(bad.URL, winUpdateRepo, "other/fork", 1)
	if validWindowsUpdateAsset(stable.Tag, bad) {
		t.Fatal("another project's asset cannot be used")
	}
	for _, u := range []string{"http://release-assets.githubusercontent.com/a", "https://x.release-assets.githubusercontent.com/a",
		"https://release-assets.githubusercontent.com.evil.example/a", "https://user@release-assets.githubusercontent.com/a",
		"https://release-assets.githubusercontent.com:8443/a"} {
		link, err := url.Parse(u)
		if err != nil || trustedWindowsUpdateCDN(link) {
			t.Fatalf("allowed unwanted redirect %q (%v)", u, err)
		}
	}
}

func TestWindowsUpdateSettingsPersist(t *testing.T) {
	dir := t.TempDir()
	auto := false
	if err := saveLauncherSettings(dir, launcherSettings{AutoUpdate: &auto, UpdateChannel: "preview"}); err != nil {
		t.Fatal(err)
	}
	s := loadLauncherSettings(t.TempDir(), dir)
	if s.AutoUpdate == nil || *s.AutoUpdate || s.UpdateChannel != "preview" {
		t.Fatalf("update settings not saved: %+v", s)
	}
	base := t.TempDir()
	if err := os.WriteFile(filepath.Join(base, winUpdateMarker), []byte("v1.1.0-firestorm-pre.3"), 0600); err != nil {
		t.Fatal(err)
	}
	if got := loadLauncherSettings(base, t.TempDir()).UpdateChannel; got != "preview" {
		t.Fatalf("preview package default = %s", got)
	}
	if got := loadLauncherSettings(t.TempDir(), t.TempDir()).UpdateChannel; got != "stable" {
		t.Fatalf("unknown package default = %s", got)
	}
	if err := saveLauncherSettings(dir, launcherSettings{AutoUpdate: &auto, UpdateChannel: "stable"}); err != nil {
		t.Fatal(err)
	}
	if got := loadLauncherSettings(base, dir).UpdateChannel; got != "stable" {
		t.Fatalf("explicit stable channel must override the preview default: %s", got)
	}
}

// Opt-in CI smoke: the real launcher child uses GitHub HTTPS to check both
// channels and stages the Preview ZIP in a temporary Windows user cache.
// The archive is never extracted and the installed launcher is unchanged.
func TestWindowsUpdateLiveGitHub(t *testing.T) {
	if runtime.GOOS != "windows" || os.Getenv("IMPERIUM_SMOKE_LIVE_UPDATES") != "true" {
		t.Skip("requires opt-in Windows live update smoke")
	}
	work := t.TempDir()
	candidate := filepath.Join(work, "Play Imperium.exe")
	b, err := os.ReadFile(os.Getenv("IMPERIUM_SMOKE_LAUNCHER"))
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(candidate, b, 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(work, winUpdateMarker), []byte("v0.0.0\n"), 0600); err != nil {
		t.Fatal(err)
	}
	runChild := func(mode, channel string) downloadStatus {
		t.Helper()
		status := filepath.Join(work, mode+"-"+channel+".json")
		t.Setenv("LOCALAPPDATA", filepath.Join(work, "LocalAppData"))
		t.Setenv("IMPERIUM_STATUS_FILE", status)
		t.Setenv("IMPERIUM_STATUS_TERMINAL_FILE", status+".result")
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
		defer cancel()
		cmd := exec.CommandContext(ctx, candidate, "--release-update", mode, channel)
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("%s %s: %v: %s", mode, channel, err, out)
		}
		raw, err := os.ReadFile(status + ".result")
		if err != nil {
			t.Fatal(err)
		}
		var result downloadStatus
		if err := json.Unmarshal(raw, &result); err != nil {
			t.Fatal(err)
		}
		t.Logf("%s %s: %s %s", mode, channel, result.Stage, result.Version)
		return result
	}
	stable := runChild("check", "stable")
	if v, ok := parseUpdateVersion(stable.Version); stable.Stage != "available" || !ok || len(v.pre) != 0 || stable.UpdateFile != "" {
		t.Fatalf("stable check: %+v", stable)
	}
	preview := runChild("check", "preview")
	a, _ := parseUpdateVersion(stable.Version)
	bv, ok := parseUpdateVersion(preview.Version)
	if preview.Stage != "available" || !ok || compareUpdateVersion(bv, a) < 0 || preview.UpdateFile != "" {
		t.Fatalf("preview check: %+v", preview)
	}
	if _, err := os.Stat(filepath.Join(work, "LocalAppData")); !os.IsNotExist(err) {
		t.Fatalf("metadata-only checks must not create download folders: %v", err)
	}
	result := runChild("stage", "preview")
	if result.Stage != "ready" || result.Version != preview.Version ||
		result.UpdateFile != filepath.Join(work, "LocalAppData", "Imperium Zero Hour", "Updates", preview.Version, winUpdateAsset) {
		t.Fatalf("unexpected stage result: %+v", result)
	}
	z, err := zip.OpenReader(result.UpdateFile)
	if err != nil {
		t.Fatal(err)
	}
	defer z.Close()
	var found bool
	for _, f := range z.File {
		if f.Name == "Play Imperium.exe" {
			found = true
		}
	}
	orig, err := os.ReadFile(candidate)
	if !found || err != nil || !bytes.Equal(b, orig) {
		t.Fatalf("staging must preserve the installed launcher and provide an intact ZIP: %v", err)
	}
}

func TestWindowsLauncherImportedFilesUseManageAction(t *testing.T) {
	if runtime.GOOS != "windows" {
		t.Skip("requires WinForms")
	}
	root := t.TempDir()
	gen := filepath.Join(root, "Generals")
	zh := filepath.Join(root, "Zero Hour")
	for dir, markers := range map[string][]string{
		gen: {"INI.big", "W3D.big", "Textures.big", "Maps.big"},
		zh:  {"INIZH.big", "W3DZH.big", "TexturesZH.big", "MapsZH.big"},
	} {
		if err := os.Mkdir(dir, 0700); err != nil {
			t.Fatal(err)
		}
		for _, marker := range markers {
			if err := os.WriteFile(filepath.Join(dir, marker), []byte("synthetic"), 0600); err != nil {
				t.Fatal(err)
			}
		}
	}
	const actions = `
$script:managedClicked = $false
function Show-GameFiles { $script:managedClicked = $true }
function Start-Download([string]$kind) { throw 'Installed files must not be downloaded again' }
$script:updateCalls=@()
function Start-ReleaseUpdate([string]$mode,[bool]$automatic) {
  $script:updateCalls+=($mode+':'+$automatic+':'+$prefs.UpdateChannel)
}
$form.Add_Shown({
  try {
    if ($script:page -ne 'home' -or -not $playButton.Enabled) { throw 'Existing player did not see a ready home' }
    if (-not $body.BackgroundImage -or $title.BackColor -ne [Drawing.Color]::Transparent) { throw 'Artwork was not painted behind launcher text' }
    if ($env:IMPERIUM_SMOKE_REQUIRE_FONTS -eq '1' -and
      ($displayFont.Name -ne 'Russo One' -or $brandFont.Name -ne 'Russo One' -or
       -not $title.UseCompatibleTextRendering -or -not $banner.UseCompatibleTextRendering)) {
      throw 'Packaged Russo One must render the display-only labels'
    }
    if ($bodyFont.Name -ne 'Segoe UI' -or $tagFont.Name -ne 'Segoe UI' -or
      $buttonFont.Name -notin @('Segoe UI','Segoe UI Semibold') -or
      $playButton.UseCompatibleTextRendering -or $intro.UseCompatibleTextRendering) {
      throw 'Body and buttons must use native Windows fonts and text rendering'
    }
    if ($controlProfileCombo.Visible) { throw 'Control profile should only appear in Settings' }
    $settingsButton.PerformClick()
    if (-not $controlProfileCombo.Visible -or $controlProfileCombo.Text -ne 'Modern') { throw 'Modern profile is not the Settings default' }
    if (-not $updateAuto.Visible -or -not $updateAuto.Checked -or $updateChannel.SelectedIndex -ne 0) { throw 'Launcher update defaults missing in Settings' }
    if ($script:updateCalls -notcontains 'check:True:stable') { throw 'No background update on launch' }
    $updateAuto.Checked=$false
    $updateChannel.SelectedIndex=1
    $updateCheckButton.PerformClick()
    if ($prefs.AutoUpdate -or $prefs.UpdateChannel -ne 'preview' -or
      $script:updateCalls -notcontains 'check:False:preview') { throw 'Manual update check ignored channel or toggle' }
    $script:updateReport=@{stage='available';version='v9.0.0'}
    Update-Display
    $updateActionButton.PerformClick()
    if ($script:updateCalls -notcontains 'prepare:False:preview') { throw 'Windows one-click install did not request signed preparation' }
    $controlProfileCombo.SelectedIndex=1
    if ($prefs.ControlProfile -ne 'classic' -or $controlProfileHint.Text -notmatch 'Arrows') { throw 'Classic profile not applied' }
    if (-not $dlGameButton.Enabled -or $dlGameButton.Text -ne $copy.en.gameReady) { throw 'Missing Manage button' }
    $dlGameButton.PerformClick()
    if (-not $sourceCombo.Visible -or $sourceCombo.SelectedIndex -ne 0) { throw 'Default source is not Auto' }
    $sourceCombo.SelectedIndex=2
    if ($prefs.DownloadSource -ne 'google') { throw 'Manual Drive source was not saved' }
    $themeCombo.SelectedIndex=1
    if (-not $body.BackgroundImage -or $script:backdropKey -notmatch '/light$') { throw 'Artwork did not refresh in light mode' }
    if ($prefs.Theme -ne 'light' -or $form.BackColor.ToArgb() -ne (Color 'base').ToArgb()) { throw 'Light palette was not applied' }
    $fullscreenButton.PerformClick()
    if (-not $script:full) { throw 'Full screen not enabled' }
    $fullscreenButton.PerformClick()
    $faqButton.PerformClick()
    if ($script:page -ne 'faq' -or $faqPanel.Text -notmatch 'UDP 8086 and 8088') { throw 'English FAQ missing' }
    $homeButton.PerformClick(); $settingsButton.PerformClick()
    $uiCombo.SelectedIndex=1
    if ($controlProfileCombo.Text -ne 'Классическое' -or $prefs.ControlProfile -ne 'classic') { throw 'Control profile did not survive re-render and language change' }
    if ($sourceLabel.Text -ne 'Источник загрузки' -or $sourceCombo.SelectedIndex -ne 2) { throw 'Source selection was lost after translating' }
    $faqButton.PerformClick()
    if ($faqPanel.Text -notmatch 'Кроссплей') { throw 'Russian FAQ missing' }
    if ($faqPanel.Font.Name -ne 'Segoe UI') { throw 'FAQ does not inherit the system UI font' }
    $faqPanel.Select(0,1)
    if ($faqPanel.SelectionFont.Name -notin @('Segoe UI','Segoe UI Semibold')) {
      throw 'FAQ headings must use a native font, not a private display font'
    }
    $faqPanel.Select(0,0)
    $homeButton.PerformClick(); $settingsButton.PerformClick()
    $savedGen=$prefs.Generals; $savedZH=$prefs.ZeroHour; $savedPack=$prefs.Pack; $savedOFS=$prefs.OFSPath
    $prefs.Generals=''; $prefs.ZeroHour=''; $prefs.Pack=''; $prefs.OFSPath=''
    $againButton.PerformClick()
    if ($script:page -ne 'welcome' -or -not $uiCombo.Visible) { throw 'Language choice missing at welcome' }
    $nextButton.PerformClick()
    if ($script:page -ne 'files' -or $nextButton.Enabled -or -not $sourceCombo.Visible) { throw 'Missing folders did not block the wizard' }
    $prefs.Generals=$savedGen; $prefs.ZeroHour=$savedZH
    Refresh-Paths
    foreach ($expected in @('russian','firestorm','finish','home')) {
      $nextButton.PerformClick()
      if ($script:page -ne $expected) { throw ('Unexpected wizard page: '+$script:page) }
    }
    $prefs.Pack=$savedPack; $prefs.OFSPath=$savedOFS
    if (-not $playButton.Enabled -or $prefs.SetupPage -ne 'home') { throw 'Wizard did not unlock and persist Home' }
  } catch { $script:smokeError = $_.Exception.Message }
  finally { $form.Close() }
})
Translate
try { [void]$form.ShowDialog() } finally { $form.Dispose() }
if ($script:smokeError) { throw $script:smokeError }
if (-not $script:managedClicked) { throw 'The ready state did not route to Manage' }
`
	const show = "Translate\ntry { [void]$form.ShowDialog() } finally { $form.Dispose() }"
	script := strings.Replace(windowsLauncherForm, show, actions, 1)
	if script == windowsLauncherForm {
		t.Fatal("failed to attach the launcher test")
	}
	data, err := json.Marshal(launcherSettings{UILanguage: "en", GameLanguage: "en", Generals: gen, ZeroHour: zh, SetupPage: "home"})
	if err != nil {
		t.Fatal(err)
	}
	packed, stdin, err := packedLauncherCommand(script, data)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, "powershell.exe", "-NoProfile", "-STA", "-EncodedCommand", packed)
	cmd.Stdin = stdin
	art, err := filepath.Abs("imperium-launcher-backdrop.png")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(art); err != nil {
		t.Fatal(err)
	}
	cmd.Env = append(os.Environ(), "IMPERIUM_LAUNCHER_ART="+art)

	if output, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("launcher: %v: %s", err, output)
	}
}

func TestDetectOFSDirRequiresAllValidBigArchives(t *testing.T) {
	root := t.TempDir()
	modDir := filepath.Join(root, "OperationFirestorm")
	if err := os.MkdirAll(modDir, 0755); err != nil {
		t.Fatal(err)
	}
	validBig := append([]byte{'B', 'I', 'G', 'F', 32, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 31}, make([]byte, 16)...)
	for i, name := range ofsRequiredArchives {
		if i == len(ofsRequiredArchives)-1 {
			break // omit last archive first
		}
		if err := os.WriteFile(filepath.Join(modDir, name), validBig, 0600); err != nil {
			t.Fatal(err)
		}
	}
	if got := detectOFSDir(root); got != "" {
		t.Fatalf("incomplete Operation Firestorm folder was accepted: %q", got)
	}
	last := filepath.Join(modDir, ofsRequiredArchives[len(ofsRequiredArchives)-1])
	if err := os.WriteFile(last, validBig, 0600); err != nil {
		t.Fatal(err)
	}
	if got := detectOFSDir(root); got != modDir {
		t.Fatalf("got %q; want %q", got, modDir)
	}
}

func TestLauncherArgsOFSEnabledOmitsRussianPack(t *testing.T) {
	root := t.TempDir()
	modDir := filepath.Join(root, "OperationFirestorm")
	if err := os.MkdirAll(modDir, 0755); err != nil {
		t.Fatal(err)
	}
	validBig := append([]byte{'B', 'I', 'G', 'F', 32, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 31}, make([]byte, 16)...)
	for _, name := range ofsRequiredArchives {
		if err := os.WriteFile(filepath.Join(modDir, name), validBig, 0600); err != nil {
			t.Fatal(err)
		}
	}
	pack := filepath.Join(root, "Imperium-Zero-Hour-Russian.big")
	if err := os.WriteFile(pack, validBig, 0600); err != nil {
		t.Fatal(err)
	}
	args, err := launcherArgs(launcherSettings{
		GameLanguage: "ru",
		Generals:     filepath.Join(root, "Generals"),
		ZeroHour:     filepath.Join(root, "ZeroHour"),
		Pack:         pack,
		OFSEnabled:   true,
		OFSPath:      modDir,
	})
	if err != nil {
		t.Fatalf("launcherArgs failed: %v", err)
	}
	joined := strings.Join(args, " ")
	if !strings.Contains(joined, "-mod "+modDir) {
		t.Fatalf("expected -mod %s in %v", modDir, args)
	}
	if strings.Contains(joined, "-imperium-language-pack") {
		t.Fatalf("expected Russian language pack to be omitted when OFS is enabled, got %v", args)
	}
}

func TestArchiveMirrorRecoversFromPrimaryErrors(t *testing.T) {
	payload := []byte("known archive")
	sum := fmt.Sprintf("%x", sha256.Sum256(payload))
	for _, failure := range []string{"403", "404", "429", "503", "html", "corrupt", "truncated"} {
		t.Run(failure, func(t *testing.T) {
			dst := filepath.Join(t.TempDir(), "pack.zip")
			var mirrorUsed bool
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.URL.Path == "/mirror" {
					mirrorUsed = true
					if r.Header.Get("Range") == "bytes=3-" {
						w.Header().Set("Content-Range", fmt.Sprintf("bytes 3-%d/%d", len(payload)-1, len(payload)))
						w.WriteHeader(http.StatusPartialContent)
						w.Write(payload[3:])
						return
					}
					w.Write(payload)
					return
				}
				switch failure {
				case "html":
					w.Header().Set("Content-Type", "text/html; charset=UTF-8")
					w.Write(payload)
				case "corrupt":
					w.Write(bytes.Repeat([]byte{'x'}, len(payload)))
				case "truncated":
					w.Header().Set("Content-Length", fmt.Sprint(len(payload)))
					w.Write(payload[:3])
				default:
					var status int
					fmt.Sscan(failure, &status)
					w.WriteHeader(status)
				}
			}))
			defer srv.Close()
			attempt := func(p string) func() error {
				return func() error {
					return downloadGameArchiveWith(srv.Client(), func() (string, error) { return srv.URL + p, nil },
						int64(len(payload)), sum, dst, nil)
				}
			}
			if err := downloadWithMirror(attempt("/primary"), attempt("/mirror"), nil); err != nil {
				t.Fatal(err)
			}
			got, err := os.ReadFile(dst)
			if err != nil || !bytes.Equal(got, payload) || !mirrorUsed {
				t.Fatalf("mirror=%v archive=%q err=%v", mirrorUsed, got, err)
			}
		})
	}
}

func TestArchiveMirrorKeepsSuccessfulPrimaryAndReportsDoubleFailure(t *testing.T) {
	good := func() error { return nil }
	fail := func() error { return fmt.Errorf("test connection failed") }
	if err := downloadWithMirror(good, func() error { t.Fatal("mirror used after success"); return nil }, nil); err != nil {
		t.Fatal(err)
	}
	if err := downloadWithMirror(fail, fail, nil); err == nil || !strings.Contains(err.Error(), "Yandex Disk:") || !strings.Contains(err.Error(), "Google Drive:") {
		t.Fatalf("want both provider errors, got %v", err)
	}
	if err := downloadWithMirror(fail, nil, nil); err == nil || strings.Contains(err.Error(), "Google Drive:") {
		t.Fatalf("override must not use a mirror: %v", err)
	}
}

func TestGoogleMirrorRedirectsStayOnTrustedHTTPS(t *testing.T) {
	cl := archiveClient(googleDriveHost)
	for _, tc := range []struct {
		raw  string
		want bool
	}{
		{googleDriveDownloadURL(gamePackDriveID), true},
		{googleDriveDownloadURL(ofsPackDriveID), true},
		{"https://drive.google.com/download", true},
		{"http://drive.usercontent.google.com/download", false},
		{"https://drive.usercontent.google.com.example.org/download", false},
		{"https://drive.usercontent.google.com:8080/download", false},
		{"https://user@drive.google.com/download", false},
		{"https://accounts.google.com/download", false},
	} {
		req, err := http.NewRequest("GET", tc.raw, nil)
		if err != nil {
			t.Fatal(err)
		}
		if got := cl.CheckRedirect(req, nil) == nil; got != tc.want {
			t.Errorf("%s: allowed=%v, want %v", tc.raw, got, tc.want)
		}
	}
}

func TestCachedArchiveMustPassSHA(t *testing.T) {
	dst := filepath.Join(t.TempDir(), "pack.zip")
	if err := os.WriteFile(dst, []byte("bad"), 0600); err != nil {
		t.Fatal(err)
	}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.Write([]byte("zip")) }))
	defer srv.Close()
	if err := downloadGameArchiveWith(srv.Client(), func() (string, error) { return srv.URL, nil }, 3,
		fmt.Sprintf("%x", sha256.Sum256([]byte("zip"))), dst, nil); err != nil {
		t.Fatal(err)
	}
	got, err := os.ReadFile(dst)
	if err != nil || string(got) != "zip" {
		t.Fatalf("archive=%q err=%v", got, err)
	}
}

func TestManualArchiveSourceNeverContactsOtherProvider(t *testing.T) {
	unavailable := fmt.Errorf("unavailable")
	for _, tc := range []struct {
		setting string
		want    string
		fails   bool
	}{
		{"", "YG", false}, {"auto", "YG", false}, {"invalid", "YG", false},
		{"yandex", "Y", true}, {"google", "G", false},
	} {
		t.Run(tc.setting, func(t *testing.T) {
			var calls string
			err := downloadUsingSource(tc.setting,
				func() error { calls += "Y"; return unavailable },
				func() error { calls += "G"; return nil }, nil)
			if calls != tc.want || (err != nil) != tc.fails {
				t.Fatalf("called %q, err=%v; want %q, fails=%v", calls, err, tc.want, tc.fails)
			}
		})
	}
}

func TestWindowsFirestormWizardDownload(t *testing.T) {
	if runtime.GOOS != "windows" {
		t.Skip("requires WinForms")
	}
	cases := []struct{ name, source, launcher string }{
		{"missing-downloader", "auto", ""},
	}
	if os.Getenv("IMPERIUM_SMOKE_LIVE_FIRESTORM") == "true" {
		launcher := os.Getenv("IMPERIUM_SMOKE_LAUNCHER")
		if launcher == "" {
			t.Fatal("live smoke requires a Windows launcher binary")
		}
		cases = append(cases, struct{ name, source, launcher string }{"live-google", "google", launcher},
			struct{ name, source, launcher string }{"live-yandex", "yandex", launcher})
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			root := filepath.Join(t.TempDir(), "Матвей [мод]")
			gen, zh := filepath.Join(root, "Generals"), filepath.Join(root, "Zero Hour")
			for dir, names := range map[string][]string{
				gen: {"INI.big", "W3D.big", "Textures.big", "Maps.big"},
				zh:  {"INIZH.big", "W3DZH.big", "TexturesZH.big", "MapsZH.big"},
			} {
				if err := os.MkdirAll(dir, 0700); err != nil {
					t.Fatal(err)
				}
				for _, name := range names {
					if err := os.WriteFile(filepath.Join(dir, name), []byte("fixture"), 0600); err != nil {
						t.Fatal(err)
					}
				}
			}
			if tc.launcher == "" {
				t.Setenv("IMPERIUM_SMOKE_MISSING", "1")
				t.Setenv("IMPERIUM_LAUNCHER_EXE", filepath.Join(root, "nonexistent-downloader.exe"))
			} else {
				t.Setenv("IMPERIUM_SMOKE_MISSING", "0")
				t.Setenv("IMPERIUM_LAUNCHER_EXE", tc.launcher)
			}
			t.Setenv("IMPERIUM_OFS_DATA_DIR", filepath.Join(root, "Firestorm"))
			t.Setenv("IMPERIUM_STATUS_FILE", filepath.Join(root, "status.json"))
			t.Setenv("IMPERIUM_STATUS_TERMINAL_FILE", filepath.Join(root, "status.result.json"))
			actions := `
$smokeTimer = New-Object Windows.Forms.Timer
$smokeTimer.Interval = 250
$smokeTimer.Add_Tick({
  if ($script:dlProc) { return }
  $smokeTimer.Stop()
  try {
    if (-not (Is-OFS $prefs.OFSPath) -or -not $prefs.OFSEnabled) {
      throw ('Firestorm installation failed: ' + $dlStatus.Text)
    }
    $nextButton.PerformClick()
    if ($script:page -ne 'finish') { throw 'Installed mod left the wizard blocked' }
  } catch { $script:smokeError = $_.Exception.Message }
  finally { $form.Close() }
})
$form.Add_Shown({
  try {
    if ($script:page -ne 'firestorm') { throw ('Wrong wizard page: ' + $script:page) }
    $dlOfsButton.PerformClick()
    if ($env:IMPERIUM_SMOKE_MISSING -eq '1') {
      if ($dlStatus.Text -notmatch 'Windows could not start the downloader.*Win32 2') { throw ('Missing diagnostic: ' + $dlStatus.Text) }
      if (-not $ofsButton.Enabled -or -not $sourceCombo.Enabled -or -not $nextButton.Enabled) { throw 'Recovery controls are blocked' }
      $nextButton.PerformClick()
      if ($script:page -ne 'finish') { throw 'Cannot skip the optional mod' }
      $form.Close()
    } else {
      if (-not $script:dlProc) { throw ('Downloader did not start: ' + $dlStatus.Text) }
      $smokeTimer.Start()
    }
  } catch { $script:smokeError = $_.Exception.Message; $form.Close() }
})
Translate
try { [void]$form.ShowDialog() } finally { $form.Dispose(); $smokeTimer.Dispose() }
if ($script:smokeError) { throw $script:smokeError }
`
			const show = "Translate\ntry { [void]$form.ShowDialog() } finally { $form.Dispose() }"
			script := strings.Replace(windowsLauncherForm, show, actions, 1)
			if script == windowsLauncherForm {
				t.Fatal("could not attach Firestorm smoke")
			}
			data, err := json.Marshal(launcherSettings{UILanguage: "en", GameLanguage: "en",
				Generals: gen, ZeroHour: zh, SetupPage: "firestorm", DownloadSource: tc.source})
			if err != nil {
				t.Fatal(err)
			}
			packed, stdin, err := packedLauncherCommand(script, data)
			if err != nil {
				t.Fatal(err)
			}
			ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
			defer cancel()
			cmd := exec.CommandContext(ctx, "powershell.exe", "-NoProfile", "-STA", "-EncodedCommand", packed)
			cmd.Stdin = stdin
			var stderr bytes.Buffer
			cmd.Stderr = &stderr
			output, err := cmd.Output()
			if err != nil {
				t.Fatalf("Firestorm wizard: %v (%v): %s %s", err, ctx.Err(), output, stderr.String())
			}
			var settings launcherSettings
			if err := json.Unmarshal(bytes.TrimSpace(output), &settings); err != nil || settings.SetupPage != "finish" {
				t.Fatalf("unexpected wizard result: %v: %s", err, output)
			}
			if tc.launcher != "" && (!settings.OFSEnabled || !isValidOFSDir(settings.OFSPath)) {
				t.Fatalf("wizard did not retain installed Firestorm: %+v", settings)
			}
		})
	}
}

func TestArchiveRetriesThrottlingAndServerOutage(t *testing.T) {
	payload := []byte("complete payload")
	sum := fmt.Sprintf("%x", sha256.Sum256(payload))
	var attempts int
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		attempts++
		switch attempts {
		case 1:
			w.Header().Set("Retry-After", "0")
			w.WriteHeader(http.StatusTooManyRequests)
		case 2:
			w.WriteHeader(http.StatusBadGateway)
		default:
			w.Write(payload)
		}
	}))
	defer srv.Close()
	dst := filepath.Join(t.TempDir(), "pack.zip")
	if err := downloadGameArchiveWith(srv.Client(), func() (string, error) { return srv.URL, nil }, int64(len(payload)), sum, dst, nil); err != nil {
		t.Fatal(err)
	}
	if attempts != 3 {
		t.Fatalf("want 3 attempts, got %d", attempts)
	}
}

func TestArchiveRetryRespectsCooldownAndSecurityFailure(t *testing.T) {
	if wait, ok := archiveRetryDelay(archiveHTTPError{code: 429, retryAfter: 3 * time.Second}, 0); !ok || wait != 3*time.Second {
		t.Fatalf("did not respect short cooldown: %v %v", wait, ok)
	}
	for _, err := range []error{
		archiveHTTPError{code: 429, retryAfter: time.Minute},
		archiveHTTPError{code: 404},
		errUntrustedDownloadRedirect,
		&tls.CertificateVerificationError{},
		&net.DNSError{IsNotFound: true},
	} {
		if _, ok := archiveRetryDelay(err, 0); ok {
			t.Errorf("unexpected retry for %T", err)
		}
	}
}

func TestRussianPackResumesAndChecksHeader(t *testing.T) {
	payload := append([]byte{'B', 'I', 'G', 'F', 32, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 31}, make([]byte, 16)...)
	dir := t.TempDir()
	dest := filepath.Join(dir, "russian.big")
	if err := os.WriteFile(dest+".download.big.part", payload[:12], 0600); err != nil {
		t.Fatal(err)
	}
	var gotRange string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotRange = r.Header.Get("Range")
		w.Header().Set("Content-Range", "bytes 12-31/32")
		w.WriteHeader(http.StatusPartialContent)
		w.Write(payload[12:])
	}))
	defer srv.Close()
	if err := downloadRussianPackFrom(srv.Client(), srv.URL, 32, fmt.Sprintf("%x", sha256.Sum256(payload)), dest, nil); err != nil {
		t.Fatal(err)
	}
	if gotRange != "bytes=12-" || !languagePackValid(dest) {
		t.Fatalf("range %q, valid pack %v", gotRange, languagePackValid(dest))
	}
}

func TestWindowsRussianPackLiveDownload(t *testing.T) {
	if runtime.GOOS != "windows" || os.Getenv("IMPERIUM_SMOKE_LIVE_FIRESTORM") != "true" {
		t.Skip("requires live Windows download QA")
	}
	path, err := ensureRussianPackProgress(t.TempDir(), nil)
	if err != nil || verifyFileSHA(path, russianPackSize, russianPackSHA, nil) != nil || !languagePackValid(path) {
		t.Fatalf("Russian pack download failed: %v", err)
	}
}

func TestWindowsUpdatePublishedSignature(t *testing.T) {
	pub, priv, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	tag := "v1.1.1"
	a := windowsReleaseAsset{Name: winUpdateAsset, State: "uploaded", Size: 17, Digest: "sha256:" + strings.Repeat("a", 64),
		URL: "https://github.com/" + winUpdateRepo + "/releases/download/" + tag + "/" + winUpdateAsset}
	want := "Imperium Desktop Update v1\nv1.1.1\n" + winUpdateAsset + "\n17\n" + strings.Repeat("a", 64) + "\n"
	if string(winCanonicalSignature(tag, a)) != want {
		t.Fatal("cross-platform signature payload differs")
	}
	sig := base64.StdEncoding.EncodeToString(ed25519.Sign(priv, []byte(want))) + "\n"
	if !winVerifySignature(pub, tag, a, []byte(sig)) {
		t.Fatal("valid publisher signature rejected")
	}
	for _, modify := range []func(*windowsReleaseAsset){
		func(x *windowsReleaseAsset) { x.Size++ },
		func(x *windowsReleaseAsset) { x.Digest = "sha256:" + strings.Repeat("b", 64) },
		func(x *windowsReleaseAsset) { x.URL = strings.Replace(x.URL, winUpdateRepo, "other/fork", 1) },
	} {
		altered := a
		modify(&altered)
		if winVerifySignature(pub, tag, altered, []byte(sig)) {
			t.Fatal("modified release accepted")
		}
	}
	if winVerifySignature(pub, tag, a, []byte("malformed")) {
		t.Fatal("invalid signature accepted")
	}
}

func makeWinTestInstall(t *testing.T, root, tag, epoch string) map[string][]byte {
	t.Helper()
	payload := map[string][]byte{
		winUpdateMarker: []byte(tag + "\n"), winUpdateExe: []byte("launcher-" + epoch),
		"GeneralsXZH.exe": []byte("engine-" + epoch), "generalsx.big": []byte("overlay-" + epoch),
		"AFirst.dll": []byte("first-" + epoch), "ZLocked.dll": []byte("last-" + epoch),
		"fonts/RussoOne-Regular.ttf": []byte("font-" + epoch),
	}
	saveWinTestInventory(t, payload)
	if root != "" {
		for name, data := range payload {
			p := filepath.Join(root, filepath.FromSlash(name))
			if err := os.MkdirAll(filepath.Dir(p), 0700); err != nil {
				t.Fatal(err)
			}
			if err := os.WriteFile(p, data, 0600); err != nil {
				t.Fatal(err)
			}
		}
	}
	return payload
}

func saveWinTestInventory(t *testing.T, payload map[string][]byte) {
	t.Helper()
	v := winInventory{Version: 1}
	for name, data := range payload {
		if name == winUpdateInventory {
			continue
		}
		v.Files = append(v.Files, winManagedFile{Name: name, Size: int64(len(data)), SHA: fmt.Sprintf("%x", sha256.Sum256(data))})
	}
	data, err := json.Marshal(v)
	if err != nil {
		t.Fatal(err)
	}
	payload[winUpdateInventory] = data
}

func zipWinTestUpdate(t *testing.T, payload map[string][]byte) string {
	t.Helper()
	p := filepath.Join(t.TempDir(), winUpdateAsset)
	f, err := os.Create(p)
	if err != nil {
		t.Fatal(err)
	}
	w := zip.NewWriter(f)
	for name, data := range payload {
		e, err := w.Create(name)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := e.Write(data); err != nil {
			t.Fatal(err)
		}
	}
	if err := w.Close(); err != nil {
		t.Fatal(err)
	}
	if err := f.Close(); err != nil {
		t.Fatal(err)
	}
	return p
}

func checkWinTestInstall(t *testing.T, root string, want map[string][]byte) {
	t.Helper()
	for name, expect := range want {
		got, err := os.ReadFile(filepath.Join(root, filepath.FromSlash(name)))
		if err != nil || !bytes.Equal(got, expect) {
			t.Fatalf("%s changed unexpectedly (%v)", name, err)
		}
	}
}

func TestWindowsUpdateManagedInstall(t *testing.T) {
	root, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	old := makeWinTestInstall(t, root, "v1.1.0", "old")
	next := makeWinTestInstall(t, "", "v1.1.1", "new")
	note := []byte("players' settings and files")
	if err := os.WriteFile(filepath.Join(root, "my-replay.rep"), note, 0600); err != nil {
		t.Fatal(err)
	}
	mixed := append([]byte(nil), next[winUpdateInventory]...)
	next["unmanaged.dll"] = []byte("new runtime")
	saveWinTestInventory(t, next)
	if err := os.WriteFile(filepath.Join(root, "unmanaged.dll"), note, 0600); err != nil {
		t.Fatal(err)
	}
	if err := winUpdateFiles(root, zipWinTestUpdate(t, next), "v1.1.1", false); err == nil {
		t.Fatal("would overwrite an existing unknown DLL")
	}
	checkWinTestInstall(t, root, old)
	delete(next, "unmanaged.dll")
	next[winUpdateInventory] = mixed
	withoutEscape := zipWinTestUpdate(t, next)
	next["../outside.exe"] = []byte("unsafe")
	if err := winUpdateFiles(root, zipWinTestUpdate(t, next), "v1.1.1", false); err == nil {
		t.Fatal("unsafe ZIP accepted")
	}
	delete(next, "../outside.exe")
	if err := winUpdateFiles(root, withoutEscape, "v1.1.2", false); err == nil {
		t.Fatal("wrong version marker accepted")
	}
	checkWinTestInstall(t, root, old)
	if err := winUpdateFiles(root, withoutEscape, "v1.1.1", runtime.GOOS == "windows"); err != nil {
		t.Fatal(err)
	}
	checkWinTestInstall(t, root, next)
	checkWinTestInstall(t, root, map[string][]byte{"my-replay.rep": note, "unmanaged.dll": note})
	if runtime.GOOS == "windows" {
		for _, name := range []string{winUpdateExe, "GeneralsXZH.exe", "AFirst.dll"} {
			ads, err := os.ReadFile(filepath.Join(root, name) + ":Zone.Identifier")
			if err != nil || !bytes.Contains(ads, []byte("ZoneId=3")) {
				t.Fatalf("missing Internet zone on %s: %v", name, err)
			}
		}
	}
	if _, err := os.Lstat(filepath.Join(root, winUpdateTransaction)); !os.IsNotExist(err) {
		t.Fatalf("transaction not cleaned: %v", err)
	}
}

func TestWindowsUpdateNativeLockedDLLRollback(t *testing.T) {
	if runtime.GOOS != "windows" {
		t.Skip("requires Win32 sharing semantics")
	}
	root, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	old := makeWinTestInstall(t, root, "v1.1.0", "old")
	next := makeWinTestInstall(t, "", "v1.1.1", "new")
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	const script = `
$ErrorActionPreference='Stop'
$f=[IO.File]::Open($env:IMPERIUM_LOCKED_FIXTURE,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
try {
  [IO.File]::WriteAllText($env:IMPERIUM_LOCK_READY,'locked')
  Start-Sleep -Seconds 20
} finally { $f.Dispose() }
`
	ready := filepath.Join(t.TempDir(), "ready")
	cmd := exec.CommandContext(ctx, "powershell.exe", "-NoProfile", "-EncodedCommand", encodedPowerShell(script))
	cmd.Env = append(os.Environ(), "IMPERIUM_LOCKED_FIXTURE="+filepath.Join(root, "ZLocked.dll"), "IMPERIUM_LOCK_READY="+ready)
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	defer func() { cancel(); _ = cmd.Wait() }()
	for until := time.Now().Add(5 * time.Second); ; {
		if _, err := os.Stat(ready); err == nil {
			break
		}
		if time.Now().After(until) {
			t.Fatal("Win32 lock helper did not become ready")
		}
		time.Sleep(50 * time.Millisecond)
	}
	err = winUpdateFiles(root, zipWinTestUpdate(t, next), "v1.1.1", true)
	if err == nil || !strings.Contains(err.Error(), "cannot replace ZLocked.dll") {
		t.Fatalf("expected a mid-transaction lock: %v", err)
	}
	checkWinTestInstall(t, root, old)
	if _, err := os.Lstat(filepath.Join(root, winUpdateTransaction)); !os.IsNotExist(err) {
		t.Fatalf("rollback left unfinished transaction: %v", err)
	}
}

// Running the Go test binary as a small Windows PE fixture records a
// successful normal ShellExecute dispatch without suppressing trust prompts.
func TestMain(m *testing.M) {
	if marker := os.Getenv("IMPERIUM_RESTART_SMOKE_MARKER"); marker != "" &&
		strings.EqualFold(filepath.Base(os.Args[0]), winUpdateExe) {
		if os.WriteFile(marker, []byte("normal shell restart"), 0600) != nil {
			os.Exit(1)
		}
		os.Exit(0)
	}
	os.Exit(m.Run())
}

func TestWindowsUpdateNativeRelaunch(t *testing.T) {
	if runtime.GOOS != "windows" {
		t.Skip("requires Windows ShellExecute")
	}
	root := t.TempDir()
	self, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	if err := winCopyRegular(self, filepath.Join(root, winUpdateExe)); err != nil {
		t.Fatal(err)
	}
	marker := filepath.Join(root, "restarted")
	t.Setenv("IMPERIUM_RESTART_SMOKE_MARKER", marker)
	if err := winRestartLauncher(root); err != nil {
		t.Fatal(err)
	}
	for until := time.Now().Add(5 * time.Second); ; {
		if b, err := os.ReadFile(marker); err == nil && string(b) == "normal shell restart" {
			break
		}
		if time.Now().After(until) {
			t.Fatal("ShellExecute did not relaunch the launcher fixture")
		}
		time.Sleep(50 * time.Millisecond)
	}
}

func TestOriginalMenuClickUsesOwnedArchive(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "Audio.big")
	name := "Data/Audio/Sounds/umenucla.wav"
	wave := make([]byte, 52)
	copy(wave, "RIFF")
	binary.LittleEndian.PutUint32(wave[4:], uint32(len(wave)-8))
	copy(wave[8:], "WAVE")
	toc := 16 + 8 + len(name) + 1
	big := make([]byte, toc+len(wave))
	copy(big, "BIGF")
	binary.LittleEndian.PutUint32(big[4:], uint32(len(big)))
	binary.BigEndian.PutUint32(big[8:], 1)
	binary.BigEndian.PutUint32(big[12:], uint32(toc))
	binary.BigEndian.PutUint32(big[16:], uint32(toc))
	binary.BigEndian.PutUint32(big[20:], uint32(len(wave)))
	copy(big[24:], name)
	copy(big[toc:], wave)
	if err := os.WriteFile(path, big, 0600); err != nil {
		t.Fatal(err)
	}
	got, err := menuClickWAV(dir, "")
	if err != nil || !bytes.Equal(got, wave) {
		t.Fatalf("owned stock GUIClick sample: %v", err)
	}
	binary.BigEndian.PutUint32(big[16:], uint32(len(big)-1))
	if err := os.WriteFile(path, big, 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := menuClickWAV(dir, ""); err == nil {
		t.Fatal("out-of-bounds sample accepted")
	}
}
