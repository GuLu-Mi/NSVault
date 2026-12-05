package main

import (
	"context"
	"encoding/json"
	"errors"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

type mobileEngine struct {
	lifecycle sync.Mutex
	staging   string
	closed    bool
	session   *foregroundSession
}

type foregroundSession struct {
	context context.Context
	cancel  context.CancelFunc
	done    chan struct{}
	work    sync.WaitGroup
}

func newMobileEngine(dir, name string) (*engine, error) {
	e, err := newEngine(dir, shortName(name))
	if err != nil {
		return nil, err
	}
	staging := filepath.Join(dir, "staging")
	if err := os.MkdirAll(staging, 0700); err != nil {
		return nil, err
	}
	staging, err = filepath.EvalSymlinks(staging)
	if err != nil {
		return nil, err
	}
	leftovers, err := os.ReadDir(staging)
	if err != nil {
		return nil, err
	}
	for _, file := range leftovers {
		if !file.IsDir() {
			_ = os.Remove(filepath.Join(staging, file.Name()))
		}
	}
	e.mobile = &mobileEngine{staging: staging}
	return e, nil
}

func (e *engine) setForeground(enabled, permanent bool) error {
	m := e.mobile
	m.lifecycle.Lock()
	defer m.lifecycle.Unlock()
	e.Lock()
	if enabled {
		defer e.Unlock()
		if m.closed {
			return errors.New("closed")
		}
		if m.session != nil {
			return nil
		}
		ctx, cancel := context.WithCancel(context.Background())
		m.session = &foregroundSession{context: ctx, cancel: cancel, done: make(chan struct{})}
		if err := e.listen(); err != nil {
			cancel()
			m.session = nil
			return err
		}
		e.lastAttempt = time.Time{}
		e.status = ""
		return nil
	}
	if permanent {
		m.closed = true
	}
	session := m.session
	if session == nil {
		e.Unlock()
		return nil
	}
	server := e.server
	session.cancel()
	m.session = nil
	e.server = nil
	e.port, e.pin, e.qr, e.inviteAddress = "", "", "", ""
	e.inviteUntil = time.Time{}
	e.manualQueued = false
	e.transfer = progress{}
	e.Unlock()
	_ = server.Close()
	<-session.done
	session.work.Wait()
	e.transports.Range(func(key, _ any) bool {
		if value, ok := e.transports.LoadAndDelete(key); ok {
			value.(*http.Transport).CloseIdleConnections()
		}
		return true
	})
	return nil
}

func (e *engine) stopMobile() { _ = e.setForeground(false, true) }

// Called with the engine locked. WaitGroup additions cannot race with sleep,
// which detaches the session under the same lock before joining outgoing work.
func (e *engine) networkWork() (context.Context, func()) {
	if e.mobile == nil {
		return context.Background(), func() {}
	}
	session := e.mobile.session
	session.work.Add(1)
	return session.context, session.work.Done
}

func (e *engine) active(now time.Time) bool {
	if e.mobile != nil {
		return e.mobile.session != nil
	}
	return now.Sub(e.live) <= 15*time.Second
}

func (e *engine) updateAddress(q request) error {
	p, paired := e.state.Peers[q.ID]
	if !paired {
		return errors.New("not-paired")
	}
	addr := strings.TrimSpace(q.Address)
	if !strings.Contains(addr, ":") {
		addr = net.JoinHostPort(addr, "47381")
	}
	host, _, _ := net.SplitHostPort(addr)
	if net.ParseIP(host).To4() == nil || !endpoint(addr) {
		return errors.New("address")
	}
	ctx, done := e.networkWork()
	defer done()
	data, _ := json.Marshal(packet{Version: 1, Digest: e.digest(), Port: e.port})
	e.Unlock()
	_, _, err := e.sendWithContext(ctx, addr, "/v1/check", p.ID, data)
	e.Lock()
	if err != nil {
		return err
	}
	if ctx.Err() != nil {
		return errors.New("paused")
	}
	p, paired = e.state.Peers[p.ID]
	if !paired {
		return errors.New("not-paired")
	}
	updated := p
	updated.Address = addr
	e.state.Peers[p.ID] = updated
	if err := e.save(); err != nil {
		e.state.Peers[p.ID] = p
		return err
	}
	return nil
}
