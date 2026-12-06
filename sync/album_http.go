package main

import (
	"net/http"
	"os"
	"strings"
	"time"
)

func (e *engine) serveLocalAlbum(w http.ResponseWriter, r *http.Request) {
	site := r.Header.Get("Sec-Fetch-Site")
	if site == "cross-site" || site == "same-site" {
		http.NotFound(w, r)
		return
	}
	parts := strings.Split(strings.TrimPrefix(r.URL.Path, "/album-media/"), "/")
	if len(parts) != 2 || !hashKey(parts[0]) || !hashKey(parts[1]) {
		http.NotFound(w, r)
		return
	}
	e.Lock()
	item, exists := e.album.items[parts[0]+":"+parts[1]]
	if !exists || item.Deleted {
		e.Unlock()
		http.NotFound(w, r)
		return
	}
	f, err := os.Open(e.album.path(item.Hash))
	e.Unlock()
	if err != nil {
		http.NotFound(w, r)
		return
	}
	defer f.Close()
	w.Header().Set("Content-Type", item.Mime)
	w.Header().Set("Cache-Control", "no-store")
	http.ServeContent(w, r, item.Name, time.Time{}, f)
}
