package main

import (
	"archive/zip"
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/sha256"
	"encoding/base64"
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
	"strings"
	"time"
)

// Public QuickMatch archive linked from the upstream GeneralsX wiki. No game
// data is redistributed. Pin the exact bytes so an upstream change can't
// silently install different maps on either platform.
const packName = "QuickMatch_Maps_ZH.zip"
const packSHA = "78f2463d6c0ce9a3c4d2d0bcab4f328631c409accc007a240280e274e3448258"
const publicKey = "9OlYi9O5ut_6oc7IXroPl_9pJPOMfCVpSHQxP5wO_2w"
const packSize int64 = 5190887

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
func install(maps, local string) error {
	marker := filepath.Join(maps, ".imperium-quickmatch-"+packSHA)
	if _, e := os.Stat(marker); e == nil {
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
	if len(groups) != 22 {
		return errors.New("unexpected map count")
	}
	if e = os.MkdirAll(maps, 0755); e != nil {
		return e
	}
	tmp, e := os.MkdirTemp(maps, ".quickmatch-")
	if e != nil {
		return e
	}
	defer os.RemoveAll(tmp)
	for name, files := range groups {
		want := name + "/" + name + ".map"
		found := false
		dst := filepath.Join(maps, name)
		if _, e := os.Lstat(dst); e == nil {
			if info, e := os.Stat(filepath.Join(dst, name+".map")); e != nil || !info.Mode().IsRegular() {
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
	return os.WriteFile(marker, []byte("QuickMatch map pack installed\n"), 0644)
}

func ps(code string) string {
	// Static PowerShell scripts only: no user strings are interpreted as code.
	b, e := exec.Command("powershell.exe", "-NoProfile", "-STA", "-Command", "[Console]::OutputEncoding=[Text.Encoding]::UTF8; "+code).Output()
	if e != nil {
		return ""
	}
	return strings.TrimSpace(strings.TrimPrefix(string(b), "\ufeff"))
}
func pick(zero bool) string {
	prompt := "Choose your original Command and Conquer Generals folder (INI.big)"
	if zero {
		prompt = "Choose your original Zero Hour folder (INIZH.big)"
	}
	return ps("Add-Type -AssemblyName System.Windows.Forms; $d=New-Object Windows.Forms.FolderBrowserDialog; $d.Description='" + prompt + "'; if ($d.ShowDialog() -eq 'OK') {$d.SelectedPath}")
}
func exists(dir, file string) bool {
	if dir == "" {
		return false
	}
	f, e := os.Stat(filepath.Join(dir, file))
	return e == nil && f.Mode().IsRegular()
}
func find(base string, zero bool) string {
	file, env, key := "INI.big", "CNC_GENERALS_PATH", "generals-folder.txt"
	names := []string{"Command and Conquer Generals", "Command & Conquer Generals", "Generals"}
	if zero {
		file, env, key = "INIZH.big", "CNC_GENERALS_ZH_PATH", "zero-hour-folder.txt"
		names = []string{"Command and Conquer Generals - Zero Hour", "Command & Conquer Generals Zero Hour", "GeneralsZH", "GeneralsMD"}
	}
	config, _ := os.UserConfigDir()
	configDir := filepath.Join(config, "Imperium Zero Hour")
	saved, _ := os.ReadFile(filepath.Join(configDir, key))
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
	if p := pick(zero); exists(p, file) {
		if config != "" && os.MkdirAll(configDir, 0755) == nil {
			_ = os.WriteFile(filepath.Join(configDir, key), []byte(p), 0644)
		}
		return p
	}
	return ""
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
	docs := ps("[Environment]::GetFolderPath('MyDocuments')")
	if docs == "" {
		docs = filepath.Join(home, "Documents")
	}
	if e = install(filepath.Join(docs, "Command and Conquer Generals Zero Hour Data", "Maps"), local); e != nil {
		fmt.Fprintln(os.Stderr, "QuickMatch maps not installed:", e)
		fmt.Fprintln(os.Stderr, "See https://generalsx.org/maps. Offline and LAN can run without them.")
	}
	gen, zh := find(base, false), find(base, true)
	if gen == "" || zh == "" {
		return errors.New("original Generals and Zero Hour data folders are required")
	}
	_ = os.Setenv("CNC_GENERALS_PATH", gen)
	_ = os.Setenv("CNC_GENERALS_ZH_PATH", zh)
	if info, e := os.Stat(filepath.Join(base, "fonts")); e == nil && info.IsDir() {
		_ = os.Setenv("GX_BUNDLE_FONTS", filepath.Join(base, "fonts"))
	}
	cmd := exec.Command(filepath.Join(base, "GeneralsXZH.exe"), "-assetPath", zh, "-generalsAssetPath", gen)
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
