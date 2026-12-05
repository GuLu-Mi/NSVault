package main

import (
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestIOSWebServesOnlyItsSession(t *testing.T) {
	root := t.TempDir()
	files := map[string]string{
		"index.html":    "<script>window.probe = true</script>",
		"app.js":        "export {}",
		"releases.json": "[]",
		"sample.webp":   "0123456789",
		"cartridge.glb": "glTF",
		"step.wav":      "RIFF",
	}
	for name, content := range files {
		if err := os.WriteFile(filepath.Join(root, name), []byte(content), 0600); err != nil {
			t.Fatal(err)
		}
	}
	server, err := startVaultWeb(root)
	if err != nil {
		t.Fatal(err)
	}
	defer server.stop()
	mime := map[string]string{
		"index.html": "text/html", "app.js": "text/javascript", "releases.json": "application/json",
		"sample.webp": "image/webp", "cartridge.glb": "model/gltf-binary", "step.wav": "audio/wav",
	}
	base := strings.TrimSuffix(server.entryURL(), "index.html")
	for name, content := range files {
		resp := webRequest(t, "GET", base+name, "", "")
		if resp.status != 200 || resp.body != content || !strings.HasPrefix(resp.header.Get("Content-Type"), mime[name]) {
			t.Errorf("%s: %+v", name, resp)
		}
		if name == "index.html" {
			csp := resp.header.Get("Content-Security-Policy")
			if !strings.Contains(csp, "script-src 'self' 'wasm-unsafe-eval' 'sha256-") || strings.Contains(csp, "script-src 'self' 'unsafe-inline'") {
				t.Fatalf("unsafe inline script policy: %q", csp)
			}
		}
	}
	tests := []struct {
		name, method, url, host, byteRange string
		status                             int
		body                               string
	}{
		{"head", "HEAD", base + "sample.webp", "", "", 200, ""},
		{"range", "GET", base + "sample.webp", "", "bytes=2-5", 206, "2345"},
		{"suffix", "GET", base + "sample.webp", "", "bytes=-2", 206, "89"},
		{"past-eof", "GET", base + "sample.webp", "", "bytes=10-", 416, ""},
		{"multiple", "GET", base + "sample.webp", "", "bytes=0-1,9-9", 416, ""},
		{"host", "GET", base + "index.html", "untrusted.invalid", "", 421, ""},
		{"session", "GET", server.origin + "/no-session/index.html", "", "", 404, ""},
		{"escape", "GET", base + "%2e%2e/index.html", "", "", 404, ""},
		{"backslash", "GET", base + "%5cindex.html", "", "", 404, ""},
		{"missing", "GET", base + "missing", "", "", 404, ""},
		{"directory", "GET", base, "", "", 404, ""},
		{"method", "POST", base + "index.html", "", "", 405, ""},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got := webRequest(t, tt.method, tt.url, tt.host, tt.byteRange)
			if got.status != tt.status || (tt.status < 400 && got.body != tt.body) {
				t.Fatalf("got %d %q, want %d %q", got.status, got.body, tt.status, tt.body)
			}
		})
	}
}

func TestIOSWebRegistersOpaqueThumbnails(t *testing.T) {
	root := t.TempDir()
	if err := os.WriteFile(filepath.Join(root, "index.html"), []byte("<html></html>"), 0600); err != nil {
		t.Fatal(err)
	}
	server, err := startVaultWeb(root)
	if err != nil {
		t.Fatal(err)
	}
	defer server.stop()
	file := filepath.Join(t.TempDir(), "private.jpg")
	if err = os.WriteFile(file, []byte("image"), 0600); err != nil {
		t.Fatal(err)
	}
	url, err := server.register(file)
	if err != nil || strings.Contains(url, "private") {
		t.Fatalf("register = %q, %v", url, err)
	}
	got := webRequest(t, "GET", url, "", "")
	if got.status != 200 || got.body != "image" || got.header.Get("Content-Type") != "image/jpeg" {
		t.Fatalf("unexpected image result: %+v", got)
	}
	if _, err := server.register(filepath.Dir(file)); err == nil {
		t.Fatal("registered a directory")
	}
}

type webResult struct {
	status int
	header http.Header
	body   string
}

func webRequest(t *testing.T, method, url, host, byteRange string) webResult {
	t.Helper()
	req, err := http.NewRequest(method, url, nil)
	if err != nil {
		t.Fatal(err)
	}
	if host != "" {
		req.Host = host
	}
	if byteRange != "" {
		req.Header.Set("Range", byteRange)
	}
	client := &http.Client{Transport: &http.Transport{DisableKeepAlives: true}}
	resp, err := client.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(resp.Body)
	if err != nil {
		t.Fatal(err)
	}
	return webResult{resp.StatusCode, resp.Header, string(data)}
}
