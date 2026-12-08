package main

import (
	"archive/zip"
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/sha256"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path"
	"path/filepath"
	"runtime"
	"sort"
	"strings"
	"time"
	"unicode/utf16"
)

// Public QuickMatch archive linked from the upstream GeneralsX wiki. No game
// data is redistributed. Pin the exact bytes so an upstream change can't
// silently install different maps on either platform.
const packName = "QuickMatch_Maps_ZH.zip"
const packSHA = "78f2463d6c0ce9a3c4d2d0bcab4f328631c409accc007a240280e274e3448258"
const publicKey = "9OlYi9O5ut_6oc7IXroPl_9pJPOMfCVpSHQxP5wO_2w"
const packSize int64 = 5190887
const packMapCount = 22

const russianPackName = "Imperium Zero Hour Russian.big"
const russianPackURL = "https://github.com/dantemorrigan/the_dante-s_imperium/releases/download/lang-ru-v1/Imperium-Zero-Hour-Russian.big"
const russianPackSize int64 = 430087084
const russianPackSHA = "db758b0be7017ba03c4d96c7fc8028aee163ec5d9525d72e0ca7a27f49b96684"

func githubAssetHost(u *url.URL) bool {
	host := strings.ToLower(u.Hostname())
	return u.Scheme == "https" && u.User == nil &&
		(host == "github.com" || strings.HasSuffix(host, ".github.com") ||
			host == "githubusercontent.com" || strings.HasSuffix(host, ".githubusercontent.com"))
}

func megaHost(u *url.URL) bool {
	host := strings.ToLower(u.Hostname())
	return u.Scheme == "https" && u.User == nil && (host == "mega.co.nz" || strings.HasSuffix(host, ".mega.co.nz"))
}
func request(cl *http.Client, req *http.Request, limit int64) ([]byte, error) {
	resp, e := cl.Do(req)
	if e != nil {
		return nil, e
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("download HTTP %d", resp.StatusCode)
	}
	data, e := io.ReadAll(io.LimitReader(resp.Body, limit+1))
	if int64(len(data)) > limit {
		return nil, errors.New("oversized download")
	}
	return data, e
}
func verified(b []byte) bool {
	return int64(len(b)) == packSize && fmt.Sprintf("%x", sha256.Sum256(b)) == packSHA
}
func download() ([]byte, error) {
	cl := &http.Client{Timeout: 25 * time.Second, CheckRedirect: func(r *http.Request, via []*http.Request) error {
		if len(via) > 3 || !megaHost(r.URL) {
			return errors.New("unexpected download redirect")
		}
		return nil
	}}
	req, e := http.NewRequest("POST", "https://g.api.mega.co.nz/cs?id=1742177341", strings.NewReader("[{\"a\":\"g\",\"g\":1,\"p\":\"ZR5TkATQ\"}]"))
	if e != nil {
		return nil, e
	}
	req.Header.Set("Content-Type", "application/json")
	body, e := request(cl, req, 65536)
	if e != nil {
		return nil, e
	}
	var result []struct {
		Link string `json:"g"`
		Size int64  `json:"s"`
	}
	if e = json.Unmarshal(body, &result); e != nil || len(result) != 1 || result[0].Size != packSize {
		return nil, errors.New("QuickMatch source changed or is unavailable")
	}
	link, e := url.Parse(result[0].Link)
	// Older MEGA API replies use http in the URL even though the CDN supports TLS.
	if e == nil && link.Scheme == "http" {
		link.Scheme = "https"
	}
	if e != nil || !megaHost(link) {
		return nil, errors.New("invalid map download URL")
	}
	req, e = http.NewRequest("GET", link.String(), nil)
	if e != nil {
		return nil, e
	}
	data, e := request(cl, req, packSize)
	if e != nil {
		return nil, e
	}
	raw, e := base64.RawURLEncoding.DecodeString(publicKey)
	if e != nil || len(raw) != 32 {
		return nil, errors.New("invalid public archive key")
	}
	key := make([]byte, 16)
	for i := range key {
		key[i] = raw[i] ^ raw[i+16]
	}
	iv := make([]byte, 16)
	copy(iv, raw[16:24])
	block, e := aes.NewCipher(key)
	if e != nil {
		return nil, e
	}
	cipher.NewCTR(block, iv).XORKeyStream(data, data)
	if !verified(data) {
		return nil, errors.New("map archive checksum mismatch")
	}
	return data, nil
}
func mapNameAllowed(name string) bool {
	return name != "" && !strings.HasPrefix(name, ".") && !strings.ContainsAny(name, "/\\:")
}

