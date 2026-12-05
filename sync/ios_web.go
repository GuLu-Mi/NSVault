package main

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"io"
	"mime"
	"net"
	"net/http"
	"os"
	"path"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	maxHTML        = 2 << 20
	maxDisplayFile = 16 << 20
	displayTTL     = 30 * time.Minute
	maxDisplayRefs = 2048
)

type vaultWeb struct {
	root, origin, prefix, host string
	server                     *http.Server
	done                       chan struct{}
	mu                         sync.Mutex
	display                    map[string]webDisplay
}

type webDisplay struct {
	path    string
	expires time.Time
}

func webToken() (string, error) {
	var value [24]byte
	_, err := rand.Read(value[:])
	return hex.EncodeToString(value[:]), err
}

func startVaultWeb(root string) (*vaultWeb, error) {
	realRoot, err := filepath.EvalSymlinks(root)
	if err != nil {
		return nil, err
	}
	entry, err := os.Stat(filepath.Join(realRoot, "index.html"))
	if err != nil || !entry.Mode().IsRegular() {
		return nil, errors.New("missing-web-entry")
	}
	token, err := webToken()
	if err != nil {
		return nil, err
	}
	ln, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		return nil, err
	}
	host := ln.Addr().String()
	w := &vaultWeb{
		root: realRoot, host: host, origin: "http://" + host, prefix: "/" + token + "/",
		done: make(chan struct{}), display: make(map[string]webDisplay),
	}
	w.server = &http.Server{
		Handler: http.HandlerFunc(w.serve), ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout: 10 * time.Second, WriteTimeout: time.Minute, IdleTimeout: 30 * time.Second,
		MaxHeaderBytes: 16 << 10,
	}
	go func() {
		defer close(w.done)
		_ = w.server.Serve(ln)
	}()
	return w, nil
}

func (w *vaultWeb) entryURL() string { return w.origin + w.prefix + "index.html" }

func (w *vaultWeb) stop() {
	_ = w.server.Close()
	<-w.done
}

func (w *vaultWeb) register(file string) (string, error) {
	resolved, err := filepath.EvalSymlinks(file)
	if err != nil {
		return "", err
	}
	info, err := os.Stat(resolved)
	kind := webMIME(resolved)
	if err != nil || !info.Mode().IsRegular() || info.Size() > maxDisplayFile ||
		!(strings.HasPrefix(kind, "image/") || strings.HasPrefix(kind, "audio/")) {
		return "", errors.New("invalid-display-file")
	}
	w.mu.Lock()
	defer w.mu.Unlock()
	now := time.Now()
	for token, registered := range w.display {
		if !registered.expires.After(now) {
			delete(w.display, token)
		} else if registered.path == resolved {
			w.display[token] = webDisplay{resolved, now.Add(displayTTL)}
			return w.origin + w.prefix + "_display/" + token, nil
		}
	}
	if len(w.display) >= maxDisplayRefs {
		return "", errors.New("display-limit")
	}
	token, err := webToken()
	if err != nil {
		return "", err
	}
	w.display[token] = webDisplay{resolved, now.Add(displayTTL)}
	return w.origin + w.prefix + "_display/" + token, nil
}

func (w *vaultWeb) open(name string) (*os.File, string, error) {
	var file string
	var err error
	token, display := strings.CutPrefix(name, "_display/")
	if display {
		w.mu.Lock()
		registered := w.display[token]
		w.mu.Unlock()
		if !registered.expires.After(time.Now()) {
			return nil, "", os.ErrNotExist
		}
		file = registered.path
	} else {
		file, err = insideFile(w.root, filepath.Join(w.root, filepath.FromSlash(name)))
		if err != nil {
			return nil, "", err
		}
	}
	info, err := os.Stat(file)
	if err != nil || !info.Mode().IsRegular() || (display && info.Size() > maxDisplayFile) {
		return nil, "", os.ErrNotExist
	}
	f, err := os.Open(file)
	return f, file, err
}

