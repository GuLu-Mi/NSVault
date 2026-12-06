package main

import (
	"encoding/json"
	"net"
	"path/filepath"
	"slices"
	"testing"
)

const gameID = "00000000-0000-4000-8000-000000000777"

func TestWindowsInvitationEndpoints(t *testing.T) {
	addresses := []net.IP{
		net.ParseIP("169.254.92.104"),
		net.ParseIP("169.254.251.24"),
		net.ParseIP("169.254.253.20"),
		net.ParseIP("192.168.31.33"),
		net.ParseIP("169.254.160.158"),
		net.ParseIP("192.168.31.33"),
		net.ParseIP("127.0.0.1"),
		net.ParseIP("fe80::1"),
	}
	if got := invitationEndpoints(addresses, "47381", true); !slices.Equal(got, []string{"192.168.31.33:47381"}) {
		t.Fatalf("Windows invitation displayed or encoded an incorrect first address: %v", got)
	}
	if got := invitationEndpoints(addresses[:2], "47381", true); !slices.Equal(got, []string{"169.254.92.104:47381", "169.254.251.24:47381"}) {
		t.Fatalf("no LAN address available, link-local fallback lost: %v", got)
	}
	if got := invitationEndpoints(addresses[:4], "47381", false); len(got) != 4 || got[0] != "169.254.92.104:47381" {
		t.Fatalf("other platforms' ordering changed: %v", got)
	}
}

func TestInviteWithoutLANInterface(t *testing.T) {
	e := device(t, "phone")
	req(t, e, request{Op: "invite"})
	_, err := e.run(request{Op: "invite", lanInterfaces: []string{"missing-lan-interface"}, LocalIP: "10.0.0.1"})
	if err == nil || err.Error() != "no-lan" {
		t.Fatalf("expected no LAN despite other addresses, got %v", err)
	}
	status := req(t, e, request{Op: "status"})
	if status.Code != "" || status.Address != "" || status.QR != "" {
		t.Fatal("stale invitation visible after losing the LAN")
	}
}