func isMapInstalled(maps, name string) bool {
	info, err := os.Stat(filepath.Join(maps, name, name+".map"))
	return err == nil && info.Mode().IsRegular() && info.Size() > 0
}

func packInstalled(maps, marker string) bool {
	data, err := os.ReadFile(marker)
	if err != nil {
		return false
	}
	var names []string
	if json.Unmarshal(data, &names) != nil || len(names) != packMapCount {
		return false
	}
	seen := make(map[string]bool, len(names))
	for _, name := range names {
		key := strings.ToLower(name)
		if seen[key] || !mapNameAllowed(name) || !isMapInstalled(maps, name) {
			return false
		}
		seen[key] = true
	}
	return true
}

func install(maps, local string) error {
	marker := filepath.Join(maps, ".imperium-quickmatch-"+packSHA)
	if packInstalled(maps, marker) {
		return nil
	}
	var data []byte
	if info, e := os.Stat(local); e == nil && info.Size() == packSize {
		data, _ = os.ReadFile(local)
	}
	if !verified(data) {
		var e error
		data, e = download()
		if e != nil {
			return e
		}
	}
	z, e := zip.NewReader(bytes.NewReader(data), int64(len(data)))
	if e != nil {
		return e
	}
	if len(z.File) != 81 {
		return errors.New("unexpected map archive layout")
	}
	groups := map[string][]*zip.File{}
	seen := map[string]bool{}
	for _, f := range z.File {
		pieces := strings.Split(f.Name, "/")
		if len(pieces) != 2 || path.Clean(f.Name) != f.Name || strings.ContainsAny(f.Name, "\\:") || strings.HasPrefix(f.Name, ".") || !f.Mode().IsRegular() {
			return fmt.Errorf("invalid map file %q", f.Name)
		}
		k := strings.ToLower(f.Name)
		if seen[k] {
			return errors.New("duplicate archive entry")
		}
		seen[k] = true
		groups[pieces[0]] = append(groups[pieces[0]], f)
	}
	if len(groups) != packMapCount {
		return errors.New("unexpected map count")
	}
	names := make([]string, 0, len(groups))
	for name := range groups {
		names = append(names, name)
	}
	sort.Strings(names)
	if e = os.MkdirAll(maps, 0755); e != nil {
		return e
	}
	tmp, e := os.MkdirTemp(maps, ".quickmatch-")
	if e != nil {
		return e
	}
	defer os.RemoveAll(tmp)
	for _, name := range names {
		files := groups[name]
		want := name + "/" + name + ".map"
		found := false
		dst := filepath.Join(maps, name)
		if _, e := os.Lstat(dst); e == nil {
			if !isMapInstalled(maps, name) {
				return fmt.Errorf("existing folder %q has no map; left unchanged", name)
			}
			continue
		} else if !os.IsNotExist(e) {
			return e
		}
		stage := filepath.Join(tmp, name)
		if e = os.Mkdir(stage, 0755); e != nil {
			return e
		}
		for _, f := range files {
			if f.Name == want {
				found = true
			}
			rdr, e := f.Open()
			if e != nil {
				return e
			}
			contents, e := io.ReadAll(io.LimitReader(rdr, 10<<20))
			rdr.Close()
			if e != nil {
				return e
			}
			if uint64(len(contents)) != f.UncompressedSize64 {
				return errors.New("invalid map file length")
			}
			if e = os.WriteFile(filepath.Join(stage, path.Base(f.Name)), contents, 0644); e != nil {
				return e
			}
		}
		if !found {
			return fmt.Errorf("missing map file for %q", name)
		}
		if e = os.Rename(stage, dst); e != nil {
			return e
		}
	}
	manifest, e := json.Marshal(names)
	if e != nil {
		return e
	}
	stagedMarker := filepath.Join(tmp, filepath.Base(marker))
	if e = os.WriteFile(stagedMarker, manifest, 0644); e != nil {
		return e
	}
	if e = os.Rename(stagedMarker, marker); e != nil {
		return e
	}
	fmt.Fprintf(os.Stderr, "QuickMatch map pack is ready in %s\n", maps)
	return nil
}

