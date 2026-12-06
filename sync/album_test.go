package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func keyFor(s string) string { h := sha256.Sum256([]byte(s)); return hex.EncodeToString(h[:]) }

func TestLocalAlbumVideoRanges(t *testing.T) {
	e := device(t, "phone")
	video := []byte("0123456789")
	item := addMedia(t, e, "game", "clip.mp4", "video/mp4", video)
	url := "/album-media/" + item.Game + "/" + item.Hash
	rangeRequest := httptest.NewRequest(http.MethodGet, url, nil)
	rangeRequest.Header.Set("Range", "bytes=3-5")
	reply := httptest.NewRecorder()
	e.serveLocalAlbum(reply, rangeRequest)
	if reply.Code != http.StatusPartialContent || reply.Body.String() != "345" || reply.Header().Get("Content-Type") != "video/mp4" {
		t.Fatalf("incorrect video range: %d %s", reply.Code, reply.Body.String())
	}
	for _, missing := range []string{"/album-media/" + keyFor("another") + "/" + item.Hash, url} {
		if missing == url {
			req(t, e, request{Op: "album", Media: &mediaMessage{Op: "remove", Item: &item}})
		}
		reply := httptest.NewRecorder()
		e.serveLocalAlbum(reply, httptest.NewRequest(http.MethodGet, missing, nil))
		if reply.Code != http.StatusNotFound {
			t.Fatalf("invalid media must return 404, got %d", reply.Code)
		}
	}
}
func addMedia(t *testing.T, e *engine, game, name, mime string, data []byte) mediaItem {
	t.Helper()
	e.Lock()
	defer e.Unlock()
	m, err := e.importOriginal(mediaItem{Game: keyFor(game), Name: name, Mime: mime}, bytes.NewReader(data), false)
	if err != nil {
		t.Fatal(err)
	}
	return *m.Item
}
func syncRound(t *testing.T, e *engine) {
	t.Helper()
	req(t, e, request{Op: "status"})
	e.syncAll(true)
	e.Lock()
	defer e.Unlock()
	if e.status != "" {
		t.Fatal(e.status)
	}
}
func TestAlbumPairedManualRoundTrip(t *testing.T) {
	a, b, c := device(t, "A"), device(t, "B"), device(t, "C")
	pair(t, a, b)
	pair(t, a, c)
	video := bytes.Repeat([]byte("video"), 350000)
	photo := []byte("png")
	v := addMedia(t, b, "zelda", "clip.mp4", "video/mp4", video)
	pic := addMedia(t, a, "zelda", "picture.png", "image/png", photo)
	view(t, a, sample(t, false))
	syncRound(t, a)
	for _, e := range []*engine{a, b, c} {
		if e.state.Auto || len(e.album.list(v.Game)) != 2 {
			t.Fatalf("%s album or setting wrong", e.name)
		}
		for _, pair := range []struct {
			i mediaItem
			b []byte
		}{{v, video}, {pic, photo}} {
			file, err := os.ReadFile(e.album.path(pair.i.Hash))
			if err != nil || !bytes.Equal(file, pair.b) {
				t.Fatal("incorrect original", e.name, err)
			}
		}
	}
	last := b.progressAt
	v2 := addMedia(t, b, "zelda", "renamed.mp4", "video/mp4", video)
	if v != v2 {
		t.Fatal("duplicate name produced another item")
	}
	syncRound(t, a)
	if !b.progressAt.Equal(last) {
		t.Fatal("already transferred data was read or written again")
	}
	second := addMedia(t, b, "mario", "another title.mp4", "video/mp4", video)
	syncRound(t, a)
	if !b.progressAt.Equal(last) {
		t.Fatal("same blob for another game retransmitted")
	}
	req(t, b, request{Op: "album", Media: &mediaMessage{Op: "remove", Item: &v}})
	syncRound(t, a)
	for _, e := range []*engine{a, b, c} {
		if len(e.album.list(v.Game)) != 1 || len(e.album.list(second.Game)) != 1 {
			t.Fatal("deletion or association", e.name)
		}
	}
	again, err := newEngine(filepath.Dir(b.file), "B")
	if err != nil || len(again.album.list(v.Game)) != 1 {
		t.Fatal("restart", err)
	}
	req(t, c, request{Op: "sleep"})
	if err := a.exchangeAlbum(peer{ID: c.id}, "127.0.0.1:"+c.port, true); err == nil {
		t.Fatal("asleep peer served content")
	}
}
func TestAlbumPartialAndIntegrity(t *testing.T) {
	a, b := device(t, "A"), device(t, "B")
	data := bytes.Repeat([]byte("abcdefgh"), chunkSize)
	i := addMedia(t, a, "zelda", "video.mp4", "video/mp4", data)
	msg := func(e *engine, op string, pos int64, buf []byte) (*mediaMessage, error) {
		return e.mediaRequest(&mediaMessage{Op: op, Item: &i, Offset: pos, Data: buf}, "B")
	}
	if _, err := msg(b, "write", 0, data[:chunkSize]); err != nil {
		t.Fatal(err)
	}
	if transfer := req(t, b, request{Op: "status"}).Transfer; transfer == nil || transfer.Done != chunkSize || transfer.Total != i.Size {
		t.Fatal("missing in-flight byte progress", transfer)
	}
	if len(b.album.list(i.Game)) != 0 {
		t.Fatal("published partial")
	}
	again, err := newEngine(filepath.Dir(b.file), "B")
	if err != nil {
		t.Fatal(err)
	}
	r, err := msg(again, "probe", 0, nil)
	if err != nil || r.Offset != chunkSize {
		t.Fatal("resume", err, r)
	}
	pair(t, a, again)
	syncRound(t, a)
	for _, e := range []*engine{a, again} {
		if transfer := req(t, e, request{Op: "status"}).Transfer; transfer != nil {
			t.Fatal("finished file still visible on", e.name, transfer)
		}
	}
	if file, err := os.ReadFile(again.album.path(i.Hash)); err != nil || !bytes.Equal(file, data) {
		t.Fatal("resume bytes", err)
	}
	bad := device(t, "corrupted")
	for off := 0; off < len(data); off += chunkSize {
		if _, err := msg(bad, "write", int64(off), bytes.Repeat([]byte{0}, chunkSize)); err != nil {
			t.Fatal(err)
		}
	}
	if transfer := req(t, bad, request{Op: "status"}).Transfer; transfer != nil {
		t.Fatal("finished bytes shown while verification pending", transfer)
	}
	if _, err := msg(bad, "commit", 0, nil); err == nil || len(bad.album.list(i.Game)) != 0 {
		t.Fatal("accepted corrupt bytes")
	}
	r, _ = msg(bad, "probe", 0, nil)
	if r.Offset != 0 {
		t.Fatal("didn't discard corrupt file")
	}
	old := again.transfer
	if old.Done != i.Size || old.Total != i.Size || time.Since(again.progressAt) > time.Minute {
		t.Fatal("progress", old)
	}
}
