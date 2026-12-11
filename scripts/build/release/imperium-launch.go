package main

import (
	"archive/zip"
	"bytes"
	"compress/gzip"
	"context"
	"crypto/aes"
	"crypto/cipher"
	"crypto/ed25519"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"hash/crc32"
	"io"
	"io/fs"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path"
	"path/filepath"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"sync"
	"syscall"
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
	UpdateTag      string
	AutoUpdate     *bool
	UpdateChannel  string
	UILanguage     string
	GameLanguage   string
	Generals       string
	ZeroHour       string
	Pack           string
	OFSEnabled     bool
	OFSPath        string
	Launch         bool
	SetupPage      string
	Theme          string
	ControlProfile string
	DownloadSource string
	PackDetached   bool
	OFSDetached    bool
}

// Prefer an explicit, still-valid selection, but recover complete downloads
// from the launcher cache before scanning unrelated third-party installs.
func recoverLauncherGameData(settings *launcherSettings, root string) {
	if root == "" {
		return
	}
	needGen := !filepath.IsAbs(settings.Generals) || !exists(settings.Generals, "INI.big")
	needZH := !filepath.IsAbs(settings.ZeroHour) || !exists(settings.ZeroHour, "INIZH.big")
	if !needGen && !needZH {
		return
	}
	gen, zh := detectInstalledGameDirs(root)
	if needGen && gen != "" {
		settings.Generals = gen
	}
	if needZH && zh != "" {
		settings.ZeroHour = zh
	}
}