func ps(code string) string {
	// Static PowerShell scripts only: no user strings are interpreted as code.
	b, e := exec.Command("powershell.exe", "-NoProfile", "-STA", "-Command", "[Console]::OutputEncoding=[Text.Encoding]::UTF8; "+code).Output()
	if e != nil {
		return ""
	}
	return strings.TrimSpace(strings.TrimPrefix(string(b), "\ufeff"))
}
func exists(dir, file string) bool {
	if dir == "" {
		return false
	}
	f, e := os.Stat(filepath.Join(dir, file))
	return e == nil && f.Mode().IsRegular()
}
func find(base, configDir string, zero bool) string {
	file, env, key := "INI.big", "CNC_GENERALS_PATH", "generals-folder.txt"
	names := []string{"Command and Conquer Generals", "Command & Conquer Generals", "Generals"}
	if zero {
		file, env, key = "INIZH.big", "CNC_GENERALS_ZH_PATH", "zero-hour-folder.txt"
		names = []string{"Command and Conquer Generals - Zero Hour", "Command & Conquer Generals Zero Hour", "GeneralsZH", "GeneralsMD"}
	}
	var saved []byte
	if configDir != "" {
		saved, _ = os.ReadFile(filepath.Join(configDir, key))
	}
	candidates := []string{os.Getenv(env), strings.TrimSpace(string(saved)), base}
	for _, r := range []string{base, filepath.Dir(base), filepath.Join(os.Getenv("ProgramFiles(x86)"), "EA Games"), filepath.Join(os.Getenv("ProgramFiles(x86)"), "Steam", "steamapps", "common"), filepath.Join(os.Getenv("ProgramFiles"), "EA Games"), filepath.Join(os.Getenv("ProgramFiles"), "EA Games", "Command & Conquer The Ultimate Collection")} {
		for _, n := range names {
			candidates = append(candidates, filepath.Join(r, n))
		}
	}
	for _, p := range candidates {
		if exists(p, file) {
			return p
		}
	}
	return ""
}

type launcherSettings struct {
	UILanguage   string
	GameLanguage string
	Generals     string
	ZeroHour     string
	Pack         string
	Launch       bool
}

func loadLauncherSettings(base, configDir string) launcherSettings {
	settings := launcherSettings{}
	if configDir != "" {
		if data, err := os.ReadFile(filepath.Join(configDir, "launcher.json")); err == nil {
			if json.Unmarshal(data, &settings) != nil {
				settings = launcherSettings{}
			}
		}
	}
	settings.Launch = false
	if !filepath.IsAbs(settings.Generals) || !exists(settings.Generals, "INI.big") {
		settings.Generals = find(base, configDir, false)
	}
	if !filepath.IsAbs(settings.ZeroHour) || !exists(settings.ZeroHour, "INIZH.big") {
		settings.ZeroHour = find(base, configDir, true)
	}
	if !languagePackValid(settings.Pack) && configDir != "" {
		if defaultPack := filepath.Join(configDir, russianPackName); languagePackValid(defaultPack) {
			settings.Pack = defaultPack
		}
	}
	if settings.GameLanguage != "ru" {
		settings.GameLanguage = "en"
	}
	return settings
}

func saveLauncherSettings(configDir string, settings launcherSettings) error {
	if configDir == "" {
		return errors.New("configuration folder unavailable")
	}
	if err := os.MkdirAll(configDir, 0700); err != nil {
		return err
	}
	settings.Launch = false
	data, err := json.MarshalIndent(settings, "", "  ")
	if err != nil {
		return err
	}
	f, err := os.CreateTemp(configDir, "launcher-*.json")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	if _, err = f.Write(data); err != nil {
		f.Close()
		return err
	}
	if err = f.Close(); err != nil {
		return err
	}
	return os.Rename(f.Name(), filepath.Join(configDir, "launcher.json"))
}