func sample(t *testing.T, wish bool) document {
	t.Helper()
	var r record
	if err := json.Unmarshal([]byte(`{"id":"`+gameID+`","game":"tears","gen":1,"currency":"HKD","cents":1234,"source":"A","targetCents":18900}`), &r); err != nil {
		t.Fatal(err)
	}
	if wish {
		delete(r, "cents")
		delete(r, "source")
		return document{5, []record{}, []record{r}}
	}
	delete(r, "targetCents")
	return document{5, []record{r}, []record{}}
}
func req(t *testing.T, e *engine, q request) response {
	t.Helper()
	r, err := e.run(q)
	if err != nil {
		t.Fatal(q.Op, err)
	}
	return r
}
func device(t *testing.T, name string) *engine {
	t.Helper()
	e, err := newEngine(t.TempDir(), name)
	if err != nil {
		t.Fatal(err)
	}
	return e
}
func view(t *testing.T, e *engine, d document) document {
	t.Helper()
	r := req(t, e, request{Op: "view", Doc: &d})
	if r.Doc != nil {
		req(t, e, request{Op: "ack", Doc: r.Doc})
		return *r.Doc
	}
	return d
}
func pair(t *testing.T, a, b *engine) {
	t.Helper()
	inv := req(t, a, request{Op: "invite"})
	req(t, b, request{Op: "pair", Code: inv.Code, Address: "127.0.0.1:" + a.port})
	if len(req(t, b, request{Op: "status"}).Peers) != 1 {
		t.Fatal("unpaired")
	}
	if _, err := b.run(request{Op: "pair", Code: inv.Code, Address: "127.0.0.1:" + a.port}); err == nil {
		t.Fatal("invitation reused")
	}
}
func receiveSync(t *testing.T, a, b *engine, manual bool) error {
	t.Helper()
	b.Lock()
	msg, _ := json.Marshal(packet{Version: 1, Records: b.state.Library, Port: b.port, Manual: manual})
	b.Unlock()
	_, _, err := b.send("127.0.0.1:"+a.port, "/v1/sync", a.id, msg)
	return err
}
func TestPairedReceiverWithAutoOff(t *testing.T) {
	a, b := device(t, "one"), device(t, "two")
	pair(t, a, b)
	view(t, b, sample(t, false))
	for _, manual := range []bool{true, false, true} {
		if err := receiveSync(t, a, b, manual); err != nil {
			t.Fatal("paired foreground device failed to receive", err)
		}
	}
	got := view(t, a, document{5, []record{}, []record{}})
	if len(got.Rows) != 1 {
		t.Fatal(got)
	}
	req(t, a, request{Op: "auto", Enabled: true})
	if err := receiveSync(t, a, b, false); err != nil {
		t.Fatal(err)
	}
	restarted, err := newEngine(t.TempDir(), "fresh")
	if err != nil || restarted.state.Auto {
		t.Fatal("new device defaults")
	}
	again, err := newEngine(filepath.Dir(a.file), "restored")
	if err != nil || !again.state.Auto || again.id != a.id {
		t.Fatal("restart")
	}
	req(t, a, request{Op: "forget", ID: b.id})
	if receiveSync(t, a, b, true) == nil {
		t.Fatal("forgotten peer allowed")
	}
}
func TestOfflineMergesAndConflicts(t *testing.T) {
	a, b, c := device(t, "one"), device(t, "two"), device(t, "third")
	origin := sample(t, false)
	view(t, a, origin)
	merge := func(dst, src *engine) {
		t.Helper()
		raw, _ := json.Marshal(src.state.Library)
		var other library
		json.Unmarshal(raw, &other)
		if err := dst.state.Library.merge(other); err != nil {
			t.Fatal(err)
		}
	}
	empty := document{5, []record{}, []record{}}
	merge(b, a)
	view(t, b, empty)
	merge(c, a)
	view(t, c, empty)
	left := sample(t, false)
	left.Rows[0]["note"] = json.RawMessage(`"note"`)
	view(t, a, left)
	right := sample(t, false)
	right.Rows[0]["source"] = json.RawMessage(`"B"`)
	view(t, b, right)
	merge(a, b)
	got := view(t, a, left)
	if string(got.Rows[0]["note"]) != `"note"` || string(got.Rows[0]["source"]) != `"B"` {
		t.Fatal(got)
	}
	other := sample(t, false)
	other.Rows[0]["source"] = json.RawMessage(`"C"`)
	view(t, c, other)
	merge(a, c)
	resp := req(t, a, request{Op: "view", Doc: &got})
	if len(resp.Conflicts) != 1 {
		t.Fatalf("expected concurrent field choices, got %+v", resp.Conflicts)
	}
	conflict := resp.Conflicts[0]
	req(t, a, request{Op: "resolve", ID: conflict.ID, Field: conflict.Field, Choice: conflict.Options[0]})
	view(t, a, empty)
	merge(a, c)
	if got, _ := a.state.Library.materialize(empty); len(got.Rows) != 0 {
		t.Fatal("offline device resurrected deletion")
	}
}
func TestAcquireAndIndependentCopies(t *testing.T) {
	a, b := device(t, "first"), device(t, "second")
	wish := sample(t, true)
	view(t, a, wish)
	raw, _ := json.Marshal(a.state.Library)
	json.Unmarshal(raw, &b.state.Library)
	empty := document{5, []record{}, []record{}}
	view(t, b, empty)
	copy := sample(t, false)
	copy.Rows[0]["targetPrice"] = json.RawMessage(`{"cents":18900,"currency":"HKD"}`)
	view(t, a, copy)
	wish.Wishes[0]["targetCents"] = json.RawMessage("16900")
	view(t, b, wish)
	if err := a.state.Library.merge(b.state.Library); err != nil {
		t.Fatal(err)
	}
	got, _ := a.state.Library.materialize(copy)
	if len(got.Wishes) > 0 || len(got.Rows) != 1 || string(got.Rows[0]["cents"]) != "1234" || got.Rows[0]["targetPrice"] == nil {
		t.Fatal(got)
	}
	var separate record
	data, _ := json.Marshal(got.Rows[0])
	json.Unmarshal(data, &separate)
	separate["id"] = json.RawMessage(`"00000000-0000-4000-8000-000000000778"`)
	got.Rows = append(got.Rows, separate)
	if len(view(t, a, got).Rows) != 2 {
		t.Fatal("collapsed separate copies")
	}
}

