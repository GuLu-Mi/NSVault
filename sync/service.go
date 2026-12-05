package main

import (
	"bufio"
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/base32"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	qrcode "github.com/skip2/go-qrcode"
	"io"
	"math/big"
	"net"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

type peer struct {
	ID, Name, Address string
	Last              int64
}
type disk struct {
	Key      []byte
	Auto     bool
	Peers    map[string]peer
	Library  library
	Seen     snapshot
	Observed observed
}
type engine struct {
	mobile            *mobileEngine
	album             albumStore
	transfer          progress
	progressAt        time.Time
	cachedDigest      string
	revision          uint64
	qr, inviteAddress string
	sync.Mutex
	file, name, id, port           string
	state                          disk
	pending                        observed
	cert                           tls.Certificate
	server                         *http.Server
	live, inviteUntil, lastAttempt time.Time

	pin          string
	discovered   map[string]string
	manualQueued bool
	transports   sync.Map
	busy         bool
	status       string
	attempts     int
}

func fingerprint(cert []byte) string {
	hash := sha256.Sum256(cert)
	return base32.StdEncoding.WithPadding(base32.NoPadding).EncodeToString(hash[:])
}
func (e *engine) save() error {
	b, err := json.Marshal(e.state)
	if err != nil {
		return err
	}
	tmp, err := os.CreateTemp(filepath.Dir(e.file), ".sync-*")
	if err != nil {
		return err
	}
	name := tmp.Name()
	defer os.Remove(name)
	if _, err = tmp.Write(b); err == nil {
		err = tmp.Sync()
	}
	closeErr := tmp.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(name, e.file)
}
func newEngine(dir, name string) (*engine, error) {
	if err := os.MkdirAll(dir, 0700); err != nil {
		return nil, err
	}
	e := &engine{file: filepath.Join(dir, "sync-v1.json"), name: name, discovered: map[string]string{}}
	data, err := os.ReadFile(e.file)
	if err == nil {
		if err = json.Unmarshal(data, &e.state); err != nil {
			return nil, err
		}
	} else if !os.IsNotExist(err) {
		return nil, err
	} else {
		_, key, err := ed25519.GenerateKey(rand.Reader)
		if err != nil {
			return nil, err
		}
		e.state = disk{Key: key, Peers: map[string]peer{}, Library: library{}, Seen: snapshot{}}
		if err = e.save(); err != nil {
			return nil, err
		}
	}
	if len(e.state.Key) != ed25519.PrivateKeySize || e.state.Peers == nil || e.state.Library == nil {
		return nil, errors.New("invalid-state")
	}
	if e.state.Observed == nil {
		e.state.Observed = e.state.Library.observed()
	}
	// Earlier 0.4 previews tracked the storage location as a separate register.
	for id, fields := range e.state.Library {
		delete(fields, "storageLocation")
		delete(e.state.Seen[id], "storageLocation")
		delete(e.state.Observed[id], "storageLocation")
	}
	key := ed25519.PrivateKey(e.state.Key)
	template := &x509.Certificate{SerialNumber: big.NewInt(1), Subject: pkix.Name{CommonName: "NS Vault"}, NotBefore: time.Unix(0, 0), NotAfter: time.Date(2099, 1, 1, 0, 0, 0, 0, time.UTC), KeyUsage: x509.KeyUsageDigitalSignature}
	der, err := x509.CreateCertificate(rand.Reader, template, template, key.Public(), key)
	if err != nil {
		return nil, err
	}
	e.cert = tls.Certificate{Certificate: [][]byte{der}, PrivateKey: key}
	e.id = fingerprint(der)
	if err := e.openAlbum(dir); err != nil {
		return nil, err
	}
	return e, nil
}
func private(ip net.IP) bool {
	return ip != nil && (ip.IsPrivate() || ip.IsLoopback() || ip.IsLinkLocalUnicast())
}
func endpoint(addr string) bool {
	h, p, err := net.SplitHostPort(addr)
	n, _ := strconv.Atoi(p)
	return err == nil && private(net.ParseIP(h)) && n > 0 && n <= 65535
}
func (e *engine) listen() error {
	if e.server != nil {
		return nil
	}
	ln, err := net.Listen("tcp4", ":47381")
	if err != nil {
		ln, err = net.Listen("tcp4", ":0")
	}
	if err != nil {
		return err
	}
	e.port = strconv.Itoa(ln.Addr().(*net.TCPAddr).Port)
	e.server = &http.Server{Handler: http.HandlerFunc(e.receive), ReadTimeout: 12 * time.Second, WriteTimeout: 3 * time.Minute, IdleTimeout: 5 * time.Second, MaxHeaderBytes: 4096}
	conf := &tls.Config{Certificates: []tls.Certificate{e.cert}, MinVersion: tls.VersionTLS13, ClientAuth: tls.RequireAnyClientCert}
	server := e.server
	listener := tls.NewListener(ln, conf)
	if e.mobile == nil {
		go server.Serve(listener)
		go e.discover()
	} else {
		session := e.mobile.session
		server.BaseContext = func(net.Listener) context.Context { return session.context }
		go func() {
			defer close(session.done)
			_ = server.Serve(listener)
		}()
	}
	return nil
}

type packet struct {
	AlbumDigest     string            `json:",omitempty"`
	AlbumVersion    int               `json:",omitempty"`
	Media           *mediaMessage     `json:",omitempty"`
	Index           map[string]string `json:",omitempty"`
	Digest          string
	Manual          bool
	Version         int
	Name, Port, Pin string
	Records         library
}

const maxPacket = 24 << 20

func (e *engine) receive(w http.ResponseWriter, r *http.Request) {
	host, _, _ := net.SplitHostPort(r.RemoteAddr)
	if !private(net.ParseIP(host)) || r.Method != "POST" || r.TLS == nil || len(r.TLS.PeerCertificates) != 1 {
		http.Error(w, "denied", 403)
		return
	}
	id := fingerprint(r.TLS.PeerCertificates[0].Raw)
	e.Lock()
	defer e.Unlock()
	now := time.Now()
	eligible := func() bool {
		_, paired := e.state.Peers[id]
		if r.Context().Err() != nil || !e.active(now) || id == e.id {
			http.Error(w, "inactive", 409)
			return false
		}
		switch r.URL.Path {
		case "/v1/pair":
			if now.After(e.inviteUntil) || e.pin == "" || e.attempts >= 6 {
				http.Error(w, "expired", 403)
				return false
			}
		case "/v1/sync", "/v1/check", "/v1/album":
			if !paired {
				http.Error(w, "unpaired", 403)
				return false
			}

		default:
			http.NotFound(w, r)
			return false
		}
		return true
	}
	if !eligible() {
		return
	}
	limit := int64(maxPacket)
	if r.URL.Path == "/v1/album" {
		limit = 2 * chunkSize
	} else if r.URL.Path != "/v1/sync" {
		limit = 1024
	}
	var msg packet
	e.Unlock()
	readErr := json.NewDecoder(http.MaxBytesReader(w, r.Body, limit)).Decode(&msg)
	e.Lock()
	now = time.Now()
	if !eligible() {
		return
	}
	p := e.state.Peers[id]
	if readErr != nil || msg.Version != 1 {
		http.Error(w, "invalid", 400)
		return
	}
	addr := net.JoinHostPort(host, msg.Port)
	if !endpoint(addr) {
		http.Error(w, "address", 400)
		return
	}
	if r.URL.Path == "/v1/pair" {
		e.attempts++
		if subtle.ConstantTimeCompare([]byte(e.pin), []byte(msg.Pin)) != 1 {
			http.Error(w, "code", 403)
			return
		}
		e.pin = ""
		e.inviteUntil = time.Time{}
		e.state.Peers[id] = peer{id, shortName(msg.Name), addr, 0}
		if err := e.save(); err != nil {
			delete(e.state.Peers, id)
			http.Error(w, "storage", 500)
			return
		}
		json.NewEncoder(w).Encode(packet{Version: 1, Name: e.name, Port: e.port})
		return
	}
	if r.URL.Path == "/v1/album" {
		reply, err := e.mediaRequest(msg.Media, p.Name)
		if err != nil {
			http.Error(w, "media", 400)
			return
		}
		json.NewEncoder(w).Encode(packet{Version: 1, Media: reply})
		return
	}
	if r.URL.Path == "/v1/check" {
		digest := e.digest()
		if digest == msg.Digest {
			e.contact(p, addr, msg.Manual)
			e.status = ""
		}
		result := packet{Version: 1, Digest: digest, AlbumVersion: 1, AlbumDigest: e.album.digest()}
		if digest != msg.Digest {
			result.Index = e.state.Library.index()
		}
		json.NewEncoder(w).Encode(result)
		return
	}
	if err := e.accept(msg.Records, p, addr); err != nil {
		http.Error(w, "storage", 500)
		return
	}
	e.status = ""
	json.NewEncoder(w).Encode(packet{Version: 1, Records: e.state.Library.delta(msg.Index)})
}
func shortName(s string) string {
	v := []rune(strings.TrimSpace(s))
	if len(v) > 48 {
		v = v[:48]
	}
	return string(v)
}
func (e *engine) changed() { e.cachedDigest = ""; e.revision++ }
func (e *engine) digest() string {
	if e.cachedDigest == "" {
		b, _ := json.Marshal(e.state.Library)
		e.cachedDigest = fingerprint(b)
	}
	return e.cachedDigest
}
func (l library) index() map[string]string {
	result := make(map[string]string, len(l))
	for id, f := range l {
		b, _ := json.Marshal(f)
		result[id] = fingerprint(b)
	}
	return result
}
func (l library) delta(other map[string]string) library {
	result := library{}
	for id, hash := range l.index() {
		if other[id] != hash {
			result[id] = l[id]
		}
	}
	return result
}
func (e *engine) contact(p peer, addr string, manual bool) {
	if !manual && time.Now().Unix()-p.Last < 300 && p.Address == addr {
		return
	}
	p.Last = time.Now().Unix()
	p.Address = addr
	e.state.Peers[p.ID] = p
	if err := e.save(); err != nil {
		e.status = "storage"
	}
}
func (e *engine) accept(l library, p peer, addr string) error {
	raw, _ := json.Marshal(e.state.Library)
	merged := library{}
	if err := json.Unmarshal(raw, &merged); err != nil {
		return err
	}
	if err := merged.merge(l); err != nil {
		return err
	}
	old := e.state.Library
	previous := e.state.Peers[p.ID]
	p.Last = time.Now().Unix()
	p.Address = addr
	if !same(old, merged) {
		e.changed()
	}
	e.state.Library = merged
	e.state.Peers[p.ID] = p
	if err := e.save(); err != nil {
		e.state.Library = old
		e.state.Peers[p.ID] = previous
		return err
	}
	return nil
}

var errPeerIdentity = errors.New("identity")

func (e *engine) send(addr, path, pinID string, b []byte) (packet, string, error) {
	return e.sendWithContext(context.Background(), addr, path, pinID, b)
}

func (e *engine) sendWithContext(ctx context.Context, addr, path, pinID string, b []byte) (packet, string, error) {
	var reply packet
	if ctx.Err() != nil {
		return reply, "", errors.New("paused")
	}
	if !endpoint(addr) {
		return reply, "", errors.New("address")
	}
	// The invitation contains a certificate fingerprint. Subsequent connections pin the full certificate.
	conf := &tls.Config{MinVersion: tls.VersionTLS13, Certificates: []tls.Certificate{e.cert}, InsecureSkipVerify: true, VerifyConnection: func(c tls.ConnectionState) error {
		if len(c.PeerCertificates) != 1 {
			return errPeerIdentity
		}
		remote := fingerprint(c.PeerCertificates[0].Raw)
		if len(pinID) < 10 || !strings.HasPrefix(remote, pinID) || remote == e.id {
			return errPeerIdentity
		}
		return nil
	}}
	tr := &http.Transport{TLSClientConfig: conf, DialContext: (&net.Dialer{Timeout: 5 * time.Second}).DialContext, TLSHandshakeTimeout: 5 * time.Second, IdleConnTimeout: 15 * time.Second, MaxIdleConnsPerHost: 2}
	if len(pinID) == 52 {
		// The immutable pinned identity is shared across all chunks for this peer.
		cached, _ := e.transports.LoadOrStore(pinID, tr)
		tr = cached.(*http.Transport)
	} else {
		defer tr.CloseIdleConnections()
	}
	timeout := 8 * time.Second
	if path == "/v1/album" {
		timeout = 3 * time.Minute
	}
	client := http.Client{Timeout: timeout, Transport: tr, CheckRedirect: func(r *http.Request, v []*http.Request) error { return http.ErrUseLastResponse }}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, "https://"+addr+path, bytes.NewReader(b))
	if err != nil {
		return reply, "", err
	}
	req.Header.Set("Content-Type", "application/json")
	res, err := client.Do(req)
	if err != nil {
		if ctx.Err() != nil {
			return reply, "", errors.New("paused")
		}
		if errors.Is(err, errPeerIdentity) && e.mobile != nil {
			return reply, "", errPeerIdentity
		}
		return reply, "", errors.New("offline")
	}
	defer res.Body.Close()
	if res.StatusCode == 409 {
		return reply, "", errors.New("waiting")
	}
	if res.StatusCode != 200 {
		if e.mobile != nil && path == "/v1/pair" && res.StatusCode == http.StatusForbidden {
			data, _ := io.ReadAll(io.LimitReader(res.Body, 32))
			if code := strings.TrimSpace(string(data)); code == "expired" || code == "code" {
				return reply, "", errors.New(code)
			}
		}
		return reply, "", errors.New("refused")
	}
	err = json.NewDecoder(io.LimitReader(res.Body, maxPacket+1)).Decode(&reply)
	if err == nil && reply.Version != 1 {
		err = errors.New("invalid")
	}
	return reply, fingerprint(res.TLS.PeerCertificates[0].Raw), err
}
func (e *engine) syncAll(manual bool) {
	e.Lock()
	if e.mobile != nil && e.mobile.session == nil {
		e.Unlock()
		return
	}
	if e.busy && manual {
		e.manualQueued = true
	}
	if e.busy || !manual && (!e.state.Auto || time.Since(e.lastAttempt) < 12*time.Second) {
		e.Unlock()
		return
	}
	e.busy = true
	ctx, done := e.networkWork()
	defer done()
	e.lastAttempt = time.Now()
	peers := make([]peer, 0, len(e.state.Peers))
	for _, p := range e.state.Peers {
		peers = append(peers, p)
	}
	e.Unlock()
	status := ""
	// A later peer may contribute items an earlier peer has never seen.
	type stamp struct{ library, album uint64 }
	synced := map[string]stamp{}
	total := len(peers)
	for idx := 0; idx < len(peers); idx++ {
		p := peers[idx]
		e.Lock()
		if previous, ok := synced[p.ID]; idx >= total && ok && previous == (stamp{e.revision, e.album.revision}) {
			e.Unlock()
			continue
		}
		if _, ok := e.state.Peers[p.ID]; !ok || (!e.state.Auto && !manual) || ctx.Err() != nil || !e.active(time.Now()) {
			e.Unlock()
			continue
		}
		addr := e.discovered[p.ID]
		if addr == "" {
			addr = p.Address
		}
		digest := e.digest()
		b, _ := json.Marshal(packet{Version: 1, Digest: digest, Port: e.port, Manual: manual})
		e.Unlock()
		reply, _, err := e.sendWithContext(ctx, addr, "/v1/check", p.ID, b)
		e.Lock()
		allowed := func() bool {
			_, paired := e.state.Peers[p.ID]
			return paired && (e.state.Auto || manual) && ctx.Err() == nil && e.active(time.Now())
		}
		albumVersion := reply.AlbumVersion
		albumMatches := reply.AlbumDigest == e.album.digest()
		if err == nil && allowed() {
			if reply.Digest == digest && e.digest() == digest {
				e.contact(p, addr, manual)
			} else {
				b, _ = json.Marshal(packet{Version: 1, Index: e.state.Library.index(), Records: e.state.Library.delta(reply.Index), Port: e.port, Manual: manual})
				e.Unlock()
				reply, _, err = e.sendWithContext(ctx, addr, "/v1/sync", p.ID, b)
				e.Lock()
				if err == nil && allowed() {
					err = e.accept(reply.Records, p, addr)
				}
			}
		}
		e.Unlock()
		if err == nil && albumVersion == 1 && !albumMatches {
			err = e.exchangeAlbum(ctx, p, addr, manual)
		}
		if err == nil && albumVersion != 1 {
			err = errors.New("old-peer")
		}
		if err != nil {
			status = err.Error()
		} else if idx < total {
			e.Lock()
			synced[p.ID] = stamp{e.revision, e.album.revision}
			e.Unlock()
			if idx+1 < total {
				peers = append(peers, p)
			}
		}
	}
	e.Lock()
	e.busy = false
	if e.manualQueued {
		e.manualQueued = false
		go e.syncAll(true)
	}
	e.status = status
	e.Unlock()
}
func (e *engine) addresses() []string {
	var out []string
	as, _ := net.InterfaceAddrs()
	for _, a := range as {
		ip, _, _ := net.ParseCIDR(a.String())
		if ip.To4() != nil && !ip.IsLoopback() && private(ip) {
			out = append(out, net.JoinHostPort(ip.String(), e.port))
		}
	}
	return out
}
func (e *engine) discover() {
	// Peers advertise only their public identity and listener port, never their pairing PIN or records.
	group := &net.UDPAddr{IP: net.IPv4(239, 255, 78, 83), Port: 47382}
	conn, err := net.ListenMulticastUDP("udp4", nil, group)
	if err == nil {
		go func() {
			defer conn.Close()
			buf := make([]byte, 180)
			for {
				n, addr, err := conn.ReadFromUDP(buf)
				if err != nil {
					return
				}
				parts := strings.Fields(string(buf[:n]))
				if len(parts) != 3 || parts[0] != "NSV1" || len(parts[1]) != 52 {
					continue
				}
				endpointAddr := net.JoinHostPort(addr.IP.String(), parts[2])
				if !endpoint(endpointAddr) {
					continue
				}
				e.Lock()
				if len(e.discovered) < 128 || e.discovered[parts[1]] != "" {
					e.discovered[parts[1]] = endpointAddr
				}
				e.Unlock()
			}
		}()
	}
	for {
		e.Lock()
		live := time.Since(e.live) < 15*time.Second && (len(e.state.Peers) > 0 || time.Now().Before(e.inviteUntil))
		port := e.port
		e.Unlock()
		if live {
			if out, err := net.DialUDP("udp4", nil, group); err == nil {
				fmt.Fprintf(out, "NSV1 %s %s", e.id, port)
				out.Close()
			}
		}
		time.Sleep(3 * time.Second)
	}
}