func languagePackValid(path string) bool {
	if !filepath.IsAbs(path) || !strings.EqualFold(filepath.Ext(path), ".big") {
		return false
	}
	info, err := os.Stat(path)
	if err != nil || !info.Mode().IsRegular() || info.Size() < 16 || info.Size() > 1<<30 {
		return false
	}
	f, err := os.Open(path)
	if err != nil {
		return false
	}
	defer f.Close()
	var header [16]byte
	if _, err = io.ReadFull(f, header[:]); err != nil {
		return false
	}
	return supportedLanguagePackHeader(header, info.Size())
}

func supportedLanguagePackHeader(header [16]byte, size int64) bool {
	count := binary.BigEndian.Uint32(header[8:12])
	start := int64(binary.BigEndian.Uint32(header[12:16]))
	return string(header[:4]) == "BIGF" && int64(binary.LittleEndian.Uint32(header[4:8])) == size &&
		count >= 1 && count <= 20000 && start > 16 && start <= size && start <= 8<<20
}

func downloadRussianPackFrom(cl *http.Client, rawURL string, expectedSize int64, expectedSHA string, destination string) error {
	req, err := http.NewRequest("GET", rawURL, nil)
	if err != nil {
		return err
	}
	resp, err := cl.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("download HTTP %d", resp.StatusCode)
	}
	if err := os.MkdirAll(filepath.Dir(destination), 0700); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(filepath.Dir(destination), "imperium-pack-*.big")
	if err != nil {
		return err
	}
	tmpName := tmp.Name()
	defer os.Remove(tmpName)
	hasher := sha256.New()
	written, err := io.Copy(io.MultiWriter(tmp, hasher), io.LimitReader(resp.Body, expectedSize+1))
	closeErr := tmp.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	if written != expectedSize {
		return fmt.Errorf("unexpected Russian pack size: got %d, want %d", written, expectedSize)
	}
	if got := fmt.Sprintf("%x", hasher.Sum(nil)); got != expectedSHA {
		return errors.New("Russian pack checksum mismatch")
	}
	if !languagePackValid(tmpName) {
		return errors.New("downloaded Russian pack failed BIG validation")
	}
	return os.Rename(tmpName, destination)
}

func ensureRussianPack(configDir string, uiLanguage string) (string, error) {
	if configDir == "" {
		return "", errors.New("configuration folder unavailable")
	}
	destination := filepath.Join(configDir, russianPackName)
	if languagePackValid(destination) {
		return destination, nil
	}
	if uiLanguage == "ru" {
		fmt.Fprintln(os.Stderr, "Скачивание русского языкового пакета (410 МБ)…")
	} else {
		fmt.Fprintln(os.Stderr, "Downloading Russian language pack (410 MB)…")
	}
	cl := &http.Client{
		Timeout: 15 * time.Minute,
		CheckRedirect: func(r *http.Request, via []*http.Request) error {
			if len(via) > 5 || !githubAssetHost(r.URL) {
				return errors.New("unexpected download redirect")
			}
			return nil
		},
	}
	if err := downloadRussianPackFrom(cl, russianPackURL, russianPackSize, russianPackSHA, destination); err != nil {
		return "", err
	}
	return destination, nil
}

func launcherArgs(settings launcherSettings) ([]string, error) {
	args := []string{"-assetPath", settings.ZeroHour, "-generalsAssetPath", settings.Generals}
	if settings.GameLanguage == "ru" {
		if !languagePackValid(settings.Pack) {
			return nil, errors.New("Russian language pack is missing or is not a BIG file")
		}
		args = append(args, "-imperium-language-pack", settings.Pack)
	}
	return args, nil
}

func encodedPowerShell(script string) string {
	units := utf16.Encode([]rune(script))
	data := make([]byte, len(units)*2)
	for i, unit := range units {
		data[2*i], data[2*i+1] = byte(unit), byte(unit>>8)
	}
	return base64.StdEncoding.EncodeToString(data)
}

func showWindowsLauncher(settings launcherSettings) (launcherSettings, error) {
	input, err := json.Marshal(settings)
	if err != nil {
		return settings, err
	}
	// The command is entirely static. Only the JSON data travels through stdin,
	// so paths including quotes, Unicode and metacharacters aren't interpreted.
	cmd := exec.Command("powershell.exe", "-NoProfile", "-STA", "-EncodedCommand", encodedPowerShell(windowsLauncherForm))
	cmd.Stdin = bytes.NewReader(input)
	output, err := cmd.Output()
	if err != nil {
		return settings, fmt.Errorf("could not open the Windows launcher: %w", err)
	}
	if err := json.Unmarshal(bytes.TrimPrefix(bytes.TrimSpace(output), []byte{0xef, 0xbb, 0xbf}), &settings); err != nil {
		return settings, fmt.Errorf("could not read settings from the Windows launcher: %w", err)
	}
	return settings, nil
}

