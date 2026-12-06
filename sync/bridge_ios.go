//go:build ios

package main

// #include <stdlib.h>
// #include <stdint.h>
// typedef void (*VaultProgress)(void *context, int64_t done, int64_t total);
// static inline void vaultProgress(VaultProgress fn, void *ctx, int64_t done, int64_t total) {
//     if (fn) fn(ctx, done, total);
// }
import "C"

import (
	"encoding/json"
	"io"
	"net"
	"net/http"
	"os"
	"strconv"
	"strings"
	"time"
	"unsafe"
)

var mobileEngine *engine

type albumImportReader struct {
	io.Reader
	done, total, reported int64
	callback              C.VaultProgress
	context               unsafe.Pointer
}

func (r *albumImportReader) Read(buffer []byte) (int, error) {
	n, err := r.Reader.Read(buffer)
	r.done += int64(n)
	if r.done-r.reported >= 512<<10 || r.done == r.total && r.done != r.reported {
		r.reported = r.done
		C.vaultProgress(r.callback, r.context, C.int64_t(r.done), C.int64_t(r.total))
	}
	return n, err
}

//export VaultImport
func VaultImport(path, game, name, mimeType *C.char, date C.int64_t, callback C.VaultProgress, context unsafe.Pointer) C.int {
	if mobileEngine == nil {
		return 0
	}
	f, err := os.Open(C.GoString(path))
	if err != nil {
		return 0
	}
	defer f.Close()
	info, err := f.Stat()
	if err != nil || !info.Mode().IsRegular() || info.Size() <= 0 {
		return 0
	}
	item := mediaItem{Game: C.GoString(game), Name: C.GoString(name), Mime: C.GoString(mimeType), Date: int64(date)}
	if !hashKey(item.Game) || !strings.HasPrefix(item.Mime, "image/") && !strings.HasPrefix(item.Mime, "video/") {
		return 0
	}
	content := &albumImportReader{Reader: f, total: info.Size(), callback: callback, context: context}
	if _, err := mobileEngine.copyOriginal(item, content, false, true); err != nil {
		return 0
	}
	return 1
}

//export VaultStart
func VaultStart(resources, storage, device *C.char, preferred C.int) C.int {
	e, err := newEngine(C.GoString(storage), C.GoString(device))
	if err != nil {
		return 0
	}
	// Keep WebKit preferences and thumbnails on the same origin across launches.
	ln, err := net.Listen("tcp4", net.JoinHostPort("127.0.0.1", strconv.Itoa(int(preferred))))
	if err != nil {
		ln, err = net.Listen("tcp4", "127.0.0.1:0")
	}
	if err != nil {
		return 0
	}
	mobileEngine = e
	root := os.DirFS(C.GoString(resources))
	files := http.FileServerFS(root)
	host := ln.Addr().String()
	server := &http.Server{ReadHeaderTimeout: 5 * time.Second, Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Host != host || (r.Method != "GET" && r.Method != "HEAD") {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("X-Content-Type-Options", "nosniff")
		if strings.HasPrefix(r.URL.Path, "/album-media/") {
			e.serveLocalAlbum(w, r)
			return
		}
		// The loopback server only exposes regular files in the bundled offline catalog.
		path := strings.TrimPrefix(r.URL.Path, "/")
		if path == "" {
			path = "index.html"
		}
		info, err := root.Open(path)
		if err != nil {
			http.NotFound(w, r)
			return
		}
		stat, err := info.Stat()
		info.Close()
		if err != nil || !stat.Mode().IsRegular() {
			http.NotFound(w, r)
			return
		}
		// The origin is stable across app upgrades so preferences survive. Revalidate
		// bundled resources so an old catalog cannot refer to assets from another build.
		w.Header().Set("Cache-Control", "no-cache")
		files.ServeHTTP(w, r)
	})}
	go server.Serve(ln)
	return C.int(ln.Addr().(*net.TCPAddr).Port)
}

//export VaultRequest
func VaultRequest(input, lanInterfaces *C.char) *C.char {
	var q request
	var out response
	err := json.Unmarshal([]byte(C.GoString(input)), &q)
	if err == nil && mobileEngine != nil && q.Path == "" && (q.Media == nil || (q.Media.Op != "importPath" && q.Media.Op != "path")) {
		if q.Op == "invite" {
			q.lanInterfaces = strings.Split(C.GoString(lanInterfaces), ",")
		}
		out, err = mobileEngine.run(q)
	} else {
		out.Error = "invalid"
	}
	if err != nil {
		out.Error = err.Error()
	}
	b, err := json.Marshal(out)
	if err != nil {
		return C.CString(`{"error":"encoding"}`)
	}
	return C.CString(string(b))
}
