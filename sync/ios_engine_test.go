package main

import (
	"encoding/json"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func mobileDevice(t *testing.T, name string) *engine {
	t.Helper()
	e, err := newMobileEngine(t.TempDir(), name)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { e.stopMobile() })
	return e
}

func TestIOSForegroundExplicitPairing(t *testing.T) {
	mobile, desktop := mobileDevice(t, "iPhone"), device(t, "desktop")
	doc := sample(t, false)
	req(t, mobile, request{Op: "view", Doc: &doc})
	if got := req(t, mobile, request{Op: "status"}); got.Port != "" {
		t.Fatalf("offline status started a listener on %s", got.Port)
	}
	if _, err := mobile.run(request{Op: "invite"}); err == nil {
		t.Fatal("offline invite opened a listener")
	}
	port := req(t, mobile, request{Op: "wake"}).Port
	if port == "" || req(t, mobile, request{Op: "wake"}).Port != port {
		t.Fatal("foreground listener was not idempotent")
	}
	inv := req(t, desktop, request{Op: "invite"})
	if _, err := mobile.run(request{Op: "pair", Code: inv.Code}); err == nil || err.Error() != "address" {
		t.Fatalf("pairing must require an explicit address, got %v", err)
	}
	req(t, mobile, request{Op: "pair", Code: inv.Code, Address: "127.0.0.1:" + desktop.port})
	req(t, mobile, request{Op: "sleep"})
	req(t, mobile, request{Op: "sleep"})
	if _, err := net.DialTimeout("tcp4", net.JoinHostPort("127.0.0.1", port), time.Second); err == nil {
		t.Fatal("listener remained open in background")
	}
	if got := req(t, mobile, request{Op: "status"}); got.Port != "" || len(got.Peers) != 1 {
		t.Fatalf("background status must retain peers and remain offline: %+v", got)
	}
	req(t, mobile, request{Op: "wake"})
	req(t, mobile, request{Op: "manual"})
	deadline := time.Now().Add(5 * time.Second)
	for {
		got := view(t, desktop, document{5, []record{}, []record{}})
		if len(got.Rows) == 1 {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("manual sync did not reach paired desktop after wake")
		}
		time.Sleep(20 * time.Millisecond)
	}
}

func TestIOSSleepCancelsInFlightPair(t *testing.T) {
	e := mobileDevice(t, "iPhone")
	req(t, e, request{Op: "wake"})
	stalled, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer stalled.Close()
	connection := make(chan net.Conn, 1)
	go func() {
		conn, _ := stalled.Accept()
		connection <- conn
	}()
	pairResult := make(chan error, 1)
	go func() {
		_, err := e.run(request{
			Op: "pair", Code: "AAAAAAAABB-123456", Address: stalled.Addr().String(),
		})
		pairResult <- err
	}()
	select {
	case conn := <-connection:
		if conn == nil {
			t.Fatal("pair could not open a connection")
		}
		defer conn.Close()
	case <-time.After(2 * time.Second):
		t.Fatal("pair did not connect")
	}
	sleepResult := make(chan error, 1)
	go func() {
		_, err := e.run(request{Op: "sleep"})
		sleepResult <- err
	}()
	select {
	case err := <-sleepResult:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("sleep waited for the stalled TLS handshake")
	}
	if err := <-pairResult; err == nil || err.Error() != "paused" {
		t.Fatalf("expected paused pairing, got %v", err)
	}
}

func TestIOSPairReportsExpiredInvitation(t *testing.T) {
	receiver, mobile := device(t, "desktop"), mobileDevice(t, "iPhone")
	req(t, mobile, request{Op: "wake"})
	invite := req(t, receiver, request{Op: "invite"})
	receiver.Lock()
	receiver.inviteUntil = time.Now().Add(-time.Second)
	receiver.Unlock()
	_, err := mobile.run(request{Op: "pair", Code: invite.Code, Address: "127.0.0.1:" + invite.Port})
	if err == nil || err.Error() != "expired" {
		t.Fatalf("expected expired invitation, got %v", err)
	}
}

func TestIOSUpdateAddressPinsFullCertificate(t *testing.T) {
	mobile := mobileDevice(t, "iPhone")
	original, replacement := mobileDevice(t, "iPad"), mobileDevice(t, "replacement")
	for _, e := range []*engine{mobile, original, replacement} {
		req(t, e, request{Op: "wake"})
	}
	pair(t, original, mobile)
	old := req(t, mobile, request{Op: "status"}).Peers[0]
	newAddress := "127.0.0.1:" + replacement.port
	q := request{Op: "updateAddress", ID: old.ID, Address: newAddress}
	if _, err := mobile.run(q); err == nil || err.Error() != "identity" {
		t.Fatalf("expected identity rejection, got %v", err)
	}
	if got := req(t, mobile, request{Op: "status"}).Peers[0]; got.Address != old.Address {
		t.Fatalf("rejected address replaced old endpoint: %+v", got)
	}
	dir := filepath.Dir(original.file)
	req(t, original, request{Op: "sleep"})
	block, err := net.Listen("tcp4", ":"+originalPort(t, old.Address))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { block.Close() })
	restarted, err := newMobileEngine(dir, "iPad")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { restarted.stopMobile() })
	q.Address = "127.0.0.1:" + req(t, restarted, request{Op: "wake"}).Port
	if q.Address == old.Address {
		t.Fatal("test did not move listener")
	}
	if got := req(t, mobile, q).Peers[0]; got.Address != q.Address || got.ID != old.ID {
		t.Fatalf("pinned endpoint update failed: %+v", got)
	}
}

func originalPort(t *testing.T, address string) string {
	t.Helper()
	_, port, err := net.SplitHostPort(address)
	if err != nil {
		t.Fatal(err)
	}
	return port
}

func TestIOSAlbumImportUsesPrivateStaging(t *testing.T) {
	e := mobileDevice(t, "iPhone")
	staging := filepath.Join(filepath.Dir(e.file), "staging")
	item := &mediaItem{Game: strings.Repeat("a", 64), Name: "sample.jpg", Mime: "image/jpeg"}
	write := func(dir string) string {
		t.Helper()
		name := filepath.Join(dir, "photo.jpg")
		if err := os.WriteFile(name, []byte("original-media"), 0600); err != nil {
			t.Fatal(err)
		}
		return name
	}
	q := request{Op: "album", Path: write(t.TempDir()), Media: &mediaMessage{Op: "importPath", Item: item}}
	if _, err := e.run(q); err == nil {
		t.Fatal("accepted a file outside private staging")
	}
	q.Path = write(staging)
	one := req(t, e, q).Media.Item
	two := req(t, e, q).Media.Item
	if one.Hash != two.Hash || one.Version != two.Version || !hashKey(one.Hash) {
		t.Fatalf("duplicates did not resolve to the original: %+v %+v", one, two)
	}
	result := req(t, e, request{Op: "album", Media: &mediaMessage{Op: "path", Item: one}})
	if got, err := os.ReadFile(result.Media.Path); err != nil || string(got) != "original-media" {
		t.Fatalf("original changed: %q, %v", got, err)
	}
	if _, err := json.Marshal(result); err != nil {
		t.Fatal(err)
	}
}