const windowsLauncherForm = `
$ErrorActionPreference = 'Stop'
[Console]::InputEncoding = New-Object Text.UTF8Encoding($false)
[Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$prefs = [Console]::In.ReadToEnd() | ConvertFrom-Json
$prefs.Launch = $false
if ($prefs.UILanguage -notin @('en','ru')) {
  $prefs.UILanguage = 'en'
  if ([Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'ru') { $prefs.UILanguage = 'ru' }
}

$copy = @{
  en = @{
    browser='Launcher language'; game='Game language'; heading='Original game data';
    generals='Original Generals folder'; zero='Original Zero Hour folder'; pack='Russian language pack (.big)';
    missing='Not selected'; browse='Browse…'; play='Launch Zero Hour'; cancel='Close';
    en='English'; ru='Russian'; big='BIG archives (*.big)|*.big';
    genPick='Choose the original Generals folder containing INI.big.';
    zhPick='Choose the original Zero Hour folder containing INIZH.big.';
    packPick='Choose your Russian language pack for Zero Hour'; badGen='The selected folder does not contain INI.big.';
    badZh='The selected folder does not contain INIZH.big.'; badPack='Choose a readable Zero Hour BIGF archive with Russian text.';
    help='Select both original games. Russian language pack auto-downloads on launch if not chosen.';
    missingPack='Russian language pack will be downloaded automatically on launch.'
  };
  ru = @{
    browser='Язык лаунчера'; game='Язык игры'; heading='Файлы оригинальной игры';
    generals='Папка оригинальной Generals'; zero='Папка оригинальной Zero Hour'; pack='Русский языковой пакет (.big)';
    missing='Не выбрано'; browse='Обзор…'; play='Запустить Zero Hour'; cancel='Закрыть';
    en='Английский'; ru='Русский'; big='Архивы BIG (*.big)|*.big';
    genPick='Выбери папку оригинальной Generals с файлом INI.big.';
    zhPick='Выбери папку оригинальной Zero Hour с файлом INIZH.big.';
    packPick='Выбор русского пакета для Zero Hour'; badGen='В выбранной папке нет INI.big.';
    badZh='В выбранной папке нет INIZH.big.'; badPack='Нужен читаемый архив Zero Hour в формате BIGF с русским текстом.';
    help='Выбери папки обеих игр. Русский пакет скачается автоматически при запуске, если не выбран вручную.';
    missingPack='Русский пакет будет автоматически скачан при запуске.'
  }
}

function Is-Original([string]$path, [string]$name) {
  return ($path -ne '' -and [IO.Path]::IsPathRooted($path) -and [IO.File]::Exists([IO.Path]::Combine($path, $name)))
}
function Is-Pack([string]$path) {
  if ($path -eq '' -or [IO.Path]::GetExtension($path) -ine '.big' -or -not [IO.Path]::IsPathRooted($path)) { return $false }
  try {
    $stream = [IO.File]::OpenRead($path)
    try {
      if ($stream.Length -lt 16 -or $stream.Length -gt 1GB) { return $false }
      $header = New-Object byte[] 16
      if ($stream.Read($header,0,16) -ne 16) { return $false }
      if ([Text.Encoding]::ASCII.GetString($header,0,4) -ne 'BIGF' -or
          [BitConverter]::ToUInt32($header,4) -ne $stream.Length) { return $false }
      $count = [Net.IPAddress]::NetworkToHostOrder([BitConverter]::ToInt32($header,8))
      $start = [Net.IPAddress]::NetworkToHostOrder([BitConverter]::ToInt32($header,12))
      return ($count -ge 1 -and $count -le 20000 -and $start -gt 16 -and $start -le $stream.Length -and $start -le 8MB)
    } finally { $stream.Dispose() }
  } catch { return $false }
}
$form = New-Object Windows.Forms.Form
$form.Text = 'Imperium Zero Hour'
$form.StartPosition = 'CenterScreen'
$form.ClientSize = New-Object Drawing.Size(690,442)
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.AutoScaleMode = 'Dpi'
$form.Font = New-Object Drawing.Font('Segoe UI',10)
$form.BackColor = [Drawing.ColorTranslator]::FromHtml('#141920')
$form.ForeColor = [Drawing.ColorTranslator]::FromHtml('#EDF1F5')
function New-Label([int]$x, [int]$y, [int]$w, [int]$h) {
  $c = New-Object Windows.Forms.Label
  $c.Location = New-Object Drawing.Point($x,$y)
  $c.Size = New-Object Drawing.Size($w,$h)
  $form.Controls.Add($c)
  return $c
}
function New-Button([int]$x, [int]$y, [int]$w) {
  $c = New-Object Windows.Forms.Button
  $c.Location = New-Object Drawing.Point($x,$y)
  $c.Size = New-Object Drawing.Size($w,38)
  $c.FlatStyle = 'Flat'
  $form.Controls.Add($c)
  return $c
}
function New-Combo([int]$x, [int]$y) {
  $c = New-Object Windows.Forms.ComboBox
  $c.Location = New-Object Drawing.Point($x,$y)
  $c.Size = New-Object Drawing.Size(190,28)
  $c.DropDownStyle = 'DropDownList'
  $form.Controls.Add($c)
  return $c
}
$banner = New-Label 24 16 640 43
$banner.Font = New-Object Drawing.Font('Segoe UI',24,[Drawing.FontStyle]::Bold)
$banner.Text = 'ZERO HOUR'
$banner.ForeColor = [Drawing.ColorTranslator]::FromHtml('#FFAD5C')
$uiLabel = New-Label 24 66 192 22
$uiCombo = New-Combo 24 88
[void]$uiCombo.Items.AddRange(@('English','Русский'))
$uiCombo.SelectedIndex = [int]($prefs.UILanguage -eq 'ru')
$gameLabel = New-Label 237 66 200 22
$gameCombo = New-Combo 237 88
$section = New-Label 24 129 640 26
$section.Font = New-Object Drawing.Font('Segoe UI',12,[Drawing.FontStyle]::Bold)
$genLabel = New-Label 24 165 490 20
$genPath = New-Label 24 186 505 27
$genPath.AutoEllipsis = $true
$genButton = New-Button 552 171 114
$zhLabel = New-Label 24 222 490 20
$zhPath = New-Label 24 243 505 27
$zhPath.AutoEllipsis = $true
$zhButton = New-Button 552 228 114
$packLabel = New-Label 24 279 490 20
$packPath = New-Label 24 300 505 27
$packPath.AutoEllipsis = $true
$packButton = New-Button 552 285 114
$help = New-Label 24 337 646 41
$playButton = New-Button 452 385 214
$playButton.BackColor = [Drawing.ColorTranslator]::FromHtml('#FFAD5C')
$playButton.ForeColor = [Drawing.ColorTranslator]::FromHtml('#10151A')
$closeButton = New-Button 24 385 127
$form.AcceptButton = $playButton
$form.CancelButton = $closeButton

function Refresh-Paths {
  $t = $copy[$prefs.UILanguage]
  $genPath.Text = if ($prefs.Generals) { $prefs.Generals } else { $t.missing }
  $zhPath.Text = if ($prefs.ZeroHour) { $prefs.ZeroHour } else { $t.missing }
  $packPath.Text = if ($prefs.Pack) { $prefs.Pack } else { $t.missing }
  $playButton.Enabled = (Is-Original $prefs.Generals 'INI.big') -and (Is-Original $prefs.ZeroHour 'INIZH.big')
  $help.Text = if ($prefs.GameLanguage -eq 'ru' -and -not (Is-Pack $prefs.Pack)) { $t.missingPack } else { $t.help }
}
function Translate {
  $t = $copy[$prefs.UILanguage]
  $uiLabel.Text = $t.browser
  $gameLabel.Text = $t.game
  $section.Text = $t.heading
  $genLabel.Text = $t.generals
  $zhLabel.Text = $t.zero
  $packLabel.Text = $t.pack
  $genButton.Text = $zhButton.Text = $packButton.Text = $t.browse
  $closeButton.Text = $t.cancel
  $playButton.Text = $t.play
  $selectedGame = [int]($prefs.GameLanguage -eq 'ru')
  $gameCombo.Items.Clear()
  [void]$gameCombo.Items.AddRange(@($t.en,$t.ru))
  $gameCombo.SelectedIndex = $selectedGame
  Refresh-Paths
}
function Pick-Original([bool]$isZH) {
  $t = $copy[$prefs.UILanguage]
  $dialog = New-Object Windows.Forms.FolderBrowserDialog
  $dialog.ShowNewFolderButton = $false
  if ($isZH) {
    $dialog.Description = $t.zhPick
    $dialog.SelectedPath = $prefs.ZeroHour
    $filename = 'INIZH.big'; $bad = $t.badZh
  } else {
    $dialog.Description = $t.genPick
    $dialog.SelectedPath = $prefs.Generals
    $filename = 'INI.big'; $bad = $t.badGen
  }
  try {
    if ($dialog.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK) { return }
    if (-not (Is-Original $dialog.SelectedPath $filename)) {
      [void][Windows.Forms.MessageBox]::Show($form,$bad,$form.Text)
      return
    }
    if ($isZH) { $prefs.ZeroHour = $dialog.SelectedPath } else { $prefs.Generals = $dialog.SelectedPath }
    Refresh-Paths
  } finally { $dialog.Dispose() }
}
$genButton.Add_Click({ Pick-Original $false })
$zhButton.Add_Click({ Pick-Original $true })
$packButton.Add_Click({
  $t = $copy[$prefs.UILanguage]
  $dialog = New-Object Windows.Forms.OpenFileDialog
  $dialog.Title = $t.packPick
  $dialog.Filter = $t.big
  $dialog.CheckFileExists = $true
  $dialog.Multiselect = $false
  if ($prefs.Pack) { $dialog.FileName = $prefs.Pack }
  try {
    if ($dialog.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK) { return }
    if (-not (Is-Pack $dialog.FileName)) {
      [void][Windows.Forms.MessageBox]::Show($form,$t.badPack,$form.Text)
      return
    }
    $prefs.Pack = $dialog.FileName
    Refresh-Paths
  } finally { $dialog.Dispose() }
})
$gameCombo.Add_SelectedIndexChanged({
  if ($gameCombo.SelectedIndex -lt 0) { return }
  $prefs.GameLanguage = if ($gameCombo.SelectedIndex -eq 1) { 'ru' } else { 'en' }
  Refresh-Paths
})
$uiCombo.Add_SelectedIndexChanged({
  $prefs.UILanguage = if ($uiCombo.SelectedIndex -eq 1) { 'ru' } else { 'en' }
  Translate
})
$closeButton.Add_Click({ $form.Close() })
$playButton.Add_Click({
  Refresh-Paths
  if ($playButton.Enabled) {
    $prefs.Launch = $true
    $form.Close()
  }
})
Translate
try { [void]$form.ShowDialog() } finally { $form.Dispose() }
[Console]::WriteLine(($prefs | ConvertTo-Json -Compress))
`