func TestCustomCardAndEditedShelfTimeReachPairedDevice(t *testing.T) {
	a, b := device(t, "sender"), device(t, "receiver")
	pair(t, a, b)
	doc := sample(t, false)
	doc.Version = 6
	row := doc.Rows[0]
	row["game"] = json.RawMessage(`"custom-00000000-0000-4000-8000-000000000015"`)
	row["custom"] = json.RawMessage(`{"name":"Personal edition","cover":"/9j/2Q=="}`)
	row["addedAt"] = json.RawMessage("12345")
	row["createdAt"] = json.RawMessage("888888888.25")
	view(t, a, doc)
	received := document{5, []record{}, []record{}}
	for _, stamp := range []string{"12345", "20000", "20000"} {
		row["addedAt"] = json.RawMessage(stamp)
		view(t, a, doc)
		if err := receiveSync(t, b, a, true); err != nil {
			t.Fatal(err)
		}
		received = view(t, b, received)
		if received.Version != 6 || len(received.Rows) != 1 || string(received.Rows[0]["addedAt"]) != stamp {
			t.Fatal("custom copy or shelf time changed during synchronization")
		}
		if canonical(row, "custom") != canonical(received.Rows[0], "custom") {
			t.Fatal("missing custom title or cover on paired device")
		}
		if canonical(row, "createdAt") != canonical(received.Rows[0], "createdAt") {
			t.Fatal("updating the shelf date changed the original creation time")
		}
	}
}

func TestCopyWearSurvivesLegacyEditsAndSyncsExplicitReset(t *testing.T) {
	a, b := device(t, "wear-sender"), device(t, "wear-receiver")
	pair(t, a, b)
	original := sample(t, false)
	newCopy := sample(t, false).Rows[0]
	newCopy["id"] = json.RawMessage(`"00000000-0000-4000-8000-000000000778"`)
	original.Rows = append(original.Rows, newCopy)
	saved := view(t, a, original)
	if saved.Rows[0]["wear"] != nil {
		t.Fatal("legacy copy should keep an implicit zero")
	}
	saved.Rows[0]["wear"] = json.RawMessage("72")
	view(t, a, saved)

	legacy := sample(t, false)
	legacy.Rows[0]["note"] = json.RawMessage(`"edited by an older app"`)
	legacy.Rows = append(legacy.Rows, newCopy)
	edited := view(t, a, legacy)
	if string(edited.Rows[0]["wear"]) != "72" || edited.Rows[1]["wear"] != nil {
		t.Fatal("a legacy edit changed the wear or affected a separate copy")
	}
	if err := receiveSync(t, b, a, true); err != nil {
		t.Fatal(err)
	}
	received := view(t, b, document{5, []record{}, []record{}})
	if len(received.Rows) != 2 || string(received.Rows[0]["wear"]) != "72" || received.Rows[1]["wear"] != nil {
		t.Fatal("wear did not sync to the same physical copy")
	}
	received.Rows[0]["wear"] = json.RawMessage("0")
	view(t, b, received)
	if err := receiveSync(t, a, b, true); err != nil {
		t.Fatal(err)
	}
	if got := view(t, a, edited); string(got.Rows[0]["wear"]) != "0" {
		t.Fatal("explicit reset did not sync")
	}
}