type request struct {
	Media                                         *mediaMessage
	Path                                          string
	Op, Address, Code, ID, Field, Choice, LocalIP string
	Enabled                                       bool
	Doc                                           *document
}
type response struct {
	Media                           *mediaMessage `json:",omitempty"`
	Transfer                        *progress     `json:",omitempty"`
	AlbumRevision                   uint64
	Revision                        uint64
	Error                           string `json:"error,omitempty"`
	Auto                            bool   `json:"auto"`
	Peers                           []peer `json:"peers"`
	Code, Address, Status, Port, QR string
	Busy                            bool
	Doc                             *document  `json:"doc,omitempty"`
	Conflicts                       []conflict `json:"conflicts,omitempty"`
}

func (e *engine) run(q request) (out response, err error) {
	if e.mobile != nil && (q.Op == "wake" || q.Op == "sleep") {
		if err = e.setForeground(q.Op == "wake", false); err != nil {
			return
		}
		q.Op = "status"
	}
	e.Lock()
	defer e.Unlock()
	now := time.Now()
	if e.mobile != nil {
		if e.mobile.closed {
			return out, errors.New("closed")
		}
		switch q.Op {
		case "invite", "pair", "manual", "updateAddress", "nearby":
			if e.mobile.session == nil {
				return out, errors.New("foreground-required")
			}
		}
	}
	e.live = now
	switch q.Op {
	case "album":
		out.Media, err = e.localMedia(q)
		return
	case "sleep":
		e.live = time.Time{}
		return
	case "view", "ack":
		if q.Doc == nil {
			return out, errors.New("invalid-library")
		}
		s, err := rows(*q.Doc)
		if err != nil {
			return out, err
		}
		if !same(s, e.state.Seen) || q.Op == "ack" && e.pending != nil && !same(e.pending, e.state.Observed) {
			old := e.state.Seen
			if q.Op == "view" {
				e.state.Library.edit(old, s, e.id, e.state.Observed)
				e.changed()
			}
			if q.Op == "ack" && e.pending != nil {
				e.state.Observed = e.pending
				e.pending = nil
			}
			e.state.Seen = s
			if err = e.save(); err != nil {
				e.state.Seen = old
				return out, err
			}
		}
	case "auto":
		e.state.Auto = q.Enabled
		if err = e.save(); err != nil {
			return
		}
	case "forget":
		delete(e.state.Peers, q.ID)
		if transport, ok := e.transports.LoadAndDelete(q.ID); ok {
			transport.(*http.Transport).CloseIdleConnections()
		}
		if err = e.save(); err != nil {
			return
		}
	case "resolve":
		if f := e.state.Library[q.ID]; f != nil {
			for _, v := range f[q.Field] {
				if v.Data == q.Choice {
					writeField(f, q.Field, v.Data, e.id)
					e.changed()
					err = e.save()
					break
				}
			}
		}
	case "invite", "pair", "manual", "status", "nearby":
	case "updateAddress":
		if e.mobile == nil {
			return out, errors.New("invalid")
		}
		if err := e.updateAddress(q); err != nil {
			return out, err
		}
	default:
		return out, errors.New("invalid")
	}
	if e.mobile == nil && (len(e.state.Peers) > 0 || q.Op == "invite" || q.Op == "pair" || q.Op == "nearby") {
		if err = e.listen(); err != nil {
			return
		}
	}
	switch q.Op {
	case "invite":
		n, err := rand.Int(rand.Reader, big.NewInt(1000000))
		if err != nil {
			return out, err
		}
		e.pin = fmt.Sprintf("%06d", n)
		e.attempts = 0
		e.inviteUntil = now.Add(3 * time.Minute)
		addresses := e.addresses()
		if private(net.ParseIP(q.LocalIP)) {
			addresses = append([]string{net.JoinHostPort(q.LocalIP, e.port)}, addresses...)
		}
		e.inviteAddress = strings.Join(addresses, " / ")
		values := url.Values{"code": {e.id[:10] + "-" + e.pin}}
		if len(addresses) > 0 {
			values.Set("address", addresses[0])
		}
		png, err := qrcode.Encode("nsvault://sync/pair?"+values.Encode(), qrcode.Medium, 240)
		if err != nil {
			return out, err
		}
		e.qr = base64.StdEncoding.EncodeToString(png)
	case "pair":
		code := strings.ToUpper(strings.NewReplacer("-", "", " ", "").Replace(q.Code))
		if len(code) != 16 {
			return out, errors.New("code")
		}
		addr := strings.TrimSpace(q.Address)
		if addr == "" {
			for id, heard := range e.discovered {
				if strings.HasPrefix(id, code[:10]) {
					addr = heard
					break
				}
			}
		}
		if addr == "" {
			return out, errors.New("address")
		}
		if !strings.Contains(addr, ":") {
			addr = net.JoinHostPort(addr, "47381")
		}
		data, _ := json.Marshal(packet{Version: 1, Pin: code[10:], Name: e.name, Port: e.port})
		ctx, done := e.networkWork()
		defer done()
		e.Unlock()
		reply, id, fail := e.sendWithContext(ctx, addr, "/v1/pair", code[:10], data)
		e.Lock()
		if fail != nil {
			return out, fail
		}
		if ctx.Err() != nil {
			return out, errors.New("paused")
		}
		e.state.Peers[id] = peer{id, shortName(reply.Name), addr, 0}
		if err = e.save(); err != nil {
			return
		}
	case "manual":

		e.status = ""
		go e.syncAll(true)
	case "view", "status":
		if e.active(now) && e.state.Auto && len(e.state.Peers) > 0 {
			go e.syncAll(false)
		}
	}
	if q.Op == "view" {
		d, c := e.state.Library.materialize(*q.Doc)
		out.Conflicts = c
		a, _ := rows(d)
		if !same(a, e.state.Seen) {
			out.Doc = &d
			e.pending = e.state.Library.observed()
		}
	}
	out.AlbumRevision = e.album.revision
	// The bar tracks bytes for one file. Verification and the rest of the
	// sync round can continue after its final chunk. The idle timeout is
	// only for an interrupted transfer that never delivered that chunk.
	if e.transfer.Done < e.transfer.Total && time.Since(e.progressAt) < 10*time.Second {
		v := e.transfer
		out.Transfer = &v
	}
	out.Revision = e.revision
	out.Port = e.port
	out.Auto = e.state.Auto
	out.Busy = e.busy
	out.Status = e.status
	out.Peers = []peer{}
	for _, p := range e.state.Peers {
		out.Peers = append(out.Peers, p)
	}
	sort.Slice(out.Peers, func(i, j int) bool { return out.Peers[i].ID < out.Peers[j].ID })
	if now.Before(e.inviteUntil) {
		out.Code = e.id[:10] + "-" + e.pin
		out.Address = e.inviteAddress
		out.QR = e.qr
	}
	return
}

func (e *engine) requestResponse(q request, err error) response {
	var out response
	if err == nil {
		out, err = e.run(q)
	}
	if err != nil {
		out.Error = err.Error()
	}
	return out
}

func main() {
	if len(os.Args) != 3 {
		return
	}
	e, err := newEngine(os.Args[1], os.Args[2])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	scanner := bufio.NewScanner(os.Stdin)
	scanner.Buffer(make([]byte, 8192), maxPacket)
	enc := json.NewEncoder(os.Stdout)
	for scanner.Scan() {
		var q request
		err := json.Unmarshal(scanner.Bytes(), &q)
		if enc.Encode(e.requestResponse(q, err)) != nil {
			return
		}
	}
}