// Match the Windows engine's Documents folder and UserDataLeafName lookup,
// including the 32-bit registry view used by original installations.
const windowsProfileQuery = `
$leaf = $null
foreach ($hive in 'CurrentUser', 'LocalMachine') {
  foreach ($view in 'Registry64', 'Registry32') {
    $root = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, $view)
    $key = $root.OpenSubKey('SOFTWARE\Electronic Arts\EA Games\Command and Conquer Generals Zero Hour')
    try {
      if ($null -ne $key) {
        $value = $key.GetValue('UserDataLeafName', $null, 'DoNotExpandEnvironmentNames')
        if ($value -is [string]) {
          $leaf = $value
          break
        }
      }
    } finally {
      if ($null -ne $key) { $key.Dispose() }
      $root.Dispose()
    }
  }
  if ($null -ne $leaf) { break }
}
@{documents = [Environment]::GetFolderPath('MyDocuments'); leaf = $leaf} | ConvertTo-Json -Compress
`

func windowsMapsDir(profile string) (string, error) {
	settings := struct {
		Documents string  `json:"documents"`
		Leaf      *string `json:"leaf"`
	}{}
	if err := json.Unmarshal([]byte(profile), &settings); err != nil || !filepath.IsAbs(settings.Documents) {
		return "", errors.New("could not resolve the Windows Documents folder")
	}
	leaf := "Command and Conquer Generals Zero Hour Data"
	if settings.Leaf != nil {
		leaf = *settings.Leaf
	}
	if leaf == "." || leaf == ".." || strings.ContainsAny(leaf, "/\\:") {
		return "", errors.New("invalid Zero Hour UserDataLeafName")
	}
	return filepath.Join(settings.Documents, leaf, "Maps"), nil
}