func (w *vaultWeb) serve(out http.ResponseWriter, req *http.Request) {
	if req.Host != w.host {
		http.Error(out, "invalid host", http.StatusMisdirectedRequest)
		return
	}
	if req.Method != http.MethodGet && req.Method != http.MethodHead {
		out.Header().Set("Allow", "GET, HEAD")
		http.Error(out, "invalid method", http.StatusMethodNotAllowed)
		return
	}
	name, matches := strings.CutPrefix(req.URL.Path, w.prefix)
	if !matches || name == "" || !filepath.IsLocal(filepath.FromSlash(name)) ||
		path.Clean(name) != name || strings.ContainsAny(name, "\\:\x00") {
		http.NotFound(out, req)
		return
	}
	file, filename, err := w.open(name)
	if err != nil {
		http.NotFound(out, req)
		return
	}
	defer file.Close()
	info, err := file.Stat()
	if err != nil {
		http.NotFound(out, req)
		return
	}
	kind := webMIME(filename)
	csp := webCSP
	if strings.HasPrefix(kind, "text/html") {
		if info.Size() > maxHTML {
			http.NotFound(out, req)
			return
		}
		csp, err = documentCSP(file)
		if err != nil {
			http.Error(out, "invalid document", http.StatusInternalServerError)
			return
		}
	}
	headers := out.Header()
	headers.Set("Content-Security-Policy", csp)
	headers.Set("X-Content-Type-Options", "nosniff")
	headers.Set("Referrer-Policy", "no-referrer")
	headers.Set("Cross-Origin-Resource-Policy", "same-origin")
	headers.Set("Cache-Control", "no-store")
	headers.Set("Content-Type", kind)
	if strings.Contains(req.Header.Get("Range"), ",") {
		headers.Set("Content-Range", "bytes */"+strconv.FormatInt(info.Size(), 10))
		http.Error(out, "invalid range", http.StatusRequestedRangeNotSatisfiable)
		return
	}
	http.ServeContent(out, req, info.Name(), info.ModTime(), file)
}

const webCSP = "default-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'self'; " +
	"script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; connect-src 'self'; " +
	"img-src 'self' data: blob:; media-src 'self' data: blob:; frame-src 'self'; worker-src 'self' blob:"

var inlineScripts = regexp.MustCompile(`(?is)<script(?:\s[^>]*?)?>(.*?)</script\s*>`)

func documentCSP(file *os.File) (string, error) {
	data, err := io.ReadAll(io.LimitReader(file, maxHTML+1))
	if err != nil {
		return "", err
	}
	if _, err := file.Seek(0, io.SeekStart); err != nil {
		return "", err
	}
	// HTML normalizes CRLF and CR; CSP hashes the resulting script text.
	html := strings.NewReplacer("\r\n", "\n", "\r", "\n").Replace(string(data))
	var hashes strings.Builder
	for _, match := range inlineScripts.FindAllStringSubmatch(html, -1) {
		if match[1] != "" {
			hash := sha256.Sum256([]byte(match[1]))
			hashes.WriteString(" 'sha256-" + base64.StdEncoding.EncodeToString(hash[:]) + "'")
		}
	}
	return strings.Replace(webCSP, "'wasm-unsafe-eval'", "'wasm-unsafe-eval'"+hashes.String(), 1), nil
}

func insideFile(root, file string) (string, error) {
	resolved, err := filepath.EvalSymlinks(file)
	if err != nil {
		return "", err
	}
	relative, err := filepath.Rel(root, resolved)
	if err != nil || relative == "." || !filepath.IsLocal(relative) {
		return "", os.ErrPermission
	}
	return resolved, nil
}

func webMIME(file string) string {
	ext := strings.ToLower(filepath.Ext(file))
	switch ext {
	case ".js", ".mjs":
		return "text/javascript; charset=utf-8"
	case ".html":
		return "text/html; charset=utf-8"
	case ".css":
		return "text/css; charset=utf-8"
	case ".json":
		return "application/json"
	case ".webp":
		return "image/webp"
	case ".jpg", ".jpeg":
		return "image/jpeg"
	case ".png":
		return "image/png"
	case ".glb":
		return "model/gltf-binary"
	case ".wav":
		return "audio/wav"
	case ".mp3":
		return "audio/mpeg"
	case ".m4a":
		return "audio/mp4"
	case ".aac":
		return "audio/aac"
	case ".aiff", ".aif":
		return "audio/aiff"
	case ".caf":
		return "audio/x-caf"
	case ".wasm":
		return "application/wasm"
	}
	if kind := mime.TypeByExtension(ext); kind != "" {
		return kind
	}
	return "application/octet-stream"
}