func loadLauncherSettings(base, configDir string) launcherSettings {
	settings := launcherSettings{}
	if configDir != "" {
		if data, err := os.ReadFile(filepath.Join(configDir, "launcher.json")); err == nil {
			if json.Unmarshal(data, &settings) != nil {
				settings = launcherSettings{}
			} else if settings.SetupPage == "" && settings.Generals != "" && settings.ZeroHour != "" {
				// Existing installs open the dashboard; clean installs see the wizard.
				settings.SetupPage = "home"
			}
		}
	}
	if settings.UpdateChannel != "stable" && settings.UpdateChannel != "preview" {
		settings.UpdateChannel = "stable"
		if marker, err := os.ReadFile(filepath.Join(base, winUpdateMarker)); err == nil {
			if v, ok := parseUpdateVersion(strings.TrimSpace(string(marker))); ok && len(v.pre) != 0 {
				settings.UpdateChannel = "preview"
			}
		}
	}
	settings.Launch = false
	settings.UpdateTag = ""
	if root, err := gameDownloadRoot(); err == nil {
		recoverLauncherGameData(&settings, root)
	}
	if !filepath.IsAbs(settings.Generals) || !exists(settings.Generals, "INI.big") {
		settings.Generals = find(base, configDir, false)
	}
	if !filepath.IsAbs(settings.ZeroHour) || !exists(settings.ZeroHour, "INIZH.big") {
		settings.ZeroHour = find(base, configDir, true)
	}
	if !settings.PackDetached && !languagePackValid(settings.Pack) && configDir != "" {
		if defaultPack := filepath.Join(configDir, russianPackName); languagePackValid(defaultPack) {
			settings.Pack = defaultPack
		}
	}
	if !settings.OFSDetached && detectOFSDir(settings.OFSPath) == "" {
		if ofsRoot, err := ofsDownloadRoot(); err == nil {
			if found := detectOFSDir(ofsRoot); found != "" {
				settings.OFSPath = found
			}
		}
	}
	if settings.GameLanguage != "ru" {
		settings.GameLanguage = "en"
	}
	settings.ControlProfile = normalizedControlProfile(settings.ControlProfile)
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
	settings.UpdateTag = ""
	settings.ControlProfile = normalizedControlProfile(settings.ControlProfile)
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

func downloadRussianPackFrom(cl *http.Client, rawURL string, expectedSize int64, expectedSHA string, destination string, st *statusWriter) error {
	if err := os.MkdirAll(filepath.Dir(destination), 0700); err != nil {
		return err
	}
	pending := destination + ".download.big"
	link := func() (string, error) { return rawURL, nil }
	if err := downloadGameArchiveWith(cl, link, expectedSize, expectedSHA, pending, st); err != nil {
		return err
	}
	if !languagePackValid(pending) {
		_ = os.Remove(pending)
		return errors.New("downloaded Russian pack failed BIG validation")
	}
	return os.Rename(pending, destination)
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
	return ensureRussianPackProgress(configDir, nil)
}

func normalizedControlProfile(profile string) string {
	if profile == "classic" {
		return "classic"
	}
	return "modern"
}

func launcherArgs(settings launcherSettings) ([]string, error) {
	args := []string{"-assetPath", settings.ZeroHour, "-generalsAssetPath", settings.Generals}
	if normalizedControlProfile(settings.ControlProfile) == "classic" {
		args = append(args, "-imperium-control-profile", "classic")
	}
	if settings.OFSEnabled {
		ofsDir := detectOFSDir(settings.OFSPath)
		if ofsDir == "" {
			return nil, errors.New("Operation Firestorm mod files are missing or incomplete")
		}
		// Operation Firestorm Alpha 0.3.18 is English-only; omit vanilla Russian pack so it never overrides mod strings/audio.
		args = append(args, "-mod", ofsDir)
		return args, nil
	}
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

// The Windows package embeds its backdrop to preserve the previous updater's allowlist.
var winLauncherBackdrop []byte

// Read only the original GUIClick sample; all BIG directory and file ranges are bounded.
func readMenuClick(archive string) ([]byte, error) {
	noSound := errors.New("original menu click is unavailable")
	f, err := os.Open(archive)
	if err != nil {
		return nil, noSound
	}
	defer f.Close()
	info, err := f.Stat()
	if err != nil || !info.Mode().IsRegular() {
		return nil, noSound
	}
	var h [16]byte
	if _, err := io.ReadFull(f, h[:]); err != nil || string(h[:4]) != "BIGF" || int64(binary.LittleEndian.Uint32(h[4:8])) != info.Size() {
		return nil, noSound
	}
	entries, tableEnd := int(binary.BigEndian.Uint32(h[8:12])), int(binary.BigEndian.Uint32(h[12:16]))
	if entries < 1 || entries > 20000 || tableEnd < 16 || tableEnd > 8<<20 || int64(tableEnd) > info.Size() {
		return nil, noSound
	}
	table := make([]byte, tableEnd-16)
	if _, err := io.ReadFull(f, table); err != nil {
		return nil, noSound
	}
	pos := 0
	for i := 0; i < entries; i++ {
		if len(table)-pos < 9 {
			return nil, noSound
		}
		offset := int64(binary.BigEndian.Uint32(table[pos : pos+4]))
		size := int64(binary.BigEndian.Uint32(table[pos+4 : pos+8]))
		pos += 8
		stop := bytes.IndexByte(table[pos:], 0)
		if stop < 0 || stop > 1024 {
			return nil, noSound
		}
		name := strings.ReplaceAll(string(table[pos:pos+stop]), string(byte(92)), "/")
		pos += stop + 1
		if !strings.EqualFold(name, "Data/Audio/Sounds/umenucla.wav") {
			continue
		}
		if size < 44 || size > 256<<10 || offset < int64(tableEnd) || offset+size > info.Size() {
			return nil, noSound
		}
		wav := make([]byte, size)
		if _, err := f.ReadAt(wav, offset); err != nil || string(wav[:4]) != "RIFF" || string(wav[8:12]) != "WAVE" ||
			int64(binary.LittleEndian.Uint32(wav[4:8]))+8 != size {
			return nil, noSound
		}
		return wav, nil
	}
	return nil, noSound
}

// Retail GUIClick is mono IMA ADPCM. SoundPlayer on stock Windows needs PCM.
func menuClickPCM(wav []byte) ([]byte, error) {
	bad := errors.New("unsupported original menu audio")
	le := binary.LittleEndian
	var fmtChunk, payload []byte
	var expected int
	for pos := 12; pos+8 <= len(wav); {
		size := int(le.Uint32(wav[pos+4 : pos+8]))
		if size > len(wav)-pos-8 {
			return nil, bad
		}
		block := wav[pos+8 : pos+8+size]
		switch string(wav[pos : pos+4]) {
		case "fmt ":
			fmtChunk = block
		case "data":
			payload = block
		case "fact":
			if size >= 4 {
				expected = int(le.Uint32(block))
			}
		}
		pos += 8 + size + size%2
	}
	if len(fmtChunk) < 16 || len(payload) == 0 {
		return nil, bad
	}
	format := le.Uint16(fmtChunk[:2])
	if format == 1 {
		return wav, nil
	}
	if format != 0x11 || len(fmtChunk) < 20 || le.Uint16(fmtChunk[2:4]) != 1 || le.Uint16(fmtChunk[14:16]) != 4 {
		return nil, bad
	}
	rate := le.Uint32(fmtChunk[4:8])
	align := int(le.Uint16(fmtChunk[12:14]))
	samples := int(le.Uint16(fmtChunk[18:20]))
	if rate < 8000 || rate > 96000 || align < 5 || samples != 1+2*(align-4) || expected > 192000 {
		return nil, bad
	}
	steps := [...]int{7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767}
	indexChange := [...]int{-1, -1, -1, -1, 2, 4, 6, 8}
	result := make([]byte, 44, 44+4*len(payload))
	emit := func(value int) {
		n := len(result)
		result = append(result, 0, 0)
		le.PutUint16(result[n:], uint16(int16(value)))
	}
	clamp := func(x, lo, hi int) int {
		if x < lo {
			return lo
		}
		if x > hi {
			return hi
		}
		return x
	}
	for start := 0; start+4 <= len(payload); start += align {
		end := min(start+align, len(payload))
		value, index := int(int16(le.Uint16(payload[start:]))), int(payload[start+2])
		if index > 88 {
			return nil, bad
		}
		emit(value)
		for _, octet := range payload[start+4 : end] {
			for _, code := range [2]int{int(octet & 15), int(octet >> 4)} {
				step := steps[index]
				diff := step >> 3
				if code&1 != 0 {
					diff += step >> 2
				}
				if code&2 != 0 {
					diff += step >> 1
				}
				if code&4 != 0 {
					diff += step
				}
				if code&8 != 0 {
					diff = -diff
				}
				value = clamp(value+diff, -32768, 32767)
				index = clamp(index+indexChange[code&7], 0, 88)
				emit(value)
			}
		}
	}
	sampleCount := (len(result) - 44) / 2
	if expected > 0 {
		sampleCount = min(sampleCount, expected)
		result = result[:44+sampleCount*2]
	}
	if sampleCount < 1 || sampleCount > 192000 {
		return nil, bad
	}
	copy(result, "RIFF")
	le.PutUint32(result[4:], uint32(len(result)-8))
	copy(result[8:], "WAVEfmt ")
	le.PutUint32(result[16:], 16)
	le.PutUint16(result[20:], 1)
	le.PutUint16(result[22:], 1)
	le.PutUint32(result[24:], rate)
	le.PutUint32(result[28:], rate*2)
	le.PutUint16(result[32:], 2)
	le.PutUint16(result[34:], 16)
	copy(result[36:], "data")
	le.PutUint32(result[40:], uint32(sampleCount*2))
	return result, nil
}

func menuClickWAV(generals, zh string) ([]byte, error) {
	for _, a := range []struct{ folder, name string }{{zh, "AudioZH.big"}, {generals, "Audio.big"}} {
		if !filepath.IsAbs(a.folder) {
			continue
		}
		if wav, err := readMenuClick(filepath.Join(a.folder, a.name)); err == nil {
			return wav, nil
		}
	}
	return nil, errors.New("original menu click is unavailable")
}

func showWindowsLauncher(settings launcherSettings) (launcherSettings, error) {
	input, err := json.Marshal(settings)
	if err != nil {
		return settings, err
	}
	exe, err := os.Executable()
	if err != nil {
		return settings, err
	}
	packed, stdin, err := packedLauncherCommand(windowsLauncherForm, input)
	if err != nil {
		return settings, err
	}
	// The fixed bootstrap reads the trusted embedded form and then JSON from stdin.
	// Paths including quotes, Unicode and metacharacters remain JSON data.
	statusDir, err := os.MkdirTemp("", "imperium-launcher-")
	if err != nil {
		return settings, fmt.Errorf("could not create launcher status directory: %w", err)
	}
	defer os.RemoveAll(statusDir)
	status := filepath.Join(statusDir, "download.json")
	art := ""
	if len(winLauncherBackdrop) > 0 {
		candidate := filepath.Join(statusDir, "launcher-backdrop.png")
		if os.WriteFile(candidate, winLauncherBackdrop, 0600) == nil {
			art = candidate
		}
	}
	cmd := exec.Command("powershell.exe", "-NoProfile", "-STA", "-EncodedCommand", packed)
	cmd.Env = append(os.Environ(),
		"IMPERIUM_LAUNCHER_EXE="+exe,
		"IMPERIUM_STATUS_FILE="+status,
		"IMPERIUM_LAUNCHER_ART="+art,
		"IMPERIUM_STATUS_TERMINAL_FILE="+status+".result")
	cmd.Stdin = stdin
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
[Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$prefs = [Console]::In.ReadToEnd() | ConvertFrom-Json
$prefs.Launch = $false
if (-not $prefs.PSObject.Properties['UpdateTag']) { $prefs | Add-Member NoteProperty UpdateTag '' }
$prefs.UpdateTag=''
if (-not $prefs.PSObject.Properties['SetupPage']) { $prefs | Add-Member NoteProperty SetupPage '' }
if (-not $prefs.PSObject.Properties['Theme']) { $prefs | Add-Member NoteProperty Theme '' }
if (-not $prefs.PSObject.Properties['DownloadSource']) { $prefs | Add-Member NoteProperty DownloadSource 'auto' }
if (-not $prefs.PSObject.Properties['AutoUpdate']) { $prefs | Add-Member NoteProperty AutoUpdate $true }
if ($null -eq $prefs.AutoUpdate) { $prefs.AutoUpdate=$true }
if (-not $prefs.PSObject.Properties['UpdateChannel']) { $prefs | Add-Member NoteProperty UpdateChannel 'stable' }
if ($prefs.UpdateChannel -notin @('stable','preview')) { $prefs.UpdateChannel='stable' }
$sourceValues = @('auto','yandex','google')
if ($prefs.DownloadSource -notin $sourceValues) { $prefs.DownloadSource = 'auto' }
if ($prefs.Theme -ne 'light') { $prefs.Theme = 'dark' }
if (-not $prefs.PSObject.Properties['ControlProfile']) { $prefs | Add-Member NoteProperty ControlProfile 'modern' }
if ($prefs.ControlProfile -ne 'classic') { $prefs.ControlProfile = 'modern' }
if (-not $prefs.PSObject.Properties['PackDetached']) { $prefs | Add-Member NoteProperty PackDetached $false }
if (-not $prefs.PSObject.Properties['OFSDetached']) { $prefs | Add-Member NoteProperty OFSDetached $false }
if ($prefs.UILanguage -notin @('en','ru')) {
  $prefs.UILanguage = 'en'
  if ([Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'ru') { $prefs.UILanguage = 'ru' }
}

$copy = @{
  en = @{
    browser='Launcher language'; game='Game language'; heading='Original game data';
    generals='Original Generals folder'; zero='Original Zero Hour folder'; pack='Russian language pack (.big)';
    missing='Not selected'; browse='Browse…'; play='Play'; cancel='Close';
    en='English'; ru='Russian'; big='BIG archives (*.big)|*.big';
    genPick='Choose the original Generals folder containing INI.big.';
    zhPick='Choose the original Zero Hour folder containing INIZH.big.';
    packPick='Choose your Russian language pack for Zero Hour'; badGen='The selected folder does not contain INI.big.';
    badZh='The selected folder does not contain INIZH.big.'; badPack='Choose a readable Zero Hour BIGF archive with Russian text.';
    help='Select both original games or press Download game. Russian pack: button below or auto-download on launch.';
    missingPack='Russian language pack will be downloaded automatically on launch.';
    dlGame='Download game (~1.7 GB)'; dlRu='Download Russian pack (410 MB)'; dlCancel='Cancel';
    gameReady='Game files ready · Manage'; ruReady='Russian pack installed';
    readyHelp='Game files are ready. Open Game files to see the locations.';
    filesTitle='Game files'; openGen='Open Generals'; openZh='Open Zero Hour';
    removeGame='Remove downloaded files'; keepFiles='Imported or unverified files will not be removed.';
    removeAsk='Move only the launcher-installed game files to the Recycle Bin? Saves and language packs will stay.';
    removed='Downloaded game files moved to the Recycle Bin.'; removeFailed='Game files could not be moved to the Recycle Bin.';

    dlResolve='Connecting to download source…'; dlMirror='Trying Google Drive…'; dlRetry='Connection interrupted. Retrying…'; dlDownload='Downloading'; dlVerify='Verifying checksum…'; dlExtract='Extracting';
    dlDoneGame='Game installed. Choose the language and press Launch.'; dlDoneRu='Russian pack installed.';
    dlDoneOfs='Operation Firestorm installed. Press Launch to play.';
    ofsCheck='Operation Firestorm (Alpha 0.3.18 · EN only)';
    dlOfs='Download Operation Firestorm (~725 MB)'; ofsReady='Operation Firestorm ready';
    ofsPick='Choose the Operation Firestorm mod folder containing !OFS_ALPHA_ini.big.';
    badOfs='The selected folder does not contain all Operation Firestorm .big archives.';
    playOfs='Launch Operation Firestorm';
    ofsNeedFiles='Download or select the Operation Firestorm folder to launch with the mod.';
    ofsEnNote='Operation Firestorm Alpha 0.3.18 is English-only (Russian pack is automatically disabled).';
    dlStartFail='Windows could not start the downloader';
    dlCancelled='Cancelled. The download will resume from this point.'; dlFail='Download failed';
    dlNoGen='Zero Hour installed, but base Generals (INI.big) was not found — select its folder manually.'
  };
  ru = @{
    browser='Язык лаунчера'; game='Язык игры'; heading='Файлы оригинальной игры';
    generals='Папка оригинальной Generals'; zero='Папка оригинальной Zero Hour'; pack='Русский языковой пакет (.big)';
    missing='Не выбрано'; browse='Обзор…'; play='Играть'; cancel='Закрыть';
    en='Английский'; ru='Русский'; big='Архивы BIG (*.big)|*.big';
    genPick='Выбери папку оригинальной Generals с файлом INI.big.';
    zhPick='Выбери папку оригинальной Zero Hour с файлом INIZH.big.';
    packPick='Выбор русского пакета для Zero Hour'; badGen='В выбранной папке нет INI.big.';
    badZh='В выбранной папке нет INIZH.big.'; badPack='Нужен читаемый архив Zero Hour в формате BIGF с русским текстом.';
    help='Укажи папки обеих игр или нажми «Скачать игру». Русский пакет — кнопка ниже или автозагрузка при запуске.';
    missingPack='Русский пакет будет автоматически скачан при запуске.';
    dlGame='Скачать игру (~1,7 ГБ)'; dlRu='Скачать русский пакет (410 МБ)'; dlCancel='Отмена';
    gameReady='Файлы игры готовы · Управление'; ruReady='Русский пакет установлен';
    readyHelp='Файлы игры готовы. Открой «Файлы игры», чтобы посмотреть расположение.';
    filesTitle='Файлы игры'; openGen='Открыть Generals'; openZh='Открыть Zero Hour';
    removeGame='Удалить скачанные файлы'; keepFiles='Импортированные файлы и копии без подтверждения не удаляются.';
    removeAsk='Переместить в корзину файлы, скачанные лаунчером? Сохранения и языковые пакеты останутся.';
    removed='Скачанные файлы игры перемещены в корзину.'; removeFailed='Не удалось переместить файлы в корзину.';

    dlResolve='Подключение к источнику загрузки…'; dlMirror='Пробуем Google Диск…'; dlRetry='Связь прервалась. Повторяем…'; dlDownload='Загрузка'; dlVerify='Проверка контрольной суммы…'; dlExtract='Распаковка';
    dlDoneGame='Игра установлена. Выбери язык и нажми «Запустить».'; dlDoneRu='Русский пакет установлен.';
    dlDoneOfs='Operation Firestorm установлен. Нажми «Запустить».';
    ofsCheck='Operation Firestorm (Alpha 0.3.18 · только EN)';
    dlOfs='Скачать Operation Firestorm (~725 МБ)'; ofsReady='Operation Firestorm готов';
    ofsPick='Выбери папку мода Operation Firestorm с файлом !OFS_ALPHA_ini.big.';
    badOfs='В выбранной папке нет всех архивов Operation Firestorm (.big).';
    playOfs='Запустить Operation Firestorm';
    ofsNeedFiles='Скачай или укажи папку Operation Firestorm для запуска с модом.';
    ofsEnNote='Operation Firestorm Alpha 0.3.18 только на английском (русский пакет отключается автоматически).';
    dlStartFail='Windows не смогла запустить загрузчик';
    dlCancelled='Отменено. Загрузка продолжится с этого места.'; dlFail='Ошибка загрузки';
    dlNoGen='Zero Hour установлен, но базовая Generals (INI.big) не найдена — укажи её папку вручную.'
  }
}

function Is-Original([string]$path, [string]$name) {
  if ([String]::IsNullOrWhiteSpace($path) -or -not [IO.Path]::IsPathRooted($path)) { return $false }
  $required = if ($name -eq 'INIZH.big') { @('INIZH.big','W3DZH.big','TexturesZH.big','MapsZH.big') }
              else { @('INI.big','W3D.big','Textures.big','Maps.big') }
  try {
    foreach ($archive in $required) {
      $file = New-Object IO.FileInfo([IO.Path]::Combine($path,$archive))
      if (-not $file.Exists -or $file.Length -eq 0) { return $false }
    }
    return $true
  } catch { return $false }
}
$ofsArchives = @('!OFS_ALPHA_ini.big','!OFS_ALPHA_art.big','!OFS_ALPHA_media.big','!OFS_ALPHA_lang_EN.big','!OFS_ALPHA_Maps.big','!!OFS_ALPHA_Window_16_9.big','ControlBarHDBaseZH.big','ControlBarHDEnglishZH.big')
function Is-OFS([string]$path) {
  if ($path -eq '' -or -not [IO.Path]::IsPathRooted($path)) { return $false }
  foreach ($f in $ofsArchives) {
    if (-not [IO.File]::Exists([IO.Path]::Combine($path, $f))) { return $false }
  }
  return $true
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
$screen = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$form.ClientSize = New-Object Drawing.Size([Math]::Min(1040,$screen.Width-32),[Math]::Min(650,$screen.Height-72))
$form.MinimumSize = New-Object Drawing.Size([Math]::Min(680,$screen.Width),[Math]::Min(460,$screen.Height))
$form.FormBorderStyle = 'Sizable'
$form.MaximizeBox = $true
$form.AutoScaleMode = 'Dpi'
$form.Font = New-Object Drawing.Font('Segoe UI',10)
$form.BackColor = [Drawing.ColorTranslator]::FromHtml('#141920')
$form.ForeColor = [Drawing.ColorTranslator]::FromHtml('#EDF1F5')
if ($env:IMPERIUM_LAUNCHER_EXE) {
  try { $form.Icon = [Drawing.Icon]::ExtractAssociatedIcon($env:IMPERIUM_LAUNCHER_EXE) } catch {}
}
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
  $c.Add_Click({ Play-MenuClick })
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
$script:clickPlayer=$null
$script:clickDirs=$null
function Play-MenuClick {
  if (-not $env:IMPERIUM_LAUNCHER_EXE -or -not $env:IMPERIUM_STATUS_FILE) { return }
  $key = ([string]$prefs.Generals) + '|' + ([string]$prefs.ZeroHour)
  if ($script:clickDirs -ne $key) {
    $script:clickDirs=$key
    if ($script:clickPlayer) { $script:clickPlayer.Dispose(); $script:clickPlayer=$null }
    $file=$env:IMPERIUM_STATUS_FILE + '.menu.wav'
    try {
      if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) }
      if ($prefs.Generals -or $prefs.ZeroHour) {
        $base=if($prefs.Generals){$prefs.Generals}else{'-'}
        $zh=if($prefs.ZeroHour){$prefs.ZeroHour}else{'-'}
        & $env:IMPERIUM_LAUNCHER_EXE '--launcher-menu-click' $base $zh $file 2>$null
        if ($LASTEXITCODE -eq 0 -and [IO.File]::Exists($file)) {
          $script:clickPlayer=New-Object System.Media.SoundPlayer($file)
          $script:clickPlayer.Load()
        }
      }
    } catch {}
  }
  if ($script:clickPlayer) { try { $script:clickPlayer.Play() } catch {} }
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
$dlGameButton = New-Button 24 337 300
$dlRuButton = New-Button 340 337 326
$ofsCheck = New-Object Windows.Forms.CheckBox
$ofsCheck.Location = New-Object Drawing.Point(24,386)
$ofsCheck.Size = New-Object Drawing.Size(505,24)
$ofsCheck.ForeColor = [Drawing.ColorTranslator]::FromHtml('#FFAD5C')
$ofsCheck.Font = New-Object Drawing.Font('Segoe UI',10,[Drawing.FontStyle]::Bold)
$ofsCheck.Checked = [bool]$prefs.OFSEnabled
$form.Controls.Add($ofsCheck)
$ofsPath = New-Label 24 410 505 22
$ofsPath.AutoEllipsis = $true
$ofsButton = New-Button 552 388 114
$dlOfsButton = New-Button 24 435 642
$dlProgress = New-Object Windows.Forms.ProgressBar
$dlProgress.Location = New-Object Drawing.Point(24,483)
$dlProgress.Size = New-Object Drawing.Size(505,16)
$form.Controls.Add($dlProgress)
$dlStatus = New-Label 24 503 505 20
$dlCancelButton = New-Button 552 479 114
$dlCancelButton.Enabled = $false
if (-not $env:IMPERIUM_LAUNCHER_EXE) { $dlGameButton.Enabled = $false; $dlRuButton.Enabled = $false; $dlOfsButton.Enabled = $false }
$help = New-Label 24 528 646 38
$playButton = New-Button 452 572 214
$playButton.BackColor = [Drawing.ColorTranslator]::FromHtml('#FFAD5C')
$playButton.ForeColor = [Drawing.ColorTranslator]::FromHtml('#10151A')
$closeButton = New-Button 24 572 127
$form.AcceptButton = $playButton
$form.CancelButton = $closeButton

# Retain the proven file/download controls, but lay them out page by page.
$lex = @{
  en = @{
    home='Home'; settings='Settings'; theme='Theme'; light='Light'; dark='Dark'; back='Back';
    controls='Game controls'; modern='Modern'; classic='Classic';
    modernHint='WASD: camera · Space: pause menu · Esc: deselect · Shift: queue buildings';
    classicHint='Arrows: camera · Esc: pause menu · Space: last radar event · No Shift building queue';
    next='Next'; skip='Skip for now'; finish='Finish'; full='Full screen (F11)'; fullOff='Exit full screen (F11)';
    again='Run setup again'; check='Check files'; checked='Both game folders passed verification.';
    checkBad='Check both folders. Some required archives are missing.';
    welcome='Welcome to Imperium'; welcomeHint='A community port of Zero Hour for modern systems. Play the original campaign or bring friends into a cross-platform match.';
    files='Install the game files'; filesHint='Download Generals and Zero Hour or select the folders yourself. Next becomes available when both folders pass verification.';
    russian='Russian localization'; russianHint='Install the Russian text pack for the original game, or continue in English. You can change this later.';
    mod='Operation Firestorm'; modHint='An optional fan-made overhaul. It runs in English and does not replace the original game.';
    done='Ready for deployment'; doneHint='Your game files are ready. Change paths, language or the mod any time in Settings.';
    homeHint='Original campaigns, skirmishes with AI and battles with friends.';
    settingsHint='Check the game folders, choose a language, manage downloads or enable Operation Firestorm.';
    faqHint='Everything you need to get into a match together.';
    faqProject='What is Imperium?'; faqProjectBody='An unofficial port of C&C Generals: Zero Hour. GeneralsX brought the cross-platform engine, TheSuperHackers modernized its foundations, and EA released the original source. Operation Firestorm is a separate mod. Thanks to these teams and the Generals Online community.';
    faqCross='Crossplay'; faqCrossBody='Use the same Imperium release, map, mod version and simulation rate on Mac, Windows and Android.';
    faqLAN='Same network'; faqLANBody='On the same Wi-Fi or wired network, one player creates a room in Network. The others join it or enter the host''s local IP in Direct Connect.';
    faqWAN='Internet · Direct Connect'; faqWANBody='Share the host''s public IPv4 or invite code. If needed, forward UDP 8086 and 8088 to the host''s local IP and allow the game through its firewall.';
    faqNAT='No reply?'; faqNATBody='An invite code only shortens the address. It does not open ports or bypass carrier NAT. Try another host or ask the provider for a reachable public IPv4.';
    links='Project and contributors'; ea='EA source code'; detached='Unlink'; detachAsk='Unlink this selection? The files themselves will be kept.';
    statusReady='Verified'; statusMissing='Not ready'; statusOptional='Optional'; statusActive='Enabled'; statusInactive='Installed · off';
  };
  ru = @{
    home='Главная'; settings='Настройки'; theme='Тема'; light='Светлая'; dark='Тёмная'; back='Назад';
    controls='Управление в игре'; modern='Современное'; classic='Классическое';
    modernHint='WASD: камера · Пробел: меню паузы · Esc: снять выделение · Shift: очередь построек';
    classicHint='Стрелки: камера · Esc: меню паузы · Пробел: последнее событие радара · Без очереди построек через Shift';
    next='Далее'; skip='Пропустить'; finish='Финиш'; full='Полный экран (F11)'; fullOff='Выйти из полного экрана (F11)';
    again='Пройти настройку заново'; check='Проверить файлы'; checked='Обе игровые папки прошли проверку.';
    checkBad='Проверьте обе папки: некоторых обязательных архивов не хватает.';
    welcome='Добро пожаловать в Imperium'; welcomeHint='Любительский порт Zero Hour для современных устройств. Играйте в кампанию или соберите друзей в кроссплатформенном матче.';
    files='Установите файлы игры'; filesHint='Скачайте Generals и Zero Hour или выберите существующие папки. Кнопка «Далее» станет доступна, когда обе папки пройдут проверку.';
    russian='Русская локализация'; russianHint='Установите русский текст для оригинальной игры или продолжите на английском. Это можно изменить позже.';
    mod='Operation Firestorm'; modHint='Необязательный фанатский мод. Он запускается на английском и не заменяет оригинал.';
    done='Всё готово к игре'; doneHint='Файлы игры готовы. Папки, язык и мод можно изменить в настройках в любой момент.';
    homeHint='Оригинальные кампании, схватки с ботами и матчи с друзьями.';
    settingsHint='Проверьте игровые папки, выберите язык, управляйте загрузками и включайте Operation Firestorm.';
    faqHint='Всё, что нужно, чтобы сыграть вместе.';
    faqProject='Что такое Imperium?'; faqProjectBody='Неофициальный порт C&C Generals: Zero Hour. GeneralsX дал кроссплатформенный движок, TheSuperHackers обновили его основу, а EA опубликовала исходники оригинала. Operation Firestorm — отдельный мод. Спасибо этим командам и сообществу Generals Online!';
    faqCross='Кроссплей'; faqCrossBody='На Mac, Windows и Android должны совпадать выпуск Imperium, карта, версия мода и частота симуляции.';
    faqLAN='Одна локальная сеть'; faqLANBody='Подключитесь к одной сети. Один игрок создаёт комнату в меню «Сеть», остальные заходят или вводят его локальный IP в Direct Connect.';
    faqWAN='Интернет · Direct Connect'; faqWANBody='Хост делится публичным IPv4 или кодом приглашения. Если нужно, пробросьте UDP 8086 и 8088 на локальный IP хоста и разрешите игре входящие подключения.';
    faqNAT='Хост не отвечает?'; faqNATBody='Код только сокращает адрес. Он не открывает порты и не обходит NAT оператора. Попробуйте другого хоста или запросите публичный IPv4 у провайдера.';
    links='Проект и авторы'; ea='Исходный код EA'; detached='Отвязать'; detachAsk='Отвязать выбранный путь? Сами файлы останутся на месте.';
    statusReady='Проверены'; statusMissing='Не готовы'; statusOptional='Необязательно'; statusActive='Включён'; statusInactive='Установлен · выключён';
  }
}
$palettes = @{
  dark = @{ base='#10151D'; top='#0D1118'; panel='#1A2230'; line='#3C4B60'; ink='#EDF1F5'; fog='#B4BFCE'; accent='#FFAD5C'; onAccent='#10151A'; good='#95FFB5'; ready='#224B36'; goodEdge='#53D381'; link='#9AC5FF' };
  light = @{ base='#F5F2EB'; top='#E8E2D6'; panel='#FFFEFA'; line='#ADA394'; ink='#222831'; fog='#4B5665'; accent='#8A430C'; onAccent='#FFFFFF'; good='#1B5A3A'; ready='#DEEFE4'; goodEdge='#36825B'; link='#19588B' }
}
function Color([string]$key) { return [Drawing.ColorTranslator]::FromHtml($palettes[$prefs.Theme][$key]) }

# Use the Windows text renderer and system UI families for everyday controls.
# The bundled display face is reserved for the wordmark and large page title.
$fontFiles = New-Object Drawing.Text.PrivateFontCollection
$brandFamily = $null
if ($env:IMPERIUM_LAUNCHER_EXE) {
  $fontRoot = Join-Path ([IO.Path]::GetDirectoryName($env:IMPERIUM_LAUNCHER_EXE)) 'fonts'
  $brandPath = Join-Path $fontRoot 'RussoOne-Regular.ttf'
  try {
    if ([IO.File]::Exists($brandPath)) {
      $fontFiles.AddFontFile($brandPath)
      $brandFamily = $fontFiles.Families | Where-Object { $_.Name -eq 'Russo One' } | Select-Object -First 1
    }
  } catch {}
}
function Brand-Font([int]$size) {
  if ($brandFamily) { return (New-Object Drawing.Font($brandFamily,$size)) }
  return (New-Object Drawing.Font('Segoe UI',$size,[Drawing.FontStyle]::Bold))
}
function Emphasis-Font([int]$size) {
  $candidate = New-Object Drawing.Font('Segoe UI Semibold',$size)
  if ($candidate.Name -eq 'Segoe UI Semibold') { return $candidate }
  $candidate.Dispose()
  return (New-Object Drawing.Font('Segoe UI',$size,[Drawing.FontStyle]::Bold))
}
$bodyFont = New-Object Drawing.Font('Segoe UI',11)
$buttonFont = Emphasis-Font 11
$displayFont = Brand-Font 28
$brandFont = Brand-Font 15
$tagFont = New-Object Drawing.Font('Segoe UI',10)
$headingFont = Emphasis-Font 13

$bar = New-Object Windows.Forms.Panel
$bar.Dock = 'Top'
$bar.Height = 62
$body = New-Object Windows.Forms.Panel
$body.Dock = 'Fill'
$body.AutoScroll = $true
$script:backdropSource=$null
$script:backdropKey=''
if ($env:IMPERIUM_LAUNCHER_ART) {
  try {
    $original=[Drawing.Image]::FromFile($env:IMPERIUM_LAUNCHER_ART)
    try { $script:backdropSource=New-Object Drawing.Bitmap($original,390,219) } finally { $original.Dispose() }
  } catch {}
}
function Update-LauncherBackdrop {
  if (-not $script:backdropSource) { return }
  $w=[Math]::Min(1280,$body.ClientSize.Width);$h=[Math]::Max(1,[int]($w*$body.ClientSize.Height/[Math]::Max(1,$body.ClientSize.Width)))
  if ($w -lt 2 -or $h -lt 2) { return }
  $key="$w/$h/$($prefs.Theme)"
  if ($script:backdropKey -eq $key) { return }
  $canvas=New-Object Drawing.Bitmap($w,$h)
  $g=[Drawing.Graphics]::FromImage($canvas)
  try {
    $g.InterpolationMode=[Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $src=$script:backdropSource
    $scale=[Math]::Max($w/[double]$src.Width,$h/[double]$src.Height)
    $dw=[int][Math]::Ceiling($src.Width*$scale);$dh=[int][Math]::Ceiling($src.Height*$scale)
    $g.DrawImage($src,[int](($w-$dw)/2),[int](($h-$dh)/2),$dw,$dh)
    $base=Color 'base'
    $veil=New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb($(if($prefs.Theme -eq 'light'){205}else{157}),$base))
    try { $g.FillRectangle($veil,0,0,$w,$h) } finally { $veil.Dispose() }
    $path=New-Object Drawing.Drawing2D.GraphicsPath
    try {
      $path.AddEllipse([int](-.22*$w),[int](-.29*$h),[int](1.44*$w),[int](1.58*$h))
      $edge=New-Object Drawing.Drawing2D.PathGradientBrush($path)
      try {
        $edge.CenterColor=[Drawing.Color]::FromArgb(0,$base)
        $edge.SurroundColors=[Drawing.Color[]]@([Drawing.Color]::FromArgb(250,$base))
        $g.FillRectangle($edge,0,0,$w,$h)
      } finally { $edge.Dispose() }
    } finally { $path.Dispose() }
  } catch {
    $g.Dispose();$canvas.Dispose();return
  }
  $g.Dispose()
  $old=$body.BackgroundImage
  $body.BackgroundImageLayout='Stretch'
  $body.BackgroundImage=$canvas
  $script:backdropKey=$key
  if ($old) { $old.Dispose() }
}
$footer = New-Object Windows.Forms.Panel
$footer.Dock = 'Bottom'
$footer.Height = 62
$homeButton = New-Button 0 0 122
$faqButton = New-Button 0 0 80
$settingsButton = New-Button 0 0 133
$nextButton = New-Button 0 0 165
$backButton = New-Button 0 0 120
$themeLabel = New-Label 0 0 100 24
$themeCombo = New-Combo 0 0
$controlProfileLabel = New-Label 0 0 215 24
$controlProfileCombo = New-Combo 0 0
$controlProfileHint = New-Label 0 0 340 48
$sourceLabel = New-Label 0 0 300 24
$sourceCombo = New-Combo 0 0
$fullscreenButton = New-Button 0 0 240
$againButton = New-Button 0 0 240
$verifyButton = New-Button 0 0 168
$unlinkModButton = New-Button 0 0 127
$unlinkPackButton = New-Button 0 0 127
$tag = New-Label 0 0 600 22
$title = New-Label 0 0 600 48
$intro = New-Label 0 0 600 50
$filesCard = New-Label 0 0 300 48
$languageCard = New-Label 0 0 300 48
$modCard = New-Label 0 0 300 48
$updateAuto=New-Object Windows.Forms.CheckBox
$form.Controls.Add($updateAuto)
$updateChannel=New-Combo 0 0
$updateSection=New-Label 0 0 320 27
$updateStatus=New-Label 0 0 630 58
$updateCheckButton=New-Button 0 0 250
$updateActionButton=New-Button 0 0 250
$updateHomeButton=New-Button 0 0 240
$updateCopy=@{
 en=@{ title='Launcher updates'; automatic='Check automatically'; stable='Stable only'; preview='Stable and previews'
  checkButton='Check for updates'; downloadButton='Install and restart'; folder='Open GitHub releases'; notification='Launcher update'; idle='Updates are checked on GitHub.'
  'release-check'='Checking GitHub…'; current='Already up to date:'; available='Update available:'; ready='Verified ZIP ready. Open its folder and extract it to a new location:'
  download='Downloading update…'; retry='Connection interrupted; retrying…'; resolve='Connecting to GitHub…'; verify='Verifying ZIP checksum…'
  unversioned='This package has no release version. Download a versioned package from GitHub.'
  'check-error'='Could not check GitHub. Try again later.'; 'metadata-error'='GitHub has no verified Windows ZIP for this release yet.'; 'download-error'='The update could not be downloaded or verified. Try again.'
  signature='Verifying publisher signature…'; 'signature-error'='This release has no valid publisher signature. Automatic installation is disabled.'
  'zone-error'='Windows could not mark the archive as downloaded. No files were replaced.'
  bootstrap='Install the new Windows ZIP once to enable one-click updates.'; 'install-ready'='Verified. Restarting…'
  'busy-files'='Wait for the game-file download to finish before installing the launcher update.' }
 ru=@{ title='Обновления лаунчера'; automatic='Проверять автоматически'; stable='Только стабильные'; preview='Стабильные и пре-релизы'
  checkButton='Проверить обновления'; downloadButton='Установить и перезапустить'; folder='Открыть релизы на GitHub'; notification='Обновление лаунчера'; idle='Обновления проверяются на GitHub.'
  'release-check'='Проверяем GitHub…'; current='Установлена актуальная версия:'; available='Доступно обновление:'; ready='ZIP проверен. Откройте папку и распакуйте архив в новое место:'
  download='Скачиваем обновление…'; retry='Связь прервалась, повторяем…'; resolve='Подключаемся к GitHub…'; verify='Проверяем контрольную сумму ZIP…'
  unversioned='В этой сборке нет номера версии. Скачайте релизную сборку с GitHub.'
  'check-error'='Не удалось проверить GitHub. Попробуйте позже.'; 'metadata-error'='На GitHub ещё нет ZIP для Windows с контрольной суммой.'; 'download-error'='Не удалось скачать или проверить обновление. Попробуйте ещё раз.'
  signature='Проверяем подпись издателя…'; 'signature-error'='У выпуска нет действительной подписи издателя. Автоустановка отключена.'
  'zone-error'='Windows не смогла пометить архив как скачанный. Файлы не изменены.'
  bootstrap='Один раз установите новый ZIP для Windows, чтобы включить обновление в один клик.'; 'install-ready'='Проверено. Перезапускаем…'
  'busy-files'='Дождитесь загрузки игровых файлов перед установкой обновления лаунчера.' }
}
$faqPanel = New-Object Windows.Forms.RichTextBox
$faqPanel.ReadOnly = $true
$faqPanel.DetectUrls = $false
$faqPanel.BorderStyle = 'None'
$faqPanel.ScrollBars = 'None'
$faqPanel.TabStop = $true
$faqPanel.AccessibleName = 'FAQ'
$form.Controls.Add($faqPanel)
$creditButtons = @()
foreach ($link in @(
  @('Imperium · GitHub','https://github.com/dantemorrigan/the_dante-s_imperium'),
  @('GeneralsX','https://github.com/fbraz3/GeneralsX'),
  @('TheSuperHackers','https://github.com/TheSuperHackers/GeneralsGameCode'),
  @('EA','https://github.com/electronicarts/CnC_Generals_Zero_Hour'),
  @('Generals Online','https://www.generals.online/'),
  @('Operation Firestorm · ModDB','https://www.moddb.com/mods/operation-firestorm')
)) {
  $button = New-Button 0 0 210
  $button.Text = $link[0]
  $button.Tag = $link[1]
  $button.Add_Click({ param($sender,$eventArgs) try { [void][Diagnostics.Process]::Start([string]$sender.Tag) } catch {} })
  $creditButtons += $button
}
foreach ($node in @($form.Controls)) {
  if ($node -in @($banner,$homeButton,$faqButton,$settingsButton)) { $bar.Controls.Add($node) }
  elseif ($node -in @($backButton,$nextButton,$closeButton)) { $footer.Controls.Add($node) }
  else { $body.Controls.Add($node) }
}
$form.Controls.AddRange(@($body,$footer,$bar))
$banner.Text = 'IMPERIUM'
$footer.AccessibleName = 'Navigation'
$script:full = $false
$script:themeRendering = $false
$script:page = if ($prefs.SetupPage -in @('welcome','files','russian','firestorm','finish','home')) {
  $prefs.SetupPage
} else { 'welcome' }
$prefs.SetupPage = $script:page
$steps = @('welcome','files','russian','firestorm','finish')
if ($script:page -in @('russian','firestorm','finish') -and (-not ((Is-Original $prefs.Generals 'INI.big') -and (Is-Original $prefs.ZeroHour 'INIZH.big')))) {
  $script:page = $prefs.SetupPage = 'files'
}
$script:revealTimer = New-Object Windows.Forms.Timer
$script:revealTimer.Interval = 15
$script:revealTimer.Add_Tick({
  $form.Opacity = [Math]::Min(1,$form.Opacity+0.07)
  if ($form.Opacity -ge 1) { $script:revealTimer.Stop() }
})

function Press-Next {
  if ($script:dlProc -or ($script:page -in @('files','finish') -and -not (Game-Ready))) { return }
  switch ($script:page) {
    'welcome' { Navigate 'files' }
    'files' { Navigate 'russian' }
    'russian' {
      if (-not (Is-Pack $prefs.Pack)) { $gameCombo.SelectedIndex=0 }
      Navigate 'firestorm'
    }
    'firestorm' {
      if (-not (Is-OFS $prefs.OFSPath)) { $ofsCheck.Checked=$false }
      Navigate 'finish'
    }
    'finish' {
      if ([Windows.Forms.SystemInformation]::IsMenuAnimationEnabled) { $form.Opacity=0.58; $script:revealTimer.Start() }
      Navigate 'home'
    }
  }
}
function Navigate([string]$destination) {
  if ($script:dlProc) { return }
  $script:page = $destination
  if ($destination -in $steps -or $destination -eq 'home') { $prefs.SetupPage = $destination }
  $body.AutoScrollPosition = New-Object Drawing.Point(0,0)
  $dlStatus.Text = ''
  Render-Page
  Refresh-Paths
}
function Toggle-Full {
  if ($script:full) {
    $form.WindowState = 'Normal'
    $form.FormBorderStyle = 'Sizable'
    $form.Bounds = $script:beforeFullscreen
    $form.WindowState = $script:beforeState
  } else {
    $script:beforeState = $form.WindowState
    $script:beforeFullscreen = if ($form.WindowState -eq 'Maximized') { $form.RestoreBounds } else { $form.Bounds }
    $monitor = [Windows.Forms.Screen]::FromControl($form)
    $form.WindowState = 'Normal'
    $form.FormBorderStyle = 'None'
    $form.Bounds = $monitor.Bounds
  }
  $script:full = -not $script:full
  Render-Page
}
$form.KeyPreview = $true
$form.Add_KeyDown({
  param($sender,$eventArgs)
  if ($eventArgs.KeyCode -eq 'F11') { Toggle-Full; $eventArgs.SuppressKeyPress=$true }
  elseif ($eventArgs.KeyCode -eq 'Escape' -and $script:full) { Toggle-Full; $eventArgs.SuppressKeyPress=$true }
})
$nextButton.Add_Click({ Press-Next })
$backButton.Add_Click({
  $index = [Array]::IndexOf($steps,$script:page)
  if ($index -gt 0) { Navigate $steps[$index-1] }
})
$homeButton.Add_Click({ Navigate 'home' })
$settingsButton.Add_Click({ Navigate 'settings' })
$faqButton.Add_Click({ Navigate 'faq' })
$againButton.Add_Click({ Navigate 'welcome' })
$fullscreenButton.Add_Click({ Toggle-Full })
$verifyButton.Add_Click({
  $v = $lex[$prefs.UILanguage]
  $dlStatus.Text = if (Game-Ready) { $v.checked } else { $v.checkBad }
  Refresh-Paths
})
$sourceCombo.Add_SelectedIndexChanged({
  if ($script:sourceRendering -or $sourceCombo.SelectedIndex -lt 0) { return }
  $prefs.DownloadSource = $sourceValues[$sourceCombo.SelectedIndex]
})
$themeCombo.Add_SelectedIndexChanged({
  if ($script:themeRendering -or $themeCombo.SelectedIndex -lt 0) { return }
  $prefs.Theme = if ($themeCombo.SelectedIndex -eq 1) { 'light' } else { 'dark' }
  Render-Page
})
$controlProfileCombo.Add_SelectedIndexChanged({
  if ($script:themeRendering -or $controlProfileCombo.SelectedIndex -lt 0) { return }
  $prefs.ControlProfile = if ($controlProfileCombo.SelectedIndex -eq 1) { 'classic' } else { 'modern' }
  Refresh-Paths
})
function Confirm-Unlink {
  $v = $lex[$prefs.UILanguage]
  return ([Windows.Forms.MessageBox]::Show($form,$v.detachAsk,$v.settings,
    [Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,
    [Windows.Forms.MessageBoxDefaultButton]::Button2) -eq [Windows.Forms.DialogResult]::Yes)
}
$unlinkPackButton.Add_Click({
  if (Confirm-Unlink) { $prefs.Pack=''; $prefs.PackDetached=$true; $gameCombo.SelectedIndex=0; Refresh-Paths }
})
$unlinkModButton.Add_Click({
  if (Confirm-Unlink) { $prefs.OFSPath=''; $prefs.OFSDetached=$true; $ofsCheck.Checked=$false; Refresh-Paths }
})

function Position-Control($control,[int]$x,[int]$y,[int]$w,[int]$h) {
  $control.SetBounds($x,$y,[Math]::Max(1,$w),$h)
  $control.Visible = $true
}
function Body-Width {
  return [Math]::Min(1120,[Math]::Max(400,$body.ClientSize.Width-56))
}
function Compose-FAQ {
  $v = $lex[$prefs.UILanguage]
  $faqPanel.Clear()
  foreach ($sectionName in @('faqProject','faqCross','faqLAN','faqWAN','faqNAT','links')) {
    $faqPanel.SelectionColor = Color 'accent'
    $faqPanel.SelectionFont = $headingFont
    $faqPanel.AppendText($v[$sectionName] + [Environment]::NewLine)
    if ($sectionName -eq 'links') { break }
    $content = $v[$sectionName+'Body']
    $fragments = [Regex]::Split($content,'(UDP 8086|8088|Direct Connect|IPv4)')
    foreach ($fragment in $fragments) {
      if ($fragment -match '^(UDP 8086|8088|Direct Connect|IPv4)$') {
        $faqPanel.SelectionFont = $buttonFont; $faqPanel.SelectionColor = Color 'accent'
      } else {
        $faqPanel.SelectionFont = $bodyFont; $faqPanel.SelectionColor = Color 'ink'
      }
      $faqPanel.AppendText($fragment)
    }
    $faqPanel.AppendText([Environment]::NewLine + [Environment]::NewLine)
  }
  $faqPanel.SelectionStart=0
}
function Render-Page {
  $v = $lex[$prefs.UILanguage]
  $t = $copy[$prefs.UILanguage]
  $form.SuspendLayout(); $body.SuspendLayout(); $bar.SuspendLayout(); $footer.SuspendLayout()
  try {
    $body.AutoScrollMinSize = New-Object Drawing.Size(0,0)
    $form.BackColor = Color 'base'
    $bar.BackColor = $footer.BackColor = Color 'top'
    $form.ForeColor = Color 'ink'
    $wizard = $script:page -in $steps
    foreach ($control in @($body.Controls)+@($bar.Controls)+@($footer.Controls)) {
      $control.Visible = $false
      $control.ForeColor = Color 'ink'
      $control.BackColor = Color 'base'
      if ($control -is [Windows.Forms.Label] -or $control -is [Windows.Forms.ButtonBase]) {
        $control.UseCompatibleTextRendering = $false
        $control.Font = if ($control -is [Windows.Forms.Button]) { $buttonFont } else { $bodyFont }
      } elseif ($control -is [Windows.Forms.ComboBox] -or $control -is [Windows.Forms.TextBoxBase]) {
        $control.Font = $bodyFont
      }
      if ($control -is [Windows.Forms.Button]) {
        $control.BackColor = Color 'panel'
        $control.FlatAppearance.BorderColor = Color 'line'
      } elseif ($control -is [Windows.Forms.ComboBox]) {
        $control.BackColor = Color 'panel'
      }
    }
    $banner.Font=$brandFont; $banner.UseCompatibleTextRendering=($null -ne $brandFamily); $banner.ForeColor=Color 'accent'; $banner.BackColor=Color 'top'
    Position-Control $banner 25 19 200 30
    $homeButton.Text=$v.home; $faqButton.Text='FAQ'; $settingsButton.Text=$v.settings
    if (-not $wizard) {
      $right = $bar.ClientSize.Width-24
      Position-Control $settingsButton ($right-133) 12 133 38
      Position-Control $faqButton ($right-223) 12 80 38
      Position-Control $homeButton ($right-355) 12 122 38
      $selectedNav = switch ($script:page) { 'home' {$homeButton} 'settings' {$settingsButton} 'faq' {$faqButton} }
      $selectedNav.BackColor=Color 'accent'; $selectedNav.ForeColor=Color 'onAccent'
    }
    $footerRight=$footer.ClientSize.Width-24
    $backButton.Text=$v.back; $closeButton.Text=$t.cancel
    if ($wizard) {
      if ($script:page -ne 'welcome') { Position-Control $backButton 24 11 120 38 }
      Position-Control $nextButton ($footerRight-165) 11 165 38
      $nextButton.BackColor=Color 'accent'; $nextButton.ForeColor=Color 'onAccent'
      $form.AcceptButton=$nextButton
      $form.CancelButton=$null
    } else {
      Position-Control $closeButton ($footerRight-127) 11 127 38
      $form.AcceptButton = if ($script:page -eq 'home') {$playButton} else {$null}
      $form.CancelButton = $closeButton
    }
    $width = Body-Width
    $left = [Math]::Max(24,($body.ClientSize.Width-$width)/2)
    $right = $left+$width
    $tag.Font=$tagFont; $tag.ForeColor=Color 'accent'
    $title.Font=$displayFont
    $title.UseCompatibleTextRendering=($null -ne $brandFamily)
    $intro.ForeColor=Color 'fog'
    Update-LauncherBackdrop
    if ($body.BackgroundImage) {
      foreach ($overlayLabel in @($tag,$title,$intro,$help)) { $overlayLabel.BackColor=[Drawing.Color]::Transparent }
    }
    $stepIndex=[Array]::IndexOf($steps,$script:page)
    $tag.Text = if ($wizard) { ('IMPERIUM   /   {0:00} / 05' -f ($stepIndex+1)) } else { 'THE DANTE''S IMPERIUM' }
    $title.Text = switch ($script:page) {
      'welcome' {$v.welcome} 'files' {$v.files} 'russian' {$v.russian} 'firestorm' {$v.mod}
      'finish' {$v.done} 'home' {'ZERO HOUR'} 'faq' {'FAQ'} 'settings' {$v.settings}
    }
    $intro.Text = switch ($script:page) {
      'welcome' {$v.welcomeHint} 'files' {$v.filesHint} 'russian' {$v.russianHint} 'firestorm' {$v.modHint}
      'finish' {$v.doneHint} 'home' {if ($prefs.OFSEnabled) {'Operation Firestorm'} else {$v.homeHint}}
      'faq' {$v.faqHint} 'settings' {$v.settingsHint}
    }
    Position-Control $tag $left 28 $width 22
    Position-Control $title $left 57 $width 58
    Position-Control $intro $left 125 $width 56
    $y=190
    if ($script:page -eq 'welcome' -or $script:page -eq 'settings') {
      Position-Control $uiLabel $left $y 205 23
      Position-Control $uiCombo $left ($y+25) 205 30
      if ($script:page -eq 'settings') {
        $themeLabel.Text=$v.theme
        $script:themeRendering=$true
        try {
          $themeCombo.Items.Clear()
          [void]$themeCombo.Items.AddRange(@($v.dark,$v.light))
          $themeCombo.SelectedIndex=[int]($prefs.Theme -eq 'light')
          $controlProfileCombo.Items.Clear()
          [void]$controlProfileCombo.Items.AddRange(@($v.modern,$v.classic))
          $controlProfileCombo.SelectedIndex=[int]($prefs.ControlProfile -eq 'classic')
        } finally { $script:themeRendering=$false }
        Position-Control $themeLabel ($left+222) $y 158 23
        Position-Control $themeCombo ($left+222) ($y+25) 158 30
        $fullscreenButton.Text=if ($script:full) { $v.fullOff } else { $v.full }
        Position-Control $fullscreenButton ($left+395) ($y+19) ([Math]::Min(240,$width-395)) 38
      }
      $y+=78
    }
    if ($script:page -eq 'settings') {
      $controlProfileLabel.Text=$v.controls
      $controlProfileCombo.AccessibleName=$v.controls
      $controlProfileHint.ForeColor=Color 'fog'
      Position-Control $controlProfileLabel $left $y 215 24
      Position-Control $controlProfileCombo $left ($y+25) 215 30
      Position-Control $controlProfileHint ($left+232) ($y+17) ($width-232) 48
      $y+=76
    }
    if ($script:page -eq 'settings') {
      $u=$updateCopy[$prefs.UILanguage]
      $updateSection.Text=$u.title
      $updateSection.Font=$headingFont
      $updateAuto.Text=$u.automatic
      $updateAuto.Font=$bodyFont
      $updateCheckButton.Text=$u.checkButton
      $updateChannel.AccessibleName=$u.title
      $script:updateRendering=$true
      try {
        $updateAuto.Checked=$prefs.AutoUpdate
        $updateChannel.Items.Clear()
        [void]$updateChannel.Items.AddRange(@($u.stable,$u.preview))
        $updateChannel.SelectedIndex=[int]($prefs.UpdateChannel -eq 'preview')
      } finally { $script:updateRendering=$false }
      Position-Control $updateSection $left $y 360 28
      Position-Control $updateAuto $left ($y+32) ([Math]::Min(350,$width-250)) 30
      Position-Control $updateChannel ($right-230) ($y+32) 230 30
      Position-Control $updateCheckButton $left ($y+70) 250 38
      Position-Control $updateActionButton ($left+265) ($y+70) 250 38
      Position-Control $updateStatus $left ($y+115) $width 52
      Update-Display
      $y+=178
    }
    if ($script:page -in @('files','firestorm','settings')) {
      $sourceLabel.Text = if ($prefs.UILanguage -eq 'ru') { 'Источник загрузки' } else { 'Download source' }
      $script:sourceRendering = $true
      try {
        $sourceCombo.Items.Clear()
        if ($prefs.UILanguage -eq 'ru') {
          [void]$sourceCombo.Items.AddRange(@('Авто (Яндекс → Google)','Яндекс Диск','Google Диск'))
        } else {
          [void]$sourceCombo.Items.AddRange(@('Auto (Yandex → Google)','Yandex Disk','Google Drive'))
        }
        $sourceCombo.SelectedIndex = [Array]::IndexOf($sourceValues, $prefs.DownloadSource)
      } finally { $script:sourceRendering = $false }
      Position-Control $sourceLabel $left $y 280 23
      Position-Control $sourceCombo $left ($y+25) 280 30
      $sourceCombo.Enabled = -not $script:dlProc
      $y+=67
    }
    if ($script:page -in @('files','settings')) {
      Position-Control $genLabel $left $y ($width-150) 23
      Position-Control $genPath $left ($y+24) ($width-150) 28
      Position-Control $genButton ($right-136) ($y+6) 136 38
      Position-Control $zhLabel $left ($y+57) ($width-150) 23
      Position-Control $zhPath $left ($y+81) ($width-150) 28
      Position-Control $zhButton ($right-136) ($y+63) 136 38
      Position-Control $dlGameButton $left ($y+112) ([Math]::Min(320,$width-177)) 38
      $verifyButton.Text=$v.check
      Position-Control $verifyButton ($right-168) ($y+112) 168 38
      $y+=170
    }
    if ($script:page -in @('russian','settings')) {
      Position-Control $gameLabel $left $y 215 24
      Position-Control $gameCombo $left ($y+25) 215 30
      Position-Control $packLabel $left ($y+66) ($width-150) 23
      Position-Control $packPath $left ($y+90) ($width-150) 28
      Position-Control $packButton ($right-136) ($y+72) 136 38
      Position-Control $dlRuButton $left ($y+121) ([Math]::Min(340,$width-150)) 38
      if ($script:page -eq 'settings') {
        $unlinkPackButton.Text=$v.detached
        Position-Control $unlinkPackButton ($right-127) ($y+121) 127 38
      }
      $y+=180
    }
    if ($script:page -in @('firestorm','settings')) {
      Position-Control $ofsCheck $left $y ($width-150) 29
      Position-Control $ofsPath $left ($y+30) ($width-150) 27
      Position-Control $ofsButton ($right-136) ($y+8) 136 38
      Position-Control $dlOfsButton $left ($y+62) ([Math]::Min(340,$width-150)) 38
      if ($script:page -eq 'settings') {
        $unlinkModButton.Text=$v.detached
        Position-Control $unlinkModButton ($right-127) ($y+62) 127 38
      }
      $y+=114
    }
    if ($script:page -in @('finish','home')) {
      $cardLeft=if ($script:page -eq 'home' -and $width -gt 775) { $right-360 } else { $left }
      $cardY=$y
      if ($script:page -eq 'home') {
        $playButton.BackColor=Color 'accent'; $playButton.ForeColor=Color 'onAccent'
        Position-Control $playButton $left $y 280 58
        Position-Control $help $left ($y+73) ([Math]::Min(400,$width)) 50
        if ($cardLeft -eq $left) { $cardY+=130 }
      }
      $i=0
      foreach ($card in @($filesCard,$languageCard,$modCard)) {
        $card.BorderStyle='FixedSingle'
        $card.Padding=New-Object Windows.Forms.Padding(12,0,12,0)
        $card.TextAlign='MiddleLeft'
        $card.Font=$buttonFont
        Position-Control $card $cardLeft ($cardY+($i*57)) ([Math]::Min(360,$width)) 48
        $i++
      }
      $y=$cardY+175
      if ($script:page -eq 'home') {
        Position-Control $updateHomeButton $left $y 250 38
        Update-Display
        $y+=45
      }
    }
    if ($script:page -in @('files','russian','firestorm','settings')) {
      Position-Control $dlProgress $left $y ($width-150) 15
      Position-Control $dlStatus $left ($y+20) ($width-150) 62
      Position-Control $dlCancelButton ($right-136) ($y+4) 136 38
      $y+=88
    }
    if ($script:page -eq 'settings') {
      $againButton.Text=$v.again
      Position-Control $againButton $left $y 265 38
      $y+=51
    }
    if ($script:page -eq 'faq') {
      $faqPanel.BackColor=Color 'base'
      # No nested scrolling: resize the FAQ box to its wrapped text, then scroll the page.
      Position-Control $faqPanel $left $y $width 1300
      Compose-FAQ
      $last=[Math]::Max(0,$faqPanel.TextLength-1)
      $faqHeight=[Math]::Max(350,$faqPanel.GetPositionFromCharIndex($last).Y+35)
      $faqPanel.Height=$faqHeight
      $y+=$faqHeight+5
      for ($i=0; $i -lt $creditButtons.Count; $i++) {
        $cw=[int](($width-12)/2)
        Position-Control $creditButtons[$i] ($left+($i % 2)*($cw+12)) ($y+[Math]::Floor($i/2)*45) $cw 38
        $creditButtons[$i].ForeColor=Color 'link'
      }
      $creditButtons[3].Text=$v.ea
      $y+=142
    }
    $body.AutoScrollMinSize=New-Object Drawing.Size(0,($y+26))
  } finally { $footer.ResumeLayout(); $bar.ResumeLayout(); $body.ResumeLayout(); $form.ResumeLayout() }
}
$form.Add_Resize({ Render-Page; Refresh-Paths })

function Game-Ready {
  return ((Is-Original $prefs.Generals 'INI.big') -and (Is-Original $prefs.ZeroHour 'INIZH.big'))
}
function Paint-Status([Windows.Forms.Button]$button, [bool]$ready) {
  $button.BackColor = Color $(if ($ready) {'ready'} else {'panel'})
  $button.ForeColor = Color $(if ($ready) {'good'} else {'ink'})
  $button.FlatAppearance.BorderColor = Color $(if ($ready) {'goodEdge'} else {'line'})
}
function Refresh-Paths {
  $t = $copy[$prefs.UILanguage]
  $genPath.Text = if ($prefs.Generals) { $prefs.Generals } else { $t.missing }
  $zhPath.Text = if ($prefs.ZeroHour) { $prefs.ZeroHour } else { $t.missing }
  $packPath.Text = if ($prefs.Pack) { $prefs.Pack } else { $t.missing }
  $ofsPath.Text = if ($prefs.OFSPath) { $prefs.OFSPath } else { $t.missing }
  $gameReady = Game-Ready
  $packReady = Is-Pack $prefs.Pack
  $ofsReady = Is-OFS $prefs.OFSPath
  $ofsOn = [bool]$prefs.OFSEnabled
  $idle = -not $script:dlProc
  $playButton.Enabled = $idle -and $gameReady -and (-not $ofsOn -or $ofsReady)
  $playButton.Text = if ($ofsOn) { $t.playOfs } else { $t.play }
  $genButton.Enabled = $zhButton.Enabled = $packButton.Enabled = $ofsButton.Enabled = $ofsCheck.Enabled = $idle
  $gameCombo.Enabled = $idle -and (-not $ofsOn)
  $dlGameButton.Text = if ($gameReady) { $t.gameReady } else { $t.dlGame }
  $dlRuButton.Text = if ($packReady) { $t.ruReady } else { $t.dlRu }
  $dlOfsButton.Text = if ($ofsReady) { $t.ofsReady } else { $t.dlOfs }
  $dlGameButton.Enabled = $idle -and ($gameReady -or [bool]$env:IMPERIUM_LAUNCHER_EXE)
  $dlRuButton.Enabled = $idle -and ($packReady -or [bool]$env:IMPERIUM_LAUNCHER_EXE)
  $dlOfsButton.Enabled = $idle -and ($ofsReady -or [bool]$env:IMPERIUM_LAUNCHER_EXE)
  Paint-Status $dlGameButton $gameReady
  Paint-Status $dlRuButton $packReady
  Paint-Status $dlOfsButton $ofsReady
  $help.Text = if ($ofsOn -and -not $ofsReady) { $t.ofsNeedFiles } elseif ($ofsOn) { $t.ofsEnNote } elseif ($prefs.GameLanguage -eq 'ru' -and -not $packReady) { $t.missingPack } elseif ($gameReady) { $t.readyHelp } else { $t.help }
  $v=$lex[$prefs.UILanguage]
  $controlProfileHint.Text=if ($prefs.ControlProfile -eq 'classic') {$v.classicHint} else {$v.modernHint}
  $controlProfileCombo.Enabled=$idle
  $nextButton.Enabled=$idle -and ($script:page -notin @('files','finish') -or $gameReady)
  $skip=($script:page -eq 'russian' -and -not $packReady) -or ($script:page -eq 'firestorm' -and -not $ofsReady)
  $nextButton.Text=if ($script:page -eq 'finish') {$v.finish} elseif ($skip) {$v.skip} else {$v.next}
  $backButton.Enabled=$homeButton.Enabled=$settingsButton.Enabled=$faqButton.Enabled=$againButton.Enabled=$verifyButton.Enabled=$idle
  $unlinkPackButton.Enabled=$idle -and $packReady
  $unlinkModButton.Enabled=$idle -and $ofsReady
  $fileState=if ($gameReady) {$v.statusReady} else {$v.statusMissing}
  $langState=if ($ofsOn) { $t.en + ' · Firestorm' } elseif ($prefs.GameLanguage -eq 'ru' -and $packReady) { $t.ru } elseif ($prefs.GameLanguage -eq 'ru') { $v.statusMissing } else { $t.en }
  $modState=if ($ofsOn -and $ofsReady) {$v.statusActive} elseif ($ofsOn) {$v.statusMissing} elseif ($ofsReady) {$v.statusInactive} else {$v.statusOptional}
  $filesCard.Text=$t.filesTitle + '   /   ' + $fileState
  $languageCard.Text=$t.game + '   /   ' + $langState
  $modCard.Text='Operation Firestorm   /   ' + $modState
  $readyFlags=@($gameReady,($ofsOn -or $prefs.GameLanguage -eq 'en' -or $packReady),($ofsOn -and $ofsReady))
  $cards=@($filesCard,$languageCard,$modCard)
  for ($i=0;$i -lt $cards.Count;$i++) {
    $cards[$i].BackColor=Color $(if ($readyFlags[$i]) {'ready'} else {'panel'})
    $cards[$i].ForeColor=Color $(if ($readyFlags[$i]) {'good'} else {'ink'})
  }
  if ($script:page -eq 'home') {
    $intro.Text=if ($ofsOn) {'Operation Firestorm'} else {$v.homeHint}
  }
}
function Translate {
  $t = $copy[$prefs.UILanguage]
  $uiLabel.Text = $t.browser
  $gameLabel.Text = $t.game
  $section.Text = $t.heading
  $genLabel.Text = $t.generals
  $zhLabel.Text = $t.zero
  $packLabel.Text = $t.pack
  $ofsCheck.Text = $t.ofsCheck
  $genButton.Text = $zhButton.Text = $packButton.Text = $ofsButton.Text = $t.browse
  $closeButton.Text = $t.cancel
  $playButton.Text = if ($prefs.OFSEnabled) { $t.playOfs } else { $t.play }
  $dlGameButton.Text = $t.dlGame
  $dlRuButton.Text = $t.dlRu
  $dlOfsButton.Text = $t.dlOfs
  $dlCancelButton.Text = $t.dlCancel
  $selectedGame = [int]($prefs.GameLanguage -eq 'ru')
  $gameCombo.Items.Clear()
  [void]$gameCombo.Items.AddRange(@($t.en,$t.ru))
  $gameCombo.SelectedIndex = $selectedGame
  Render-Page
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
    $prefs.PackDetached = $false
    if ($script:page -eq 'russian') { $gameCombo.SelectedIndex=1 }
    Refresh-Paths
  } finally { $dialog.Dispose() }
})
$ofsCheck.Add_CheckedChanged({
  $prefs.OFSEnabled = [bool]$ofsCheck.Checked
  Refresh-Paths
})
$ofsButton.Add_Click({
  $t = $copy[$prefs.UILanguage]
  $dialog = New-Object Windows.Forms.FolderBrowserDialog
  $dialog.ShowNewFolderButton = $false
  $dialog.Description = $t.ofsPick
  if ($prefs.OFSPath) { $dialog.SelectedPath = $prefs.OFSPath }
  try {
    if ($dialog.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK) { return }
    if (-not (Is-OFS $dialog.SelectedPath)) {
      [void][Windows.Forms.MessageBox]::Show($form,$t.badOfs,$form.Text)
      return
    }
    $prefs.OFSPath = $dialog.SelectedPath
    $prefs.OFSDetached = $false
    $prefs.OFSEnabled = $true
    $ofsCheck.Checked = $true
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
    if ($script:updateBusy -and $script:updateInstall) { return }
    $prefs.Launch = $true
    $form.Close()
  }
})
$script:dlProc = $null
$script:dlCancelled = $false
$script:dlKind = ''
$dlTimer = New-Object Windows.Forms.Timer
$dlTimer.Interval = 200
function Set-DlBusy([bool]$busy) {
  $sourceCombo.Enabled = -not $busy
  $dlCancelButton.Enabled = $busy
  Refresh-Paths
}
function Read-Status {
  # Go emits BOM-less UTF-8. Windows PowerShell 5.1 otherwise reads the ANSI
  # codepage, corrupting Cyrillic and other non-ASCII installation paths.
  foreach ($file in @($env:IMPERIUM_STATUS_TERMINAL_FILE, $env:IMPERIUM_STATUS_FILE)) {
    if (-not $file) { continue }
    try { return (Get-Content -LiteralPath $file -Encoding UTF8 -Raw -EA Stop | ConvertFrom-Json) } catch {}
  }
  return $null
}
function Use-DownloadedFolders($result) {
  if (-not $result -or -not (Is-Original $result.generals 'INI.big') -or
      -not (Is-Original $result.zeroHour 'INIZH.big')) { return $false }
  if (-not (Is-Original $prefs.Generals 'INI.big')) { $prefs.Generals = $result.generals }
  if (-not (Is-Original $prefs.ZeroHour 'INIZH.big')) { $prefs.ZeroHour = $result.zeroHour }
  return (Game-Ready)
}
function Find-DownloadedFolders {
  try {
    $out = & $env:IMPERIUM_LAUNCHER_EXE '--find-local-game' 2>$null
    if ($LASTEXITCODE -eq 0 -and $out) { return ($out | ConvertFrom-Json) }
  } catch {}
  return $null
}
function Start-Download([string]$kind) {
  if ($script:dlProc -or ($script:updateBusy -and $script:updateInstall) -or -not $env:IMPERIUM_LAUNCHER_EXE) { return }
  if (($kind -eq '--download-game' -and (Game-Ready)) -or
      ($kind -eq '--download-russian' -and (Is-Pack $prefs.Pack)) -or
      ($kind -eq '--download-ofs' -and (Is-OFS $prefs.OFSPath))) { return }
  if ($kind -eq '--download-game' -and (Use-DownloadedFolders (Find-DownloadedFolders))) {
    $dlStatus.Text = $copy[$prefs.UILanguage].dlDoneGame
    Refresh-Paths
    return
  }
  foreach ($file in @($env:IMPERIUM_STATUS_TERMINAL_FILE, $env:IMPERIUM_STATUS_FILE)) {
    if ($file) { Remove-Item -LiteralPath $file -EA SilentlyContinue }
  }
  $psi = New-Object Diagnostics.ProcessStartInfo
  $psi.FileName = $env:IMPERIUM_LAUNCHER_EXE
  $psi.Arguments = $kind
  $psi.EnvironmentVariables["IMPERIUM_DOWNLOAD_SOURCE"] = $prefs.DownloadSource
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $script:dlCancelled = $false
  try {
    $script:dlProc = [Diagnostics.Process]::Start($psi)
    if (-not $script:dlProc) { throw 'No downloader process' }
  } catch {
    $native = $_.Exception
    while ($native.InnerException -and -not ($native -is [ComponentModel.Win32Exception])) {
      $native = $native.InnerException
    }
    $code = if ($native -is [ComponentModel.Win32Exception]) { ' (Win32 ' + $native.NativeErrorCode + ')' } else { '' }
    $script:dlProc = $null
    Set-DlBusy $false
    $dlStatus.Text = $copy[$prefs.UILanguage].dlStartFail + $code + ': ' + $native.Message
    return
  }
  $script:dlKind = $kind
  $dlStatus.Text = $copy[$prefs.UILanguage].dlResolve
  $dlProgress.Style = 'Marquee'; $dlProgress.Value = 0
  Set-DlBusy $true
  $dlTimer.Start()
}
function Show-Progress($s) {
  $t = $copy[$prefs.UILanguage]
  if ($s.type -eq 'progress' -and $s.total -gt 0) {
    $dlProgress.Style = 'Continuous'
    $pct = [int](100 * $s.done / $s.total); if ($pct -gt 100) { $pct = 100 }
    $dlProgress.Value = $pct
    if ($s.stage -eq 'extract') {
      $dlStatus.Text = '{0} {1}% ({2}/{3})' -f $t.dlExtract,$pct,$s.done,$s.total
    } else {
      $label = if ($s.stage -eq 'verify') { $t.dlVerify } else { $t.dlDownload }
      $mb = '{0:N0} / {1:N0} MB' -f ($s.done/1MB), ($s.total/1MB)
      $speed = if ($s.bps -gt 0) { ' - {0:N1} MB/s' -f ($s.bps/1MB) } else { '' }
      $dlStatus.Text = "$label $mb$speed ($pct%)"
    }
  } elseif ($s.type -eq 'stage') {
    $dlProgress.Style = 'Marquee'
    $dlStatus.Text = switch ($s.stage) {
      'verify' { $t.dlVerify } 'extract' { $t.dlExtract } 'resolve' { $t.dlResolve } 'mirror' { $t.dlMirror } 'retry' { $t.dlRetry } default { $t.dlDownload }
    }
  }
}
$dlTimer.Add_Tick({
  if (-not $script:dlProc) { $dlTimer.Stop(); return }
  $s = Read-Status
  if ($s) { Show-Progress $s }
  if (-not $script:dlProc.HasExited) { return }
  $code = $script:dlProc.ExitCode
  $script:dlProc.Dispose(); $script:dlProc = $null
  $dlTimer.Stop()
  $s = Read-Status
  $t = $copy[$prefs.UILanguage]
  $dlProgress.Style = 'Continuous'
  Set-DlBusy $false
  if ($script:dlCancelled) {
    $dlStatus.Text = $t.dlCancelled
    $script:dlCancelled = $false
  } elseif ($code -eq 0 -and $script:dlKind -eq '--download-game' -and
            ((Use-DownloadedFolders $s) -or (Use-DownloadedFolders (Find-DownloadedFolders)))) {
    $dlProgress.Value = 100
    $dlStatus.Text = $t.dlDoneGame
    Refresh-Paths
  } elseif ($code -eq 0 -and $script:dlKind -eq '--download-russian' -and
            $s -and $s.type -eq 'done' -and (Is-Pack $s.pack)) {
    $dlProgress.Value = 100
    $prefs.Pack = $s.pack
    $prefs.PackDetached = $false
    $gameCombo.SelectedIndex = 1
    $dlStatus.Text = $t.dlDoneRu
    Refresh-Paths
  } elseif ($code -eq 0 -and $script:dlKind -eq '--download-ofs' -and
            $s -and $s.type -eq 'done' -and (Is-OFS $s.mod)) {
    $dlProgress.Value = 100
    $prefs.OFSPath = $s.mod
    $prefs.OFSDetached = $false
    $prefs.OFSEnabled = $true
    $ofsCheck.Checked = $true
    $dlStatus.Text = $t.dlDoneOfs
    Refresh-Paths
  } else {
    $msg = if ($s -and $s.message) { $s.message } else { "exit $code" }
    $dlStatus.Text = $t.dlFail + ': ' + $msg
  }
})
function Show-GameFiles {
  $t = $copy[$prefs.UILanguage]
  $details = New-Object Windows.Forms.Form
  $details.Text = $t.filesTitle
  $details.StartPosition = 'CenterParent'
  $details.ClientSize = New-Object Drawing.Size(620,195)
  $details.FormBorderStyle = 'FixedDialog'
  $details.MaximizeBox = $false
  $details.MinimizeBox = $false
  $details.Font = $form.Font
  $details.ForeColor = $form.ForeColor
  $details.BackColor = $form.BackColor
  function Add-FilesButton([string]$label, [int]$x, [int]$y, [int]$width) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $label
    $b.Location = New-Object Drawing.Point($x,$y)
    $b.Size = New-Object Drawing.Size($width,34)
    $b.FlatStyle = 'Flat'
    $b.BackColor = Color 'panel'
    $b.ForeColor = Color 'ink'
    $b.FlatAppearance.BorderColor = Color 'line'
    $details.Controls.Add($b)
    return $b
  }
  $pathBox = New-Object Windows.Forms.TextBox
  $pathBox.Multiline = $true
  $pathBox.ReadOnly = $true
  $pathBox.BackColor = Color 'panel'
  $pathBox.ForeColor = Color 'ink'
  $pathBox.WordWrap = $false
  $pathBox.ScrollBars = 'Horizontal'
  $pathBox.Location = New-Object Drawing.Point(16,16)
  $pathBox.Size = New-Object Drawing.Size(587,67)
  $pathBox.Lines = @(('Generals: ' + $prefs.Generals), ('Zero Hour: ' + $prefs.ZeroHour))
  $details.Controls.Add($pathBox)
  $openGen = Add-FilesButton $t.openGen 16 93 170
  $openZh = Add-FilesButton $t.openZh 198 93 170
  $openGen.Add_Click({ try { [void][Diagnostics.Process]::Start($prefs.Generals) } catch {} })
  $openZh.Add_Click({ try { [void][Diagnostics.Process]::Start($prefs.ZeroHour) } catch {} })
  $canRemove = $false
  if ($env:IMPERIUM_LAUNCHER_EXE) {
    try {
      $null = & $env:IMPERIUM_LAUNCHER_EXE '--managed-game-files' $prefs.Generals $prefs.ZeroHour 2>$null
      $canRemove = $LASTEXITCODE -eq 0
    } catch {}
  }
  if ($canRemove) {
    $remove = Add-FilesButton $t.removeGame 16 145 300
    $remove.Add_Click({
      $answer = [Windows.Forms.MessageBox]::Show($details, $t.removeAsk, $t.filesTitle,
        [Windows.Forms.MessageBoxButtons]::YesNo, [Windows.Forms.MessageBoxIcon]::Warning,
        [Windows.Forms.MessageBoxDefaultButton]::Button2)
      if ($answer -ne [Windows.Forms.DialogResult]::Yes) { return }
      $trashed = $false
      try {
        $null = & $env:IMPERIUM_LAUNCHER_EXE '--trash-game-files' $prefs.Generals $prefs.ZeroHour 2>$null
        $trashed = $LASTEXITCODE -eq 0
      } catch {}
      if (-not $trashed) {
        [void][Windows.Forms.MessageBox]::Show($details, $t.removeFailed, $t.filesTitle)
        return
      }
      $prefs.Generals = ''
      $prefs.ZeroHour = ''
      $dlStatus.Text = $t.removed
      $details.Close()
      Refresh-Paths
    })
  } else {
    $protected = New-Object Windows.Forms.Label
    $protected.Text = $t.keepFiles
    $protected.Location = New-Object Drawing.Point(16,145)
    $protected.Size = New-Object Drawing.Size(420,38)
    $details.Controls.Add($protected)
  }
  $dismiss = Add-FilesButton $t.cancel 476 145 127
  $dismiss.DialogResult = [Windows.Forms.DialogResult]::Cancel
  $details.CancelButton = $dismiss
  try { [void]$details.ShowDialog($form) } finally { $details.Dispose() }
}
$dlGameButton.Add_Click({
  if (Game-Ready) { Show-GameFiles } else { Start-Download '--download-game' }
})
$dlRuButton.Add_Click({
  if (Is-Pack $prefs.Pack) {
    $t = $copy[$prefs.UILanguage]
    [void][Windows.Forms.MessageBox]::Show($form, $prefs.Pack, $t.ruReady)
  } else { Start-Download '--download-russian' }
})
$dlOfsButton.Add_Click({
  if (Is-OFS $prefs.OFSPath) {
    $t = $copy[$prefs.UILanguage]
    [void][Windows.Forms.MessageBox]::Show($form, $prefs.OFSPath, $t.ofsReady)
  } else { Start-Download '--download-ofs' }
})
$dlCancelButton.Add_Click({
  if ($script:dlProc) { $script:dlCancelled = $true; try { $script:dlProc.Kill() } catch {} }
})
$form.Add_FormClosing({ if ($script:dlProc) { try { $script:dlProc.Kill() } catch {} }; $script:revealTimer.Stop() })
$script:updateProc = $null
$script:updateResult = $null
$script:updateReport = $null
$script:updateBusy = $false
$script:updateAutomatic = $false
$script:updateInstall = $false
$script:updateRendering = $false
$updateTimer = New-Object Windows.Forms.Timer
$updateTimer.Interval = 250
function Update-Display {
  $u=$updateCopy[$prefs.UILanguage]
  $state=if ($script:updateReport) {$script:updateReport.stage} else {'idle'}
  if (-not $u.ContainsKey($state)) { $state='check-error' }
  $updateStatus.Text=$u[$state]
  if ($script:updateReport -and $script:updateReport.version) {
    $updateStatus.Text+='  '+$script:updateReport.version
  }
  if ($script:updateBusy -and $script:updateReport -and $script:updateReport.total -gt 0) {
    $pct=[Math]::Min(100,[int](100.0*$script:updateReport.done/$script:updateReport.total))
    $updateStatus.Text+='  '+$pct.ToString()+'%'
  }
  $updateCheckButton.Enabled=$updateChannel.Enabled=-not $script:updateBusy
  $updateActionButton.Enabled=(-not $script:updateBusy) -and $state -in @('available','bootstrap','signature-error')
  $updateActionButton.Text=if ($state -in @('bootstrap','signature-error')) {$u.folder} else {$u.downloadButton}
  if ($script:page -eq 'home') {
    $updateHomeButton.Text=$u.notification
    $updateHomeButton.Visible=$state -in @('available','ready')
  }
}
function Start-ReleaseUpdate([string]$mode,[bool]$automatic) {
  if ($script:updateBusy -or -not $env:IMPERIUM_LAUNCHER_EXE -or -not $env:IMPERIUM_STATUS_FILE) { return }
  $script:updateResult=$env:IMPERIUM_STATUS_FILE+'.update.result'
  $script:updateProgress=$env:IMPERIUM_STATUS_FILE+'.update'
  Remove-Item -LiteralPath $script:updateResult,$script:updateProgress -EA SilentlyContinue
  $psi=New-Object Diagnostics.ProcessStartInfo
  $psi.FileName=$env:IMPERIUM_LAUNCHER_EXE
  $psi.Arguments='--release-update '+$mode+' '+$prefs.UpdateChannel
  $psi.EnvironmentVariables['IMPERIUM_STATUS_FILE']=$script:updateProgress
  $psi.EnvironmentVariables['IMPERIUM_STATUS_TERMINAL_FILE']=$script:updateResult
  $psi.UseShellExecute=$false
  $psi.CreateNoWindow=$true
  $script:updateAutomatic=$automatic
  $script:updateInstall=$mode -eq 'prepare'
  $script:updateBusy=$true
  $script:updateReport=@{stage='release-check'}
  try {
    $script:updateProc=[Diagnostics.Process]::Start($psi)
    if (-not $script:updateProc) { throw 'No updater process' }
    $updateTimer.Start()
  } catch {
    $script:updateBusy=$false
    $script:updateReport=@{stage='check-error'}
  }
  Update-Display
}
$updateTimer.Add_Tick({
  if (-not $script:updateProc) { return }
  if ($script:updateProc.HasExited) {
    $updateTimer.Stop()
    $script:updateProc.Dispose()
    $script:updateProc=$null
    $script:updateBusy=$false
    try { $script:updateReport=Get-Content -LiteralPath $script:updateResult -Encoding UTF8 -Raw -EA Stop | ConvertFrom-Json }
    catch { $script:updateReport=@{stage='check-error'} }
    if ($script:updateInstall -and $script:updateReport.stage -eq 'install-ready' -and $script:updateReport.version) {
      $prefs.UpdateTag=[string]$script:updateReport.version
      $prefs.Launch=$false
      $form.Close()
      return
    }
    $script:updateInstall=$false
  } else {
    try { $script:updateReport=Get-Content -LiteralPath $script:updateProgress -Encoding UTF8 -Raw -EA Stop | ConvertFrom-Json } catch {}
  }
  Update-Display
})
$updateAuto.Add_CheckedChanged({
  if ($script:updateRendering) { return }
  $prefs.AutoUpdate=$updateAuto.Checked
  if ($prefs.AutoUpdate) {
    Start-ReleaseUpdate 'check' $true
  } elseif ($script:updateBusy -and $script:updateAutomatic -and $script:updateProc) {
    $updateTimer.Stop()
    try { $script:updateProc.Kill() } catch {}
    $script:updateProc.Dispose()
    $script:updateProc=$null
    $script:updateBusy=$false
    $script:updateReport=$null
    Update-Display
  }
})
$updateChannel.Add_SelectedIndexChanged({
  if ($script:updateRendering -or $updateChannel.SelectedIndex -lt 0) { return }
  $prefs.UpdateChannel=if ($updateChannel.SelectedIndex -eq 1) {'preview'} else {'stable'}
  $script:updateReport=$null
  if ($prefs.AutoUpdate) { Start-ReleaseUpdate 'check' $true } else { Update-Display }
})
$updateCheckButton.Add_Click({ Start-ReleaseUpdate 'check' $false })
$updateHomeButton.Add_Click({ Navigate 'settings' })
$updateActionButton.Add_Click({
  if ($script:updateBusy -or -not $script:updateReport) {return}
  if ($script:updateReport.stage -eq 'available') {
    if ($script:dlProc) {
      $updateStatus.Text=$updateCopy[$prefs.UILanguage]['busy-files']
    } else {
      Start-ReleaseUpdate 'prepare' $false
    }
    return
  }
  if ($script:updateReport.stage -in @('bootstrap','signature-error')) {
    try { [void][Diagnostics.Process]::Start('https://github.com/dantemorrigan/the_dante-s_imperium/releases') } catch {}
  }
})
$form.Add_Shown({ if ($prefs.AutoUpdate) { Start-ReleaseUpdate 'check' $true } })
$form.Add_FormClosing({
  $updateTimer.Stop()
  if ($script:updateProc) { try { $script:updateProc.Kill() } catch {}; $script:updateProc.Dispose() }
})
$form.Add_FormClosed({
  if ($script:clickPlayer) { $script:clickPlayer.Dispose() }
  $art=$body.BackgroundImage;$body.BackgroundImage=$null
  if ($art) { $art.Dispose() }
  if ($script:backdropSource) { $script:backdropSource.Dispose() }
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

// --- Game data downloads from pinned primary and mirror archives ------------
// Pinned by exact size + SHA-256 advertised by the public API. Override the
// source without a rebuild via IMPERIUM_GAME_SHARE_URL (custom shares are
// verified against their own advertised metadata).

const gamePackName = "cnc.zip"
const gamePackSize int64 = 1820917523
const gamePackSHA = "7cc46b5ba7fecedbfd34ba4b9f0a4177e75a3af696f0f4cb36d74719de471113"
const gamePackShareURL = "https://disk.yandex.ru/d/fCwgj7L-153EYQ"
const gamePackDriveID = "1_VdvXu8AZ2Mm5U-_DTut5j0-5YncTU3r"

// Operation Firestorm Alpha 0.3.18 (ENG) from a public Yandex Disk share.
// Pinned by exact size + SHA-256 once published; override via IMPERIUM_OFS_SHARE_URL.
const ofsPackName = "OFS_Alpha_0_3_18_EN.zip"
const ofsPackSize int64 = 760381400
const ofsPackSHA = "5c443feb2cb540eaa3619b9accad17b0839619dbd2eec9acc872aa9bde46ed66"
const ofsPackShareURL = "https://disk.yandex.ru/d/-DKe-U7Enj9vUQ"
const ofsPackDriveID = "1CnOwn3gFhR9hgumsSvs0L3Yg8qFKRU21"

var ofsRequiredArchives = []string{
	"!OFS_ALPHA_ini.big",
	"!OFS_ALPHA_art.big",
	"!OFS_ALPHA_media.big",
	"!OFS_ALPHA_lang_EN.big",
	"!OFS_ALPHA_Maps.big",
	"!!OFS_ALPHA_Window_16_9.big",
	"ControlBarHDBaseZH.big",
	"ControlBarHDEnglishZH.big",
}

var errRangeReset = errors.New("stale partial download")
var errArchiveChecksum = errors.New("downloaded file checksum mismatch")
var errArchiveSource = errors.New("archive source unavailable")
var errUntrustedDownloadRedirect = errors.New("unexpected download redirect")

type archiveHTTPError struct {
	code       int
	retryAfter time.Duration
}

func (e archiveHTTPError) Error() string { return fmt.Sprintf("HTTP %d", e.code) }

func archiveResponseError(resp *http.Response) error {
	var delay time.Duration
	if value := strings.TrimSpace(resp.Header.Get("Retry-After")); value != "" {
		if seconds, err := strconv.ParseUint(value, 10, 32); err == nil {
			delay = time.Duration(seconds) * time.Second
		} else if until, err := http.ParseTime(value); err == nil {
			delay = time.Until(until)
		}
	}
	return archiveHTTPError{code: resp.StatusCode, retryAfter: delay}
}

// Resume transient failures, but do not hammer a throttled server or retry an
// invalid certificate. Auto mode may try a different verified HTTPS provider.
func archiveRetryDelay(err error, attempt int) (time.Duration, bool) {
	var file *os.PathError
	var certificate *tls.CertificateVerificationError
	var unknownCA x509.UnknownAuthorityError
	var dns *net.DNSError
	switch {
	case errors.Is(err, errArchiveSource), errors.Is(err, errUntrustedDownloadRedirect),
		errors.As(err, &file), errors.As(err, &certificate), errors.As(err, &unknownCA):
		return 0, false
	case errors.Is(err, errRangeReset):
		return 0, true
	case errors.As(err, &dns) && dns.IsNotFound:
		return 0, false
	}
	delay := 250 * time.Millisecond << attempt
	var response archiveHTTPError
	if errors.As(err, &response) {
		code := response.code
		if code != http.StatusRequestTimeout && code != http.StatusTooManyRequests && (code < 500 || code > 599) {
			return 0, false
		}
		if response.retryAfter > 5*time.Second {
			return 0, false // honor a longer cooldown by switching sources instead
		}
		if response.retryAfter > delay {
			delay = response.retryAfter
		}
	}
	return delay, true
}

func waitArchiveRetry(err error, attempt, maxAttempts int, st *statusWriter) bool {
	delay, retry := archiveRetryDelay(err, attempt)
	if !retry || attempt+1 >= maxAttempts {
		return false
	}
	if delay > 0 {
		st.emit(downloadStatus{Type: "stage", Stage: "retry"})
		time.Sleep(delay)
	}
	return true
}

func yandexAPIHost(u *url.URL) bool {
	return u.Scheme == "https" && u.User == nil && strings.EqualFold(u.Hostname(), "cloud-api.yandex.net")
}

func yandexCDNHost(u *url.URL) bool {
	h := strings.ToLower(u.Hostname())
	return u.Scheme == "https" && u.User == nil &&
		(h == "mds.storage.yandex.net" || h == "yandex.ru" || strings.HasSuffix(h, ".yandex.ru") ||
			h == "yadi.sk" || strings.HasSuffix(h, ".yadi.sk"))
}

func googleDriveHost(u *url.URL) bool {
	h := strings.ToLower(u.Hostname())
	return u.Scheme == "https" && u.User == nil && (u.Port() == "" || u.Port() == "443") &&
		(h == "drive.google.com" || h == "drive.usercontent.google.com")
}

func googleDriveDownloadURL(id string) string {
	q := url.Values{"id": {id}, "export": {"download"}, "confirm": {"t"}}
	return "https://drive.usercontent.google.com/download?" + q.Encode()
}

func yandexClient() *http.Client {
	return archiveClient(func(u *url.URL) bool { return yandexCDNHost(u) || yandexAPIHost(u) })
}

func archiveClient(trusted func(*url.URL) bool) *http.Client {
	return &http.Client{
		Transport: &http.Transport{
			Proxy:                 http.ProxyFromEnvironment,
			DialContext:           (&net.Dialer{Timeout: 15 * time.Second}).DialContext,
			TLSHandshakeTimeout:   15 * time.Second,
			ResponseHeaderTimeout: 30 * time.Second,
			IdleConnTimeout:       90 * time.Second,
		},
		CheckRedirect: func(r *http.Request, via []*http.Request) error {
			if len(via) > 5 || !trusted(r.URL) {
				return errUntrustedDownloadRedirect
			}
			return nil
		},
	}
}

type downloadStatus struct {
	Version    string `json:"version,omitempty"`
	UpdateFile string `json:"updateFile,omitempty"`
	Type       string `json:"type"` // stage | progress | done | error
	Stage      string `json:"stage,omitempty"`
	Done       int64  `json:"done,omitempty"`
	Total      int64  `json:"total,omitempty"`
	Bps        int64  `json:"bps,omitempty"`
	Generals   string `json:"generals,omitempty"`
	ZeroHour   string `json:"zeroHour,omitempty"`
	Pack       string `json:"pack,omitempty"`
	Mod        string `json:"mod,omitempty"`
	Message    string `json:"message,omitempty"`
}

type statusWriter struct {
	path         string
	terminalPath string
	last         time.Time
}

func (s *statusWriter) emit(st downloadStatus) {
	if s == nil || s.path == "" {
		return
	}
	if st.Type != "done" && st.Type != "error" && st.Stage != "mirror" && time.Since(s.last) < 150*time.Millisecond {
		return
	}
	s.last = time.Now()
	data, e := json.Marshal(st)
	if e != nil {
		return
	}
	target := s.path
	// A separate terminal file need not replace a frequently opened progress
	// file on Windows. The UI reads it only once it has been published.
	if s.terminalPath != "" && (st.Type == "done" || st.Type == "error") {
		target = s.terminalPath
	}
	if e := os.MkdirAll(filepath.Dir(target), 0700); e != nil {
		return
	}
	tmp, e := os.CreateTemp(filepath.Dir(target), "imperium-status-*.json")
	if e != nil {
		return
	}
	name := tmp.Name()
	_, e = tmp.Write(data)
	if closeErr := tmp.Close(); e == nil {
		e = closeErr
	}
	if e != nil || os.Rename(name, target) != nil {
		os.Remove(name)
	}
}

func downloadStatusPath() string {
	if p := os.Getenv("IMPERIUM_STATUS_FILE"); p != "" {
		return p
	}
	if configDir, e := os.UserConfigDir(); e == nil {
		return filepath.Join(configDir, "Imperium Zero Hour", "download-status.json")
	}
	return filepath.Join(os.TempDir(), "imperium-download-status.json")
}

func gameShareURL() string {
	if v := strings.TrimSpace(os.Getenv("IMPERIUM_GAME_SHARE_URL")); v != "" {
		return v
	}
	return gamePackShareURL
}

func ofsShareURL() string {
	if v := strings.TrimSpace(os.Getenv("IMPERIUM_OFS_SHARE_URL")); v != "" {
		return v
	}
	return ofsPackShareURL
}

func yandexGet(cl *http.Client, apiURL string, limit int64, out any) error {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	req, e := http.NewRequestWithContext(ctx, "GET", apiURL, nil)
	if e != nil {
		return e
	}
	resp, e := cl.Do(req)
	if e != nil {
		return e
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return archiveResponseError(resp)
	}
	data, e := io.ReadAll(io.LimitReader(resp.Body, limit))
	if e != nil {
		return e
	}
	return json.Unmarshal(data, out)
}

func resolveGamePack(cl *http.Client, share string) (int64, string, error) {
	var meta struct {
		Name   string `json:"name"`
		Type   string `json:"type"`
		Size   int64  `json:"size"`
		SHA256 string `json:"sha256"`
	}
	u := "https://cloud-api.yandex.net/v1/disk/public/resources?public_key=" + url.QueryEscape(share)
	if e := yandexGet(cl, u, 1<<20, &meta); e != nil {
		return 0, "", e
	}
	if meta.Type != "file" || !strings.EqualFold(meta.Name, gamePackName) {
		return 0, "", fmt.Errorf("%w: expected cnc.zip", errArchiveSource)
	}
	if share == gamePackShareURL {
		if meta.Size != gamePackSize || !strings.EqualFold(meta.SHA256, gamePackSHA) {
			return 0, "", errors.New("game pack pin mismatch (size/sha256)")
		}
		return gamePackSize, gamePackSHA, nil
	}
	if meta.Size <= 0 || len(meta.SHA256) != 64 {
		return 0, "", errors.New("share metadata has no size/sha256")
	}
	return meta.Size, strings.ToLower(meta.SHA256), nil
}

func resolveOFSPack(cl *http.Client, share string) (int64, string, error) {
	if share == "" {
		return 0, "", errors.New("Operation Firestorm download URL is not configured")
	}
	var meta struct {
		Name   string `json:"name"`
		Type   string `json:"type"`
		Size   int64  `json:"size"`
		SHA256 string `json:"sha256"`
	}
	u := "https://cloud-api.yandex.net/v1/disk/public/resources?public_key=" + url.QueryEscape(share)
	if e := yandexGet(cl, u, 1<<20, &meta); e != nil {
		return 0, "", e
	}
	if meta.Type != "file" || !strings.HasSuffix(strings.ToLower(meta.Name), ".zip") {
		return 0, "", fmt.Errorf("%w: expected an Operation Firestorm ZIP", errArchiveSource)
	}
	if ofsPackShareURL != "" && share == ofsPackShareURL && ofsPackSize > 0 && ofsPackSHA != "" {
		if meta.Size != ofsPackSize || !strings.EqualFold(meta.SHA256, ofsPackSHA) {
			return 0, "", errors.New("Operation Firestorm pack pin mismatch (size/sha256)")
		}
		return ofsPackSize, ofsPackSHA, nil
	}
	if meta.Size <= 0 || len(meta.SHA256) != 64 {
		return 0, "", errors.New("Operation Firestorm share metadata has no size/sha256")
	}
	return meta.Size, strings.ToLower(meta.SHA256), nil
}

func yandexDirectLink(cl *http.Client, share string) (string, error) {
	var out struct {
		Href string `json:"href"`
	}
	u := "https://cloud-api.yandex.net/v1/disk/public/resources/download?public_key=" + url.QueryEscape(share)
	if e := yandexGet(cl, u, 1<<16, &out); e != nil {
		return "", e
	}
	link, e := url.Parse(out.Href)
	if e != nil || !yandexCDNHost(link) {
		return "", errors.New("invalid Yandex download URL")
	}
	return link.String(), nil
}

func fetchGameRange(cl *http.Client, link func() (string, error), part string, off, size int64, st *statusWriter) error {
	st.emit(downloadStatus{Type: "stage", Stage: "resolve"})
	href, e := link()
	if e != nil {
		return e
	}
	req, e := http.NewRequest("GET", href, nil)
	if e != nil {
		return e
	}
	if off > 0 {
		req.Header.Set("Range", fmt.Sprintf("bytes=%d-", off))
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	resp, e := cl.Do(req.WithContext(ctx))
	if e != nil {
		return e
	}
	defer resp.Body.Close()
	resume := off > 0 && resp.StatusCode == http.StatusPartialContent
	switch {
	case resp.StatusCode == http.StatusRequestedRangeNotSatisfiable:
		return errRangeReset
	case resp.StatusCode == http.StatusOK:
		off = 0 // server ignored Range: restart from the beginning
	case resume:
	default:
		return archiveResponseError(resp)
	}
	if strings.Contains(strings.ToLower(resp.Header.Get("Content-Type")), "text/html") {
		return fmt.Errorf("%w: provider returned a web page instead of the archive", errArchiveSource)
	}
	if resume && resp.Header.Get("Content-Range") != fmt.Sprintf("bytes %d-%d/%d", off, size-1, size) {
		return errRangeReset
	}
	if resp.ContentLength >= 0 && resp.ContentLength != size-off {
		return fmt.Errorf("%w: provider returned an unexpected archive size", errArchiveSource)
	}
	f, e := os.OpenFile(part, os.O_CREATE|os.O_WRONLY, 0644)
	if e != nil {
		return e
	}
	defer f.Close()
	if resume {
		if _, e = f.Seek(off, io.SeekStart); e != nil {
			return e
		}
	} else if e = f.Truncate(0); e != nil {
		return e
	}
	var mu sync.Mutex
	lastRx := time.Now()
	stop := make(chan struct{})
	defer close(stop)
	go func() { // stall watchdog: cancel a connection silent for 90s
		t := time.NewTicker(5 * time.Second)
		defer t.Stop()
		for {
			select {
			case <-stop:
				return
			case <-t.C:
				mu.Lock()
				idle := time.Since(lastRx)
				mu.Unlock()
				if idle > 90*time.Second {
					cancel()
				}
			}
		}
	}()
	st.emit(downloadStatus{Type: "stage", Stage: "download", Done: off, Total: size})
	buf := make([]byte, 256<<10)
	total, windowBytes := off, int64(0)
	windowStart := time.Now()
	var bps int64
	for {
		n, readErr := resp.Body.Read(buf)
		if n > 0 {
			if int64(n) > size-total {
				return errors.New("archive exceeds the expected size")
			}
			if _, e := f.Write(buf[:n]); e != nil {
				return e
			}
			mu.Lock()
			lastRx = time.Now()
			mu.Unlock()
			total += int64(n)
			windowBytes += int64(n)
			if el := time.Since(windowStart); el >= time.Second {
				bps = int64(float64(windowBytes) / el.Seconds())
				windowStart, windowBytes = time.Now(), 0
			}
			st.emit(downloadStatus{Type: "progress", Stage: "download", Done: total, Total: size, Bps: bps})
		}
		if readErr == io.EOF {
			break
		}
		if readErr != nil {
			return readErr
		}
	}
	if total != size {
		return io.ErrUnexpectedEOF
	}
	return f.Sync()
}

func verifyFileSHA(path string, size int64, sha string, st *statusWriter) error {
	f, e := os.Open(path)
	if e != nil {
		return e
	}
	defer f.Close()
	h := sha256.New()
	buf := make([]byte, 1<<20)
	var done int64
	for {
		n, readErr := f.Read(buf)
		if n > 0 {
			h.Write(buf[:n])
			done += int64(n)
			st.emit(downloadStatus{Type: "progress", Stage: "verify", Done: done, Total: size})
		}
		if readErr == io.EOF {
			break
		}
		if readErr != nil {
			return readErr
		}
	}
	if done != size {
		return fmt.Errorf("unexpected downloaded file size: got %d, want %d", done, size)
	}
	if got := fmt.Sprintf("%x", h.Sum(nil)); !strings.EqualFold(got, sha) {
		return errArchiveChecksum
	}
	return nil
}

func downloadGameArchiveWith(cl *http.Client, link func() (string, error), size int64, sha, dst string, st *statusWriter) error {
	if info, e := os.Lstat(dst); e == nil {
		if !info.Mode().IsRegular() {
			return errors.New("archive destination is not a regular file")
		}
		if info.Size() == size {
			st.emit(downloadStatus{Type: "stage", Stage: "verify", Total: size})
			if e := verifyFileSHA(dst, size, sha, st); e == nil {
				return nil
			}
		}
		if e := os.Remove(dst); e != nil {
			return e
		}
	}
	part := dst + ".part"
	if info, e := os.Stat(part); e == nil && info.Size() > size {
		_ = os.Remove(part)
	}
	var e error
	const maxAttempts = 4
	for attempt := 0; attempt < maxAttempts; attempt++ {
		var off int64
		if info, statErr := os.Stat(part); statErr == nil {
			off = info.Size()
		}
		if off == size {
			e = nil
			break
		}
		e = fetchGameRange(cl, link, part, off, size, st)
		if e == nil {
			break
		}
		if errors.Is(e, errRangeReset) {
			if err := os.Remove(part); err != nil && !os.IsNotExist(err) {
				return err
			}
		}
		if !waitArchiveRetry(e, attempt, maxAttempts, st) {
			return e
		}
	}
	if e != nil {
		return e
	}
	st.emit(downloadStatus{Type: "stage", Stage: "verify", Total: size})
	if e := verifyFileSHA(part, size, sha, st); e != nil {
		_ = os.Remove(part)
		return e
	}
	return os.Rename(part, dst)
}

func safeZipPath(name string) bool {
	if name == "" || strings.ContainsAny(name, "\\:") || strings.HasPrefix(name, "/") {
		return false
	}
	clean := path.Clean(name)
	if clean != name && clean+"/" != name {
		return false
	}
	for _, seg := range strings.Split(name, "/") {
		if seg == ".." {
			return false
		}
	}
	return true
}

func extractZipFile(f *zip.File, dst string) error {
	src, e := f.Open()
	if e != nil {
		return e
	}
	defer src.Close()
	tmp, e := os.CreateTemp(filepath.Dir(dst), ".imperium-extract-*")
	if e != nil {
		return e
	}
	name := tmp.Name()
	defer os.Remove(name)
	n, e := io.Copy(tmp, io.LimitReader(src, int64(f.UncompressedSize64)+1))
	closeErr := tmp.Close()
	if e != nil {
		return e
	}
	if closeErr != nil {
		return closeErr
	}
	if uint64(n) != f.UncompressedSize64 {
		return errors.New("archive entry length mismatch")
	}
	return os.Rename(name, dst)
}

func extractGameZip(zipPath, root string, st *statusWriter) error {
	r, e := zip.OpenReader(zipPath)
	if e != nil {
		return e
	}
	defer r.Close()
	if e := os.MkdirAll(root, 0755); e != nil {
		return e
	}
	total := int64(len(r.File))
	for i, f := range r.File {
		if !safeZipPath(f.Name) {
			return fmt.Errorf("unsafe archive entry %q", f.Name)
		}
		if f.Mode()&os.ModeSymlink != 0 {
			return fmt.Errorf("symlink archive entry %q", f.Name)
		}
		dst := filepath.Join(root, filepath.FromSlash(f.Name))
		if f.FileInfo().IsDir() {
			if e := os.MkdirAll(dst, 0755); e != nil {
				return e
			}
		} else {
			if !f.Mode().IsRegular() {
				return fmt.Errorf("irregular archive entry %q", f.Name)
			}
			if info, e := os.Stat(dst); e != nil || info.Size() != int64(f.UncompressedSize64) {
				if e := os.MkdirAll(filepath.Dir(dst), 0755); e != nil {
					return e
				}
				if e := extractZipFile(f, dst); e != nil {
					return e
				}
			}
		}
		st.emit(downloadStatus{Type: "progress", Stage: "extract", Done: int64(i + 1), Total: total})
	}
	return nil
}

func detectGameDirs(root string) (generals, zeroHour string) {
	return scanGameDirs(root, func(dir string, zero bool) bool { return true })
}

// Recovery must not mistake a partly extracted folder containing only INI for
// a finished install. These are the same four markers used by the macOS picker.
func detectInstalledGameDirs(root string) (generals, zeroHour string) {
	return scanGameDirs(root, func(dir string, zero bool) bool {
		names := []string{"INI.big", "W3D.big", "Textures.big", "Maps.big"}
		if zero {
			names = []string{"INIZH.big", "W3DZH.big", "TexturesZH.big", "MapsZH.big"}
		}
		for _, name := range names {
			if info, err := os.Stat(filepath.Join(dir, name)); err != nil || !info.Mode().IsRegular() || info.Size() == 0 {
				return false
			}
		}
		return true
	})
}

func scanGameDirs(root string, valid func(string, bool) bool) (generals, zeroHour string) {
	type cand struct {
		path  string
		depth int
	}
	var gen, zh []cand
	_ = filepath.WalkDir(root, func(p string, d fs.DirEntry, err error) error {
		if err != nil || !d.IsDir() {
			return nil
		}
		depth := strings.Count(strings.TrimPrefix(p, root), string(filepath.Separator))
		if depth > 4 {
			return filepath.SkipDir
		}
		entries, e := os.ReadDir(p)
		if e != nil {
			return nil
		}
		hasINI, hasINIZH := false, false
		for _, en := range entries {
			if en.IsDir() {
				continue
			}
			switch strings.ToLower(en.Name()) {
			case "ini.big":
				hasINI = true
			case "inizh.big":
				hasINIZH = true
			}
		}
		if hasINI && valid(p, false) {
			gen = append(gen, cand{p, depth})
		}
		if hasINIZH && valid(p, true) {
			zh = append(zh, cand{p, depth})
		}
		return nil
	})
	pick := func(c []cand) string {
		if len(c) == 0 {
			return ""
		}
		sort.Slice(c, func(i, j int) bool {
			if c[i].depth != c[j].depth {
				return c[i].depth < c[j].depth
			}
			return c[i].path < c[j].path
		})
		return c[0].path
	}
	return pick(gen), pick(zh)
}

const managedGameReceiptName = ".imperium-managed-game.json"

type managedGameFile struct {
	Size     int64
	Modified int64
	CRC32    uint32
}
type managedGameReceipt struct {
	Generals    string
	ZeroHour    string
	Files       map[string]managedGameFile
	Directories map[string]bool
}

func gameDownloadRoot() (string, error) {
	if root := os.Getenv("IMPERIUM_GAME_DATA_DIR"); root != "" {
		return filepath.Abs(root)
	}
	cache, err := os.UserCacheDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(cache, "Imperium Zero Hour", "Game"), nil
}

func ofsDownloadRoot() (string, error) {
	if root := os.Getenv("IMPERIUM_OFS_DATA_DIR"); root != "" {
		return filepath.Abs(root)
	}
	cache, err := os.UserCacheDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(cache, "Imperium Zero Hour", "Mods", "OperationFirestorm"), nil
}

func isValidOFSDir(dir string) bool {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return false
	}
	present := make(map[string]string, len(entries))
	for _, en := range entries {
		if en.IsDir() {
			continue
		}
		present[strings.ToLower(en.Name())] = filepath.Join(dir, en.Name())
	}
	for _, req := range ofsRequiredArchives {
		p, ok := present[strings.ToLower(req)]
		if !ok || !languagePackValid(p) {
			return false
		}
	}
	return true
}

func detectOFSDir(root string) string {
	type cand struct {
		path  string
		depth int
	}
	var found []cand
	_ = filepath.WalkDir(root, func(p string, d fs.DirEntry, err error) error {
		if err != nil || !d.IsDir() {
			return nil
		}
		depth := strings.Count(strings.TrimPrefix(p, root), string(filepath.Separator))
		if depth > 4 {
			return filepath.SkipDir
		}
		if isValidOFSDir(p) {
			found = append(found, cand{p, depth})
		}
		return nil
	})
	if len(found) == 0 {
		return ""
	}
	sort.Slice(found, func(i, j int) bool {
		if found[i].depth != found[j].depth {
			return found[i].depth < found[j].depth
		}
		return found[i].path < found[j].path
	})
	return found[0].path
}

func sameGamePath(a, b string) bool {
	if runtime.GOOS == "windows" {
		return strings.EqualFold(a, b)
	}
	return a == b
}

func managedRelative(root, entry string) (string, bool) {
	if !filepath.IsAbs(entry) {
		return "", false
	}
	rel, err := filepath.Rel(root, entry)
	if err != nil || rel == ".." || strings.HasPrefix(rel, ".."+string(filepath.Separator)) {
		return "", false
	}
	return filepath.ToSlash(rel), true
}

func writeManagedGameReceipt(root, archive, generals, zeroHour string) error {
	z, err := zip.OpenReader(archive)
	if err != nil {
		return err
	}
	defer z.Close()
	receipt := managedGameReceipt{Files: make(map[string]managedGameFile), Directories: map[string]bool{".": true}}
	var ok bool
	if receipt.Generals, ok = managedRelative(root, generals); !ok {
		return errors.New("Generals location is not managed")
	}
	if receipt.ZeroHour, ok = managedRelative(root, zeroHour); !ok {
		return errors.New("Zero Hour location is not managed")
	}
	for _, entry := range z.File {
		if !safeZipPath(entry.Name) || entry.Name == managedGameReceiptName {
			return errors.New("invalid managed file")
		}
		clean := strings.TrimSuffix(entry.Name, "/")
		if entry.FileInfo().IsDir() {
			receipt.Directories[clean] = true
		}
		for dir := path.Dir(clean); dir != "."; dir = path.Dir(dir) {
			receipt.Directories[dir] = true
		}
		if entry.FileInfo().IsDir() {
			continue
		}
		info, err := os.Lstat(filepath.Join(root, filepath.FromSlash(entry.Name)))
		if err != nil || !info.Mode().IsRegular() || uint64(info.Size()) != entry.UncompressedSize64 {
			return errors.New("managed file does not match installation")
		}
		// The extractor can retain an existing same-size file. Verify that
		// it actually came from this archive before claiming ownership.
		if !managedChecksumMatches(filepath.Join(root, filepath.FromSlash(entry.Name)), entry.CRC32) {
			return errors.New("managed file differs from the archive")
		}
		receipt.Files[entry.Name] = managedGameFile{Size: info.Size(), Modified: info.ModTime().UnixNano(), CRC32: entry.CRC32}
	}
	data, err := json.Marshal(receipt)
	if err != nil || len(data) > 4<<20 {
		return errors.New("could not write ownership receipt")
	}
	tmp, err := os.CreateTemp(root, ".imperium-ownership-")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	_, writeErr := tmp.Write(data)
	closeErr := tmp.Close()
	if writeErr != nil {
		return writeErr
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(tmp.Name(), filepath.Join(root, managedGameReceiptName))
}

func managedChecksumMatches(p string, expected uint32) bool {
	f, err := os.Open(p)
	if err != nil {
		return false
	}
	defer f.Close()
	crc := crc32.NewIEEE()
	_, err = io.Copy(crc, f)
	return err == nil && crc.Sum32() == expected
}

func validateManagedGame(root, generals, zeroHour string, verifyContents bool) error {
	// Reject links/junctions anywhere in the cache root's pathname, and never
	// follow links within it. Refuse mixed or modified content rather than
	// guessing that unidentified files are expendable.
	real, err := filepath.EvalSymlinks(root)
	if err != nil || !sameGamePath(real, root) {
		return errors.New("game directory is redirected")
	}
	receiptPath := filepath.Join(root, managedGameReceiptName)
	info, err := os.Lstat(receiptPath)
	if err != nil || !info.Mode().IsRegular() || info.Size() > 4<<20 {
		return errors.New("ownership of the downloaded game files is unverified")
	}
	data, err := os.ReadFile(receiptPath)
	if err != nil {
		return err
	}
	var receipt managedGameReceipt
	if json.Unmarshal(data, &receipt) != nil || len(receipt.Files) < 2 {
		return errors.New("invalid game ownership receipt")
	}
	g, gok := managedRelative(root, generals)
	z, zok := managedRelative(root, zeroHour)
	if !gok || !zok || !sameGamePath(g, receipt.Generals) || !sameGamePath(z, receipt.ZeroHour) {
		return errors.New("selected game was not installed by this launcher")
	}
	if !exists(generals, "INI.big") || !exists(zeroHour, "INIZH.big") {
		return errors.New("selected game files are no longer available")
	}
	files := 0
	err = filepath.WalkDir(root, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() {
			rel, ok := managedRelative(root, p)
			resolved, err := filepath.EvalSymlinks(p)
			if !ok || !receipt.Directories[rel] || err != nil || !sameGamePath(resolved, p) {
				return errors.New("unexpected redirection in game directory")
			}
			return nil
		}
		if p == receiptPath {
			return nil
		}
		name, _ := managedRelative(root, p)
		want, known := receipt.Files[name]
		info, err := d.Info()
		if err != nil || !known || !info.Mode().IsRegular() ||
			want.Size != info.Size() || want.Modified != info.ModTime().UnixNano() ||
			(verifyContents && !managedChecksumMatches(p, want.CRC32)) {
			return errors.New("game directory contains unknown or modified files")
		}
		files++
		return nil
	})
	if err != nil {
		return err
	}
	if files != len(receipt.Files) {
		return errors.New("the game directory has changed since installation")
	}
	return nil
}

func manageDownloadedGame(mode, generals, zeroHour string) error {
	if runtime.GOOS != "windows" || os.Getenv("IMPERIUM_GAME_DATA_DIR") != "" {
		return errors.New("game removal is supported only in the standard Windows launcher cache")
	}
	root, err := gameDownloadRoot()
	if err != nil {
		return err
	}
	if err = validateManagedGame(root, generals, zeroHour, mode == "--trash-game-files"); err != nil || mode == "--managed-game-files" {
		return err
	}
	const script = `$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName Microsoft.VisualBasic
[Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($env:IMPERIUM_TRASH_PATH,
  [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
  [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin,
  [Microsoft.VisualBasic.FileIO.UICancelOption]::ThrowException)`
	cmd := exec.Command("powershell.exe", "-NoProfile", "-STA", "-EncodedCommand", encodedPowerShell(script))
	cmd.Env = append(os.Environ(), "IMPERIUM_TRASH_PATH="+root)
	if err := cmd.Run(); err != nil {
		return err
	}
	if _, err := os.Lstat(root); !os.IsNotExist(err) {
		return errors.New("launcher game directory remains in place")
	}
	return nil
}

// Only the built-in shares have known byte-identical mirrors. Developer
// overrides keep their existing metadata verification and never switch packs.
func downloadWithMirror(primary, mirror func() error, st *statusWriter) error {
	err := primary()
	if err == nil || mirror == nil {
		return err
	}
	var fsErr *os.PathError
	if errors.As(err, &fsErr) {
		return err // A different provider can't fix a local filesystem error.
	}
	st.emit(downloadStatus{Type: "stage", Stage: "mirror"})
	if mirrorErr := mirror(); mirrorErr != nil {
		return fmt.Errorf("Yandex Disk: %v; Google Drive: %v", archiveErrorDetail(err), archiveErrorDetail(mirrorErr))
	}
	return nil
}

func downloadUsingSource(source string, primary, mirror func() error, st *statusWriter) error {
	switch source {
	case "google":
		st.emit(downloadStatus{Type: "stage", Stage: "mirror"})
		return mirror()
	case "yandex":
		return primary()
	default:
		return downloadWithMirror(primary, mirror, st)
	}
}

func downloadSharedArchive(share, defaultShare, driveID, dst string, pinnedSize int64, pinnedSHA string,
	resolve func(*http.Client, string) (int64, string, error), st *statusWriter) error {
	primary := func() error {
		cl := yandexClient()
		var size int64
		var sha string
		const attempts = 3
		for i := 0; i < attempts; i++ {
			var err error
			size, sha, err = resolve(cl, share)
			if err == nil {
				break
			}
			if !waitArchiveRetry(err, i, attempts, st) {
				return err
			}
		}
		return downloadGameArchiveWith(cl, func() (string, error) { return yandexDirectLink(cl, share) }, size, sha, dst, st)
	}
	mirror := func() error {
		cl := archiveClient(googleDriveHost)
		link := func() (string, error) { return googleDriveDownloadURL(driveID), nil }
		err := downloadGameArchiveWith(cl, link, pinnedSize, pinnedSHA, dst, st)
		if errors.Is(err, errArchiveChecksum) {
			// A partial from the primary may contain invalid bytes. The
			// verifier removed it; retry from zero once with the pinned mirror.
			err = downloadGameArchiveWith(cl, link, pinnedSize, pinnedSHA, dst, st)
		}
		return err
	}
	st.emit(downloadStatus{Type: "stage", Stage: "resolve"})
	source := os.Getenv("IMPERIUM_DOWNLOAD_SOURCE")
	if share != defaultShare && source != "google" {
		return primary() // No automatic mirror for a developer-supplied share.
	}
	return downloadUsingSource(source, primary, mirror, st)
}

func runGameDownload(st *statusWriter) error {
	root, err := gameDownloadRoot()
	if err != nil {
		return err
	}
	if e := os.MkdirAll(root, 0755); e != nil {
		return e
	}
	archive := filepath.Join(root, gamePackName)
	if e := downloadSharedArchive(gameShareURL(), gamePackShareURL, gamePackDriveID, archive,
		gamePackSize, gamePackSHA, resolveGamePack, st); e != nil {
		return e
	}
	st.emit(downloadStatus{Type: "stage", Stage: "extract"})
	if e := extractGameZip(archive, root, st); e != nil {
		return e
	}
	gen, zh := detectGameDirs(root)
	if runtime.GOOS == "windows" {
		gen, zh = detectInstalledGameDirs(root)
	}
	if gen == "" || zh == "" {
		return errors.New("complete Generals or Zero Hour files were not found in the downloaded archive")
	}
	// If we cannot record ownership, the installation is still usable but
	// the launcher must not offer to remove it automatically.
	_ = writeManagedGameReceipt(root, archive, gen, zh)
	_ = os.Remove(archive) // reclaim ~1.7 GB after a successful install
	st.emit(downloadStatus{Type: "done", Generals: gen, ZeroHour: zh})
	return nil
}

func runOFSDownload(st *statusWriter) error {
	root, err := ofsDownloadRoot()
	if err != nil {
		return err
	}
	if e := os.MkdirAll(root, 0755); e != nil {
		return e
	}
	archive := filepath.Join(root, ofsPackName)
	if e := downloadSharedArchive(ofsShareURL(), ofsPackShareURL, ofsPackDriveID, archive,
		ofsPackSize, ofsPackSHA, resolveOFSPack, st); e != nil {
		return e
	}
	st.emit(downloadStatus{Type: "stage", Stage: "extract"})
	if e := extractGameZip(archive, root, st); e != nil {
		return e
	}
	modDir := detectOFSDir(root)
	if modDir == "" {
		return errors.New("complete Operation Firestorm archives were not found in the downloaded archive")
	}
	_ = os.Remove(archive) // reclaim archive space after a successful install
	st.emit(downloadStatus{Type: "done", Mod: modDir})
	return nil
}

func ensureRussianPackProgress(configDir string, st *statusWriter) (string, error) {
	if configDir == "" {
		return "", errors.New("configuration folder unavailable")
	}
	destination := filepath.Join(configDir, russianPackName)
	if languagePackValid(destination) {
		return destination, nil
	}
	if stale, _ := filepath.Glob(filepath.Join(configDir, "imperium-pack-*.big")); len(stale) > 0 {
		for _, p := range stale {
			_ = os.Remove(p)
		}
	}
	st.emit(downloadStatus{Type: "stage", Stage: "download", Total: russianPackSize})
	cl := archiveClient(githubAssetHost)
	if err := downloadRussianPackFrom(cl, russianPackURL, russianPackSize, russianPackSHA, destination, st); err != nil {
		return "", err
	}
	return destination, nil
}

func archiveErrorDetail(err error) string {
	var request *url.Error
	if errors.As(err, &request) {
		if u, e := url.Parse(request.URL); e == nil && u.Hostname() != "" {
			return u.Hostname() + ": " + request.Err.Error()
		}
		return request.Err.Error()
	}
	return err.Error()
}

func runDownloadMode(mode string) error {
	st := &statusWriter{path: downloadStatusPath(), terminalPath: os.Getenv("IMPERIUM_STATUS_TERMINAL_FILE")}
	var e error
	switch mode {
	case "--download-game":
		e = runGameDownload(st)
	case "--download-ofs":
		e = runOFSDownload(st)
	case "--download-russian":
		configDir, _ := os.UserConfigDir()
		if configDir != "" {
			configDir = filepath.Join(configDir, "Imperium Zero Hour")
		}
		var pack string
		pack, e = ensureRussianPackProgress(configDir, st)
		if e == nil {
			st.emit(downloadStatus{Type: "done", Pack: pack})
		}
	default:
		e = fmt.Errorf("unknown download mode %q", mode)
	}
	if e != nil {
		st.emit(downloadStatus{Type: "error", Message: archiveErrorDetail(e)})
	}
	return e
}

// Keep the Windows command line constant and short. Send the trusted embedded
// script as one Base64 line ahead of the independent JSON settings payload.
func packedLauncherCommand(script string, input []byte) (string, io.Reader, error) {
	var buf bytes.Buffer
	zw, e := gzip.NewWriterLevel(&buf, gzip.BestCompression)
	if e != nil {
		return "", nil, e
	}
	if _, e := zw.Write([]byte(script)); e != nil {
		return "", nil, e
	}
	if e := zw.Close(); e != nil {
		return "", nil, e
	}
	const stub = "[Console]::InputEncoding=New-Object Text.UTF8Encoding($false);" +
		"$b=[Convert]::FromBase64String([Console]::In.ReadLine());" +
		"$m=New-Object IO.MemoryStream(,$b);" +
		"$g=New-Object IO.Compression.GZipStream($m,[IO.Compression.CompressionMode]::Decompress);" +
		"$r=New-Object IO.StreamReader($g,[Text.Encoding]::UTF8);" +
		"Invoke-Expression $r.ReadToEnd()"
	stdin := io.MultiReader(strings.NewReader(base64.StdEncoding.EncodeToString(buf.Bytes())+"\n"), bytes.NewReader(input))
	return encodedPowerShell(stub), stdin, nil
}

// Imperium release downloads are staged, never executed or extracted here.
// GitHub HTTPS authenticates the publisher endpoint; its asset digest verifies
// the bytes in transit, but is not an Authenticode signature.
const winUpdateRepo = "dantemorrigan/the_dante-s_imperium"
const winUpdateAsset = "Imperium-Zero-Hour-Windows-x64.zip"
const winUpdateMarker = "IMPERIUM-RELEASE.txt"
const winUpdateAPI = "https://api.github.com/repos/" + winUpdateRepo + "/releases?per_page=100"

type updateVersion struct {
	core [3]uint64
	pre  []string
}

func parseUpdateVersion(s string) (updateVersion, bool) {
	var v updateVersion
	if len(s) < 6 || len(s) > 85 || s[0] != 'v' {
		return v, false
	}
	main, pre, hasPre := strings.Cut(s[1:], "-")
	p := strings.Split(main, ".")
	if len(p) != len(v.core) {
		return v, false
	}
	numeric := func(s string) bool {
		if s == "" {
			return false
		}
		for _, b := range s {
			if b < '0' || b > '9' {
				return false
			}
		}
		return true
	}
	for i, n := range p {
		if !numeric(n) || (len(n) > 1 && n[0] == '0') {
			return v, false
		}
		var e error
		if v.core[i], e = strconv.ParseUint(n, 10, 64); e != nil {
			return v, false
		}
	}
	if hasPre {
		v.pre = strings.Split(pre, ".")
		for _, part := range v.pre {
			if part == "" || (len(part) > 1 && part[0] == '0' && numeric(part)) {
				return v, false
			}
			for _, b := range part {
				if !(b >= 'a' && b <= 'z' || b >= 'A' && b <= 'Z' || b >= '0' && b <= '9' || b == '-') {
					return v, false
				}
			}
		}
	}
	return v, true
}

func compareUpdateVersion(a, b updateVersion) int {
	for i := range a.core {
		if a.core[i] < b.core[i] {
			return -1
		}
		if a.core[i] > b.core[i] {
			return 1
		}
	}
	if len(a.pre) == 0 && len(b.pre) != 0 {
		return 1
	}
	if len(b.pre) == 0 && len(a.pre) != 0 {
		return -1
	}
	firstDigit := func(s string) bool {
		return strings.Trim(s, "0123456789") == ""
	}
	for i, p := range a.pre {
		if i >= len(b.pre) {
			return 1
		}
		q := b.pre[i]
		n, m := firstDigit(p), firstDigit(q)
		if n && m && len(p) != len(q) {
			if len(p) < len(q) {
				return -1
			}
			return 1
		}
		if n != m {
			if n {
				return -1
			}
			return 1
		}
		if c := strings.Compare(p, q); c != 0 {
			return c
		}
	}
	if len(a.pre) < len(b.pre) {
		return -1
	}
	return 0
}

type windowsReleaseAsset struct {
	Name   string `json:"name"`
	State  string `json:"state"`
	Size   int64  `json:"size"`
	Digest string `json:"digest"`
	URL    string `json:"browser_download_url"`
}

type windowsRelease struct {
	Tag        string                `json:"tag_name"`
	Draft      bool                  `json:"draft"`
	Prerelease bool                  `json:"prerelease"`
	Assets     []windowsReleaseAsset `json:"assets"`
}

func chooseWindowsUpdate(current string, preview bool, releases []windowsRelease) (string, windowsReleaseAsset, error) {
	floor, ok := parseUpdateVersion(current)
	if !ok {
		return "", windowsReleaseAsset{}, errors.New("unknown installed version")
	}
	var tag string
	var a windowsReleaseAsset
	for _, r := range releases {
		v, ok := parseUpdateVersion(r.Tag)
		if !ok || r.Draft || r.Prerelease != (len(v.pre) > 0) || (r.Prerelease && !preview) || compareUpdateVersion(v, floor) <= 0 {
			continue
		}
		var chosen windowsReleaseAsset
		count := 0
		for _, asset := range r.Assets {
			if asset.Name == winUpdateAsset {
				count++
				chosen = asset
			}
		}
		if count == 0 {
			continue // unrelated project release
		}
		// Record the latest release even if it is uploading or has malformed
		// metadata. Never silently choose an older build in that situation.
		tag, floor = r.Tag, v
		a = chosen
		if count != 1 {
			a = windowsReleaseAsset{}
		}
	}
	return tag, a, nil
}

func validWindowsUpdateAsset(tag string, a windowsReleaseAsset) bool {
	if a.Name != winUpdateAsset || a.State != "uploaded" || a.Size <= 0 || a.Size > 1<<30 ||
		a.URL != "https://github.com/"+winUpdateRepo+"/releases/download/"+tag+"/"+winUpdateAsset ||
		!strings.HasPrefix(a.Digest, "sha256:") || len(a.Digest) != 71 {
		return false
	}
	_, e := hex.DecodeString(a.Digest[7:])
	return e == nil
}

func trustedWindowsUpdateCDN(u *url.URL) bool {
	return u.Scheme == "https" && u.User == nil && (u.Port() == "" || u.Port() == "443") &&
		(u.Hostname() == "release-assets.githubusercontent.com" || u.Hostname() == "objects.githubusercontent.com")
}

const winUpdatePublicKey = "9U/GB/wrznqKxJAgcyMb6U7hW+BneKYCcHDgUynctJY="
const winUpdateInventory = "IMPERIUM-INSTALL.json"
const winUpdateExe = "Play Imperium.exe"
const winUpdateTransaction = ".imperium-update-transaction"
const winUpdateSignatureAsset = winUpdateAsset + ".ed25519"

type winManagedFile struct {
	Name string `json:"name"`
	Size int64  `json:"size"`
	SHA  string `json:"sha256"`
}

type winInventory struct {
	Version int              `json:"version"`
	Files   []winManagedFile `json:"files"`
}

func winCanonicalSignature(tag string, asset windowsReleaseAsset) []byte {
	return []byte(fmt.Sprintf("Imperium Desktop Update v1\n%s\n%s\n%d\n%s\n",
		tag, asset.Name, asset.Size, strings.ToLower(strings.TrimPrefix(asset.Digest, "sha256:"))))
}

func winVerifySignature(key ed25519.PublicKey, tag string, asset windowsReleaseAsset, raw []byte) bool {
	sig, err := base64.StdEncoding.Strict().DecodeString(strings.TrimSpace(string(raw)))
	return len(key) == ed25519.PublicKeySize && err == nil && len(sig) == ed25519.SignatureSize &&
		validWindowsUpdateAsset(tag, asset) && ed25519.Verify(key, winCanonicalSignature(tag, asset), sig)
}

func winFetchSignature(tag string, releases []windowsRelease) ([]byte, error) {
	want := "https://github.com/" + winUpdateRepo + "/releases/download/" + tag + "/" + winUpdateSignatureAsset
	count := 0
	for _, r := range releases {
		if r.Tag != tag || r.Draft {
			continue
		}
		for _, a := range r.Assets {
			if a.Name == winUpdateSignatureAsset && a.URL == want && a.State == "uploaded" && a.Size > 0 && a.Size <= 256 {
				count++
			}
		}
	}
	if count != 1 {
		return nil, errors.New("release has no unique publisher signature")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, want, nil)
	if err != nil {
		return nil, err
	}
	return request(archiveClient(trustedWindowsUpdateCDN), req, 256)
}

func winManagedName(name string) bool {
	if len(name) == 0 || len(name) > 160 || !safeZipPath(name) || name == winUpdateInventory {
		return false
	}
	switch name {
	case winUpdateExe, winUpdateMarker, "GeneralsXZH.exe", "generalsx.big", "LICENSE.md",
		"README-PLAYTEST.txt", "SOURCE_SHA.txt", "SHA256SUMS.txt", "LICENSE-Go.txt", "START-HERE.txt":
		return true
	}
	part := strings.Split(name, "/")
	leaf := part[len(part)-1]
	if len(leaf) == 0 || strings.HasSuffix(leaf, ".") || strings.HasPrefix(leaf, ".") {
		return false
	}
	for _, c := range leaf {
		if !(c >= 'A' && c <= 'Z' || c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || strings.ContainsRune("_.+-", c)) {
			return false
		}
	}
	device := strings.ToUpper(strings.SplitN(leaf, ".", 2)[0])
	switch device {
	case "CON", "PRN", "AUX", "NUL", "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
		"LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9":
		return false
	}
	if len(part) == 1 {
		return strings.HasSuffix(strings.ToLower(leaf), ".dll")
	}
	return len(part) == 2 && part[0] == "fonts" &&
		(strings.HasSuffix(strings.ToLower(leaf), ".ttf") || strings.HasPrefix(leaf, "LICENSE."))
}

func winParseInventory(data []byte) (map[string]winManagedFile, error) {
	var v winInventory
	if len(data) > 256<<10 || json.Unmarshal(data, &v) != nil || v.Version != 1 || len(v.Files) > 256 {
		return nil, errors.New("invalid or missing managed Windows installation manifest")
	}
	files := make(map[string]winManagedFile, len(v.Files))
	caseSeen := make(map[string]bool)
	for _, f := range v.Files {
		k := strings.ToLower(f.Name)
		if !winManagedName(f.Name) || caseSeen[k] || f.Size < 0 || f.Size > 1<<30 || len(f.SHA) != 64 {
			return nil, errors.New("invalid managed file record")
		}
		if _, err := hex.DecodeString(f.SHA); err != nil {
			return nil, err
		}
		files[f.Name] = f
		caseSeen[k] = true
	}
	for _, required := range []string{winUpdateExe, winUpdateMarker, "GeneralsXZH.exe", "generalsx.big"} {
		if _, ok := files[required]; !ok {
			return nil, fmt.Errorf("installation manifest missing %s", required)
		}
	}
	return files, nil
}

func winRealDirectory(dir string) error {
	if !filepath.IsAbs(dir) {
		return errors.New("installation folder is not an absolute path")
	}
	real, err := filepath.EvalSymlinks(dir)
	if err != nil || !strings.EqualFold(filepath.Clean(real), filepath.Clean(dir)) {
		return errors.New("installation folder uses a link or cannot be read")
	}
	f, err := os.Lstat(dir)
	if err != nil || !f.IsDir() {
		return errors.New("installation folder is not accessible")
	}
	return nil
}

func winEnsureRealParent(root, name string) error {
	child := filepath.Dir(filepath.Join(root, filepath.FromSlash(name)))
	if strings.EqualFold(root, child) {
		return nil
	}
	if err := winRealDirectory(child); err != nil {
		if _, stat := os.Lstat(child); !os.IsNotExist(stat) {
			return err
		}
		if err := os.Mkdir(child, 0700); err != nil {
			return err
		}
		return winRealDirectory(child)
	}
	return nil
}

func winReadRegular(name string, limit int64) ([]byte, error) {
	f, err := os.Lstat(name)
	if err != nil {
		return nil, err
	}
	if !f.Mode().IsRegular() || f.Size() > limit {
		return nil, errors.New("expected a regular managed file")
	}
	return os.ReadFile(name)
}

func winInspectInstall(root string) (map[string]winManagedFile, error) {
	if err := winRealDirectory(root); err != nil {
		return nil, err
	}
	data, err := winReadRegular(filepath.Join(root, winUpdateInventory), 256<<10)
	if err != nil {
		return nil, errors.New("this installation needs the new versioned Windows ZIP once")
	}
	return winParseInventory(data)
}

func winExpandUpdate(archive io.ReaderAt, size int64, stage, tag string) (map[string]winManagedFile, error) {
	z, err := zip.NewReader(archive, size)
	if err != nil {
		return nil, err
	}
	if len(z.File) > 258 {
		return nil, errors.New("update archive contains too many entries")
	}
	entries := make(map[string]*zip.File)
	caseSeen := make(map[string]bool)
	var total uint64
	for _, f := range z.File {
		if f.Name == "fonts/" && f.Mode().IsDir() {
			continue
		}
		if (f.Name != winUpdateInventory && !winManagedName(f.Name)) || !f.Mode().IsRegular() ||
			f.UncompressedSize64 > 1<<30 || caseSeen[strings.ToLower(f.Name)] {
			return nil, errors.New("update archive contains an unmanaged, duplicate or unsafe entry")
		}
		total += f.UncompressedSize64
		if total > 1<<30 {
			return nil, errors.New("update archive expands beyond the limit")
		}
		caseSeen[strings.ToLower(f.Name)] = true
		entries[f.Name] = f
	}
	meta, ok := entries[winUpdateInventory]
	if !ok || meta.UncompressedSize64 > 256<<10 {
		return nil, errors.New("update archive has no managed inventory")
	}
	r, err := meta.Open()
	if err != nil {
		return nil, err
	}
	data, err := io.ReadAll(io.LimitReader(r, (256<<10)+1))
	r.Close()
	if err != nil {
		return nil, err
	}
	files, err := winParseInventory(data)
	if err != nil || len(entries) != len(files)+1 {
		return nil, errors.New("archive does not match the managed inventory")
	}
	for name, info := range files {
		entry, ok := entries[name]
		if !ok || entry.UncompressedSize64 != uint64(info.Size) {
			return nil, errors.New("archive file does not match inventory")
		}
		dst := filepath.Join(stage, filepath.FromSlash(name))
		if err := os.MkdirAll(filepath.Dir(dst), 0700); err != nil {
			return nil, err
		}
		if err := extractZipFile(entry, dst); err != nil {
			return nil, err
		}
		if err := verifyFileSHA(dst, info.Size, info.SHA, nil); err != nil {
			return nil, err
		}
	}
	v, err := winReadRegular(filepath.Join(stage, winUpdateMarker), 1024)
	if err != nil || strings.TrimSpace(string(v)) != tag {
		return nil, errors.New("archive contains the wrong launcher version")
	}
	if err := os.WriteFile(filepath.Join(stage, winUpdateInventory), data, 0600); err != nil {
		return nil, err
	}
	return files, nil
}

// Always originate installed executable code from the Internet zone. Do
// not strip existing Mark of the Web or invoke any trust bypass. If the
// destination filesystem cannot store this marker, do not install there.
func winMarkInternet(name string) error {
	return os.WriteFile(name+":Zone.Identifier", []byte("[ZoneTransfer]\r\nZoneId=3\r\n"), 0600)
}

func winCopyRegular(src, dst string) error {
	f, err := os.Open(src)
	if err != nil {
		return err
	}
	defer f.Close()
	out, err := os.OpenFile(dst, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if err != nil {
		return err
	}
	_, err = io.Copy(out, f)
	if err == nil {
		err = out.Sync()
	}
	closeErr := out.Close()
	if err != nil {
		return err
	}
	return closeErr
}

func winUpdateFiles(root, archive, tag string, internet bool) error {
	file, err := os.Open(archive)
	if err != nil {
		return err
	}
	defer file.Close()
	info, err := file.Stat()
	if err != nil {
		return err
	}
	return winUpdateFilesReader(root, file, info.Size(), tag, internet)
}

func winUpdateFilesReader(root string, archive io.ReaderAt, archiveSize int64, tag string, internet bool) (ret error) {
	old, err := winInspectInstall(root)
	if err != nil {
		return err
	}
	tx := filepath.Join(root, winUpdateTransaction)
	if err := os.Mkdir(tx, 0700); err != nil {
		return fmt.Errorf("cannot reserve update transaction folder: %w", err)
	}
	keep := false
	defer func() {
		if !keep {
			_ = os.RemoveAll(tx)
		}
	}()
	stage, backup := filepath.Join(tx, "new"), filepath.Join(tx, "backup")
	for _, d := range []string{stage, backup} {
		if err := os.Mkdir(d, 0700); err != nil {
			return err
		}
	}
	newFiles, err := winExpandUpdate(archive, archiveSize, stage, tag)
	if err != nil {
		return err
	}
	if internet {
		for name := range newFiles {
			leaf := strings.ToLower(name)
			if strings.HasSuffix(leaf, ".exe") || strings.HasSuffix(leaf, ".dll") {
				if err := winMarkInternet(filepath.Join(stage, filepath.FromSlash(name))); err != nil {
					return fmt.Errorf("cannot preserve the Windows Internet zone: %w", err)
				}
			}
		}
	}
	managed := make(map[string]bool)
	for name := range old {
		managed[name] = true
	}
	for name := range newFiles {
		managed[name] = true
	}
	managed[winUpdateInventory] = true
	names := make([]string, 0, len(managed))
	caseSeen := make(map[string]bool)
	for name := range managed {
		lower := strings.ToLower(name)
		if caseSeen[lower] {
			return errors.New("refusing a case-only managed filename change")
		}
		caseSeen[lower] = true
		names = append(names, name)
	}
	sort.Strings(names)
	// Publish executable and inventory last, after its dependent files.
	for _, priority := range []string{winUpdateMarker, winUpdateExe, winUpdateInventory} {
		for i, name := range names {
			if name == priority {
				names = append(append(names[:i], names[i+1:]...), name)
				break
			}
		}
	}
	had := make(map[string]bool)
	for _, name := range names {
		src := filepath.Join(root, filepath.FromSlash(name))
		parent := filepath.Dir(src)
		if parent != root {
			if _, err := os.Lstat(parent); err == nil {
				if err := winRealDirectory(parent); err != nil {
					return err
				}
			} else if !os.IsNotExist(err) {
				return err
			}
		}
		info, err := os.Lstat(src)
		if os.IsNotExist(err) {
			// A missing managed file is recoverable; no arbitrary content is overwritten.
			continue
		}
		if err != nil || !info.Mode().IsRegular() {
			return fmt.Errorf("refusing to overwrite an unmanaged or linked file: %s", name)
		}
		if name != winUpdateInventory {
			f, ok := old[name]
			if !ok || verifyFileSHA(src, f.Size, f.SHA, nil) != nil {
				return fmt.Errorf("refusing to overwrite a file not matching this installation: %s", name)
			}
		}
		had[name] = true
		dst := filepath.Join(backup, filepath.FromSlash(name))
		if err := os.MkdirAll(filepath.Dir(dst), 0700); err != nil {
			return err
		}
		if err := winCopyRegular(src, dst); err != nil {
			return err
		}
		if internet {
			if zone, err := os.ReadFile(src + ":Zone.Identifier"); err == nil {
				if len(zone) > 4096 {
					return errors.New("invalid Windows zone marker")
				}
				if err := os.WriteFile(dst+":Zone.Identifier", zone, 0600); err != nil {
					return err
				}
			} else if !os.IsNotExist(err) {
				return err
			}
		}
	}
	var applied []string
	var createdFonts bool
	defer func() {
		if ret == nil {
			return
		}
		var rollbackErr error
		for i := len(applied) - 1; i >= 0; i-- {
			name := applied[i]
			target := filepath.Join(root, filepath.FromSlash(name))
			var e error
			if had[name] {
				e = os.Rename(filepath.Join(backup, filepath.FromSlash(name)), target)
			} else {
				e = os.Remove(target)
			}
			if e != nil {
				rollbackErr = errors.Join(rollbackErr, e)
			}
		}
		if createdFonts {
			_ = os.Remove(filepath.Join(root, "fonts"))
		}
		if rollbackErr != nil {
			keep = true
			ret = fmt.Errorf("%w; rollback requires attention, backup preserved at %s: %v", ret, backup, rollbackErr)
		}
	}()
	for _, name := range names {
		target := filepath.Join(root, filepath.FromSlash(name))
		_, add := newFiles[name]
		if add || name == winUpdateInventory {
			if strings.HasPrefix(name, "fonts/") {
				if _, err := os.Lstat(filepath.Join(root, "fonts")); os.IsNotExist(err) {
					createdFonts = true
				}
			}
			if err := winEnsureRealParent(root, name); err != nil {
				return err
			}
			if !had[name] {
				if _, err := os.Lstat(target); !os.IsNotExist(err) {
					return fmt.Errorf("a new unmanaged file appeared during update: %s", name)
				}
			}
			err := os.Rename(filepath.Join(stage, filepath.FromSlash(name)), target)
			if err != nil {
				return fmt.Errorf("cannot replace %s: %w", name, err)
			}
		} else if had[name] {
			if err := os.Remove(target); err != nil {
				return fmt.Errorf("cannot remove managed file %s: %w", name, err)
			}
		} else {
			continue
		}
		applied = append(applied, name)
	}
	return nil
}

type winPreparedUpdate struct {
	Tag       string              `json:"tag"`
	Asset     windowsReleaseAsset `json:"asset"`
	Signature []byte              `json:"signature"`
}

func winTrustedReceipt(p winPreparedUpdate) bool {
	key, err := base64.StdEncoding.Strict().DecodeString(winUpdatePublicKey)
	return err == nil && winVerifySignature(ed25519.PublicKey(key), p.Tag, p.Asset, p.Signature)
}

func winCachedUpdate(tag string) (string, error) {
	if _, ok := parseUpdateVersion(tag); !ok {
		return "", errors.New("invalid update version")
	}
	cache, err := os.UserCacheDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(cache, "Imperium Zero Hour", "Updates", tag, winUpdateAsset), nil
}

func winWriteReceipt(path string, p winPreparedUpdate) error {
	b, err := json.Marshal(p)
	if err != nil {
		return err
	}
	f, err := os.CreateTemp(filepath.Dir(path), ".imperium-receipt-*")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	_, err = f.Write(b)
	closeErr := f.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(f.Name(), path)
}

func winApplyPrepared(root, tag string) error {
	marker, err := winReadRegular(filepath.Join(root, winUpdateMarker), 1024)
	installed, valid := parseUpdateVersion(strings.TrimSpace(string(marker)))
	next, nextValid := parseUpdateVersion(tag)
	if err != nil || !valid || !nextValid || compareUpdateVersion(next, installed) <= 0 {
		return errors.New("refusing to reinstall or downgrade this launcher")
	}
	archive, err := winCachedUpdate(tag)
	if err != nil {
		return err
	}
	raw, err := winReadRegular(archive+".receipt", 16<<10)
	if err != nil {
		return err
	}
	var r winPreparedUpdate
	if json.Unmarshal(raw, &r) != nil || r.Tag != tag || !winTrustedReceipt(r) {
		return errors.New("cached release signature cannot be verified")
	}
	if info, e := os.Lstat(archive); e != nil || !info.Mode().IsRegular() {
		return errors.New("cached ZIP is not a regular file")
	}
	// Apply the same immutable bytes we just verified, not a second read
	// from a mutable cached path between integrity check and extraction.
	if r.Asset.Size > 128<<20 {
		return errors.New("launcher update exceeds the installation size limit")
	}
	f, err := os.Open(archive)
	if err != nil {
		return err
	}
	rawZIP, err := io.ReadAll(io.LimitReader(f, r.Asset.Size+1))
	f.Close()
	if err != nil {
		return err
	}
	if int64(len(rawZIP)) != r.Asset.Size || !strings.EqualFold(fmt.Sprintf("%x", sha256.Sum256(rawZIP)), r.Asset.Digest[7:]) {
		return errArchiveChecksum
	}
	return winUpdateFilesReader(root, bytes.NewReader(rawZIP), int64(len(rawZIP)), tag, true)
}

const winRestartScript = `
$ErrorActionPreference = 'Stop'
$psi = New-Object Diagnostics.ProcessStartInfo
$psi.FileName=$env:IMPERIUM_RESTART_LAUNCHER_EXE
$psi.WorkingDirectory=[IO.Path]::GetDirectoryName($psi.FileName)
$psi.UseShellExecute=$true
[void][Diagnostics.Process]::Start($psi)
`

func winRestartLauncher(root string) error {
	cmd := exec.Command("powershell.exe", "-NoProfile", "-STA", "-EncodedCommand", encodedPowerShell(winRestartScript))
	cmd.Env = append(os.Environ(), "IMPERIUM_RESTART_LAUNCHER_EXE="+filepath.Join(root, winUpdateExe))
	return cmd.Run()
}

func winUpdateDialog(message string) {
	const code = `Add-Type -AssemblyName System.Windows.Forms; [void][Windows.Forms.MessageBox]::Show($env:IMPERIUM_UPDATE_MESSAGE,'Imperium',[Windows.Forms.MessageBoxButtons]::OK,[Windows.Forms.MessageBoxIcon]::Warning)`
	cmd := exec.Command("powershell.exe", "-NoProfile", "-STA", "-EncodedCommand", encodedPowerShell(code))
	cmd.Env = append(os.Environ(), "IMPERIUM_UPDATE_MESSAGE="+message)
	_ = cmd.Run()
}

func winInstallHelperRoot() (string, error) {
	cache, err := os.UserCacheDir()
	if err != nil {
		return "", err
	}
	dir := filepath.Join(cache, "Imperium Zero Hour", "Update Helpers")
	if err := os.MkdirAll(dir, 0700); err != nil {
		return "", err
	}
	return dir, nil
}

func winPruneExpiredHelpers() {
	dir, err := winInstallHelperRoot()
	if err != nil {
		return
	}
	list, err := os.ReadDir(dir)
	if err != nil {
		return
	}
	for _, ent := range list {
		name := ent.Name()
		if !ent.IsDir() || !strings.HasPrefix(name, "imperium-helper-") {
			continue
		}
		fi, err := ent.Info()
		if err != nil || time.Since(fi.ModTime()) < 24*time.Hour {
			continue
		}
		p := filepath.Join(dir, name)
		if files, err := os.ReadDir(p); err == nil && len(files) == 1 && files[0].Name() == "ImperiumUpdateHelper.exe" && files[0].Type().IsRegular() {
			if os.Remove(filepath.Join(p, files[0].Name())) == nil {
				_ = os.Remove(p)
			}
		}
	}
}

func winStartInstaller(exe, base, tag string) error {
	if _, ok := parseUpdateVersion(tag); !ok {
		return errors.New("invalid requested launcher version")
	}
	if !strings.EqualFold(filepath.Base(exe), winUpdateExe) {
		return errors.New("the launcher must be installed as Play Imperium.exe")
	}
	if _, err := winInspectInstall(base); err != nil {
		return err
	}
	cache, err := winInstallHelperRoot()
	if err != nil {
		return err
	}
	work, err := os.MkdirTemp(cache, "imperium-helper-")
	if err != nil {
		return err
	}
	helper := filepath.Join(work, "ImperiumUpdateHelper.exe")
	if err := winCopyRegular(exe, helper); err != nil {
		_ = os.RemoveAll(work)
		return err
	}
	cmd := exec.Command(helper, "--release-install-helper", base, strconv.Itoa(os.Getpid()), tag)
	if err := cmd.Start(); err != nil {
		_ = os.RemoveAll(work)
		return err
	}
	_ = cmd.Process.Release()
	return nil
}

func winWaitLauncher(pid int) error {
	p, err := os.FindProcess(pid)
	if err != nil {
		// ERROR_INVALID_PARAMETER / ERROR_NOT_FOUND: the launcher has already
		// exited. Other failures do not establish that it is safe to proceed.
		if errors.Is(err, os.ErrProcessDone) || errors.Is(err, syscall.Errno(87)) || errors.Is(err, syscall.Errno(1168)) {
			return nil
		}
		return err
	}
	defer p.Release()
	done := make(chan error, 1)
	go func() { _, err := p.Wait(); done <- err }()
	select {
	case err := <-done:
		return err
	case <-time.After(25 * time.Second):
		return errors.New("launcher is still running")
	}
}

func runWindowsInstallHelper(base, pidText, tag string) error {
	pid, err := strconv.Atoi(pidText)
	if runtime.GOOS != "windows" || err != nil || pid <= 0 || pid == os.Getpid() {
		return errors.New("invalid Windows update helper arguments")
	}
	if err := winWaitLauncher(pid); err != nil {
		winUpdateDialog("Update not installed: " + err.Error())
		return err
	}
	if err := winApplyPrepared(base, tag); err != nil {
		winUpdateDialog("Update did not finish. Details:\n\n" + err.Error())
		if _, e := os.Lstat(filepath.Join(base, winUpdateTransaction)); os.IsNotExist(e) {
			_ = winRestartLauncher(base)
		}
		return err
	}
	if err := winRestartLauncher(base); err != nil {
		winUpdateDialog("Update is installed. Windows did not reopen the launcher. Open Play Imperium.exe to continue.\n\n" + err.Error())
		return err
	}
	return nil
}
func runWindowsReleaseUpdate(mode, channel string) error {
	st := &statusWriter{path: downloadStatusPath(), terminalPath: os.Getenv("IMPERIUM_STATUS_TERMINAL_FILE")}
	report := func(stage, tag, file string) {
		st.emit(downloadStatus{Type: "done", Stage: stage, Version: tag, UpdateFile: file})
	}
	if (mode != "check" && mode != "stage" && mode != "prepare") || (channel != "stable" && channel != "preview") || runtime.GOOS != "windows" {
		return errors.New("invalid update request")
	}
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	marker, err := os.ReadFile(filepath.Join(filepath.Dir(exe), winUpdateMarker))
	current := strings.TrimSpace(string(marker))
	if _, valid := parseUpdateVersion(current); err != nil || !valid {
		report("unversioned", "", "")
		return nil
	}
	st.emit(downloadStatus{Type: "stage", Stage: "release-check"})
	api := &http.Client{Timeout: 15 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error {
		return errors.New("unexpected release metadata redirect")
	}}
	req, err := http.NewRequest(http.MethodGet, winUpdateAPI, nil)
	if err != nil {
		return err
	}
	req.Header.Set("Accept", "application/vnd.github+json")
	req.Header.Set("User-Agent", "Imperium-Windows-Launcher")
	body, err := request(api, req, 4<<20)
	if err != nil {
		report("check-error", "", "")
		return nil
	}
	var releases []windowsRelease
	if err := json.Unmarshal(body, &releases); err != nil {
		report("check-error", "", "")
		return nil
	}
	tag, asset, err := chooseWindowsUpdate(current, channel == "preview", releases)
	if err != nil || (tag != "" && !validWindowsUpdateAsset(tag, asset)) {
		report("metadata-error", tag, "")
		return nil
	}
	if tag == "" {
		report("current", current, "")
		return nil
	}
	if mode == "check" {
		report("available", tag, "")
		return nil
	}
	var prepared winPreparedUpdate
	if mode == "prepare" {
		if _, err := winInspectInstall(filepath.Dir(exe)); err != nil {
			report("bootstrap", tag, "")
			return nil
		}
		st.emit(downloadStatus{Type: "stage", Stage: "signature"})
		sig, err := winFetchSignature(tag, releases)
		prepared = winPreparedUpdate{Tag: tag, Asset: asset, Signature: sig}
		if err != nil || !winTrustedReceipt(prepared) {
			report("signature-error", tag, "")
			return nil
		}
	}
	cache, err := os.UserCacheDir()
	if err != nil {
		report("download-error", tag, "")
		return nil
	}
	dir := filepath.Join(cache, "Imperium Zero Hour", "Updates", tag)
	if err := os.MkdirAll(dir, 0700); err != nil {
		report("download-error", tag, "")
		return nil
	}
	file := filepath.Join(dir, winUpdateAsset)
	client := archiveClient(trustedWindowsUpdateCDN)
	if err := downloadGameArchiveWith(client, func() (string, error) { return asset.URL, nil },
		asset.Size, asset.Digest[7:], file, st); err != nil {
		report("download-error", tag, "")
		return nil
	}
	if err := winMarkInternet(file); err != nil {
		report("zone-error", tag, "")
		return nil
	}
	if mode == "prepare" {
		if err := winWriteReceipt(file+".receipt", prepared); err != nil {
			report("download-error", tag, "")
			return nil
		}
		report("install-ready", tag, "")
		return nil
	}
	report("ready", tag, file)
	return nil
}

func run() error {
	if (runtime.GOOS == "darwin" || runtime.GOOS == "windows") && len(os.Args) >= 4 && len(os.Args) <= 5 && os.Args[1] == "--launcher-menu-click" {
		wav, err := menuClickWAV(os.Args[2], os.Args[3])
		if err != nil {
			return err
		}
		wav, err = menuClickPCM(wav)
		if err != nil {
			return err
		}
		if len(os.Args) == 5 {
			f, err := os.OpenFile(os.Args[4], os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
			if err != nil {
				return err
			}
			_, err = f.Write(wav)
			return errors.Join(err, f.Close())
		}
		_, err = os.Stdout.Write(wav)
		return err
	}
	if len(os.Args) == 5 && os.Args[1] == "--release-install-helper" {
		return runWindowsInstallHelper(os.Args[2], os.Args[3], os.Args[4])
	}
	if len(os.Args) == 4 && os.Args[1] == "--release-update" {
		return runWindowsReleaseUpdate(os.Args[2], os.Args[3])
	}
	if len(os.Args) == 2 && os.Args[1] == "--find-local-game" {
		root, err := gameDownloadRoot()
		if err != nil {
			return err
		}
		gen, zh := detectInstalledGameDirs(root)
		return json.NewEncoder(os.Stdout).Encode(downloadStatus{Type: "done", Generals: gen, ZeroHour: zh})
	}
	if len(os.Args) == 4 && (os.Args[1] == "--managed-game-files" || os.Args[1] == "--trash-game-files") {
		return manageDownloadedGame(os.Args[1], os.Args[2], os.Args[3])
	}
	if len(os.Args) == 2 && (os.Args[1] == "--download-game" || os.Args[1] == "--download-russian" || os.Args[1] == "--download-ofs") {
		return runDownloadMode(os.Args[1])
	}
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
	winPruneExpiredHelpers()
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
	if settings.UpdateTag != "" {
		if err := winStartInstaller(exe, base, settings.UpdateTag); err != nil {
			winUpdateDialog("Unable to start the update. The original files were not replaced.\n\n" + err.Error())
			return err
		}
		return nil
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
	if !settings.OFSEnabled && settings.GameLanguage == "ru" && !languagePackValid(settings.Pack) {
		packPath, err := ensureRussianPack(configDir, settings.UILanguage)
		if err != nil {
			if settings.UILanguage == "ru" {
				return fmt.Errorf("не удалось скачать русский языковой пакет: %w", err)
			}
			return fmt.Errorf("could not download Russian language pack: %w", err)
		}
		settings.Pack = packPath
		settings.PackDetached = false
		_ = saveLauncherSettings(configDir, settings)
	}
	args, e := launcherArgs(settings)
	if e != nil {
		if settings.UILanguage == "ru" {
			if settings.OFSEnabled {
				return errors.New("файлы мода Operation Firestorm отсутствуют или повреждены")
			}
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
		// The WinForms parent expects only an exit status for this read-only probe.
		if len(os.Args) != 4 || os.Args[1] != "--managed-game-files" {
			fmt.Fprintln(os.Stderr, e)
		}
		os.Exit(1)
	}
}