func run() error {
	home, e := os.UserHomeDir()
	if e != nil {
		return e
	}
	local := filepath.Join(home, "Downloads", packName)
	if len(os.Args) == 4 && os.Args[1] == "--install-maps" {
		return install(os.Args[2], os.Args[3])
	}
	if runtime.GOOS == "darwin" {
		return install(filepath.Join(home, "Library", "Application Support", "GeneralsX", "GeneralsZH", "Maps"), local)
	}
	if runtime.GOOS != "windows" {
		return errors.New("unsupported platform")
	}
	exe, e := os.Executable()
	if e != nil {
		return e
	}
	base := filepath.Dir(exe)
	configDir, _ := os.UserConfigDir()
	if configDir != "" {
		configDir = filepath.Join(configDir, "Imperium Zero Hour")
	}
	settings, e := showWindowsLauncher(loadLauncherSettings(base, configDir))
	if e != nil {
		return e
	}
	if e := saveLauncherSettings(configDir, settings); e != nil {
		msg := "Could not save launcher settings:"
		if settings.UILanguage == "ru" {
			msg = "Не удалось сохранить настройки лаунчера:"
		}
		fmt.Fprintln(os.Stderr, msg, e)
	}
	if !settings.Launch {
		return nil
	}
	gen, zh := settings.Generals, settings.ZeroHour
	if !filepath.IsAbs(gen) || !exists(gen, "INI.big") || !filepath.IsAbs(zh) || !exists(zh, "INIZH.big") {
		if settings.UILanguage == "ru" {
			return errors.New("нужны папки оригинальных Generals и Zero Hour")
		}
		return errors.New("original Generals and Zero Hour data folders are required")
	}
	if settings.GameLanguage == "ru" && !languagePackValid(settings.Pack) {
		packPath, err := ensureRussianPack(configDir, settings.UILanguage)
		if err != nil {
			if settings.UILanguage == "ru" {
				return fmt.Errorf("не удалось скачать русский языковой пакет: %w", err)
			}
			return fmt.Errorf("could not download Russian language pack: %w", err)
		}
		settings.Pack = packPath
		_ = saveLauncherSettings(configDir, settings)
	}
	args, e := launcherArgs(settings)
	if e != nil {
		if settings.UILanguage == "ru" {
			return errors.New("русский языковой пакет отсутствует или не является архивом BIG")
		}
		return e
	}
	maps, mapError := windowsMapsDir(ps(windowsProfileQuery))
	if mapError == nil {
		mapError = install(maps, local)
	}
	if mapError != nil {
		if settings.UILanguage == "ru" {
			fmt.Fprintln(os.Stderr, "Не удалось установить карты QuickMatch:", mapError)
			fmt.Fprintln(os.Stderr, "Карты: https://generalsx.org/maps. Одиночная игра и локальная сеть работают без них.")
		} else {
			fmt.Fprintln(os.Stderr, "QuickMatch maps not installed:", mapError)
			fmt.Fprintln(os.Stderr, "See https://generalsx.org/maps. Offline and LAN can run without them.")
		}
	}
	_ = os.Setenv("CNC_GENERALS_PATH", gen)
	_ = os.Setenv("CNC_GENERALS_ZH_PATH", zh)
	if info, e := os.Stat(filepath.Join(base, "fonts")); e == nil && info.IsDir() {
		_ = os.Setenv("GX_BUNDLE_FONTS", filepath.Join(base, "fonts"))
	}
	cmd := exec.Command(filepath.Join(base, "GeneralsXZH.exe"), args...)
	cmd.Dir = base
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	return cmd.Run()
}
func main() {
	if e := run(); e != nil {
		fmt.Fprintln(os.Stderr, e)
		os.Exit(1)
	}
}
