package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"mime"
	"os"
	"path/filepath"
	"runtime"
	"sort"
	"strings"
	"time"
)

const chunkSize = 256 << 10

var errMedia = errors.New("invalid-media")

type mediaItem struct {
	Game, Hash, Name, Mime, Author string
	Size, Date                     int64
	Version                        uint64
	Deleted                        bool
}

func (i mediaItem) key() string { return i.Game + ":" + i.Hash }
func (i mediaItem) newer(other mediaItem) bool {
	return i.Version > other.Version || i.Version == other.Version && i.Author > other.Author
}
func hashKey(s string) bool {
	if len(s) != 64 || strings.ToLower(s) != s {
		return false
	}
	_, err := hex.DecodeString(s)
	return err == nil
}
func (i mediaItem) valid() bool {
	return hashKey(i.Game) && hashKey(i.Hash) && i.Version > 0 && len(i.Author) == 52 && i.Size > 0 && i.Name != "" && len(i.Name) <= 512 && len(i.Mime) <= 128 && (strings.HasPrefix(i.Mime, "image/") || strings.HasPrefix(i.Mime, "video/"))
}

type mediaMessage struct {
	Op                string      `json:",omitempty"`
	Item              *mediaItem  `json:",omitempty"`
	Items             []mediaItem `json:",omitempty"`
	Game, Token, Path string      `json:",omitempty"`
	Offset            int64
	Data              []byte `json:",omitempty"`
}
type progress struct {
	Name, Peer  string
	Done, Total int64
}
type albumStore struct {
	cachedDigest string
	dir          string
	items        map[string]mediaItem
	revision     uint64
}

func (a *albumStore) path(file string) string { return filepath.Join(a.dir, file) }
func (e *engine) openAlbum(dir string) error {
	a := &e.album
	a.dir = filepath.Join(dir, "media")
	a.items = map[string]mediaItem{}
	if err := os.MkdirAll(a.dir, 0700); err != nil {
		return err
	}
	data, err := os.ReadFile(a.path("index.json"))
	if err == nil {
		if err = json.Unmarshal(data, &a.items); err != nil {
			return err
		}
		if a.items == nil {
			return errMedia
		}
		for key, i := range a.items {
			if !i.valid() || key != i.key() {
				return errMedia
			}
		}
	} else if !os.IsNotExist(err) {
		return err
	}
	// Local imports cannot survive a lost file-picker session. Paired transfers
	// use .part files and resume independently.
	for _, pattern := range []string{"stage-*", "import-*"} {
		paths, _ := filepath.Glob(a.path(pattern))
		for _, path := range paths {
			os.Remove(path)
		}
	}
	if runtime.GOOS == "darwin" && filepath.Base(dir) == "Sync" {
		return e.migrateMac(filepath.Join(filepath.Dir(dir), "Albums"))
	}
	return nil
}
func (e *engine) migrateMac(root string) error {
	marker := e.album.path("mac-imported")
	if _, err := os.Stat(marker); err == nil {
		return nil
	}
	if _, err := os.Stat(root); os.IsNotExist(err) {
		return nil
	}
	err := filepath.WalkDir(root, func(path string, d os.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() {
			if strings.HasPrefix(d.Name(), ".") {
				return filepath.SkipDir
			}
			return nil
		}
		rel, err := filepath.Rel(root, path)
		if err != nil {
			return err
		}
		parts := strings.Split(rel, string(filepath.Separator))
		if len(parts) != 3 || !hashKey(parts[0]) || !d.Type().IsRegular() {
			return nil
		}
		m := mime.TypeByExtension(filepath.Ext(path))
		if !strings.HasPrefix(m, "image/") && !strings.HasPrefix(m, "video/") {
			return nil
		}
		info, err := d.Info()
		if err != nil {
			return err
		}
		f, err := os.Open(path)
		if err != nil {
			return err
		}
		defer f.Close()
		_, err = e.importOriginal(mediaItem{Game: parts[0], Name: d.Name(), Mime: m, Date: info.ModTime().UnixMilli()}, f, true)
		return err
	})
	if err != nil {
		return err
	}
	return os.WriteFile(marker, []byte("1"), 0600)
}
func (a *albumStore) put(i mediaItem) error {
	if !i.valid() {
		return errMedia
	}
	key := i.key()
	old, exists := a.items[key]
	if !i.newer(old) {
		return nil
	}
	a.items[key] = i
	tmp := a.path("index.tmp")
	err := func() error {
		f, err := os.OpenFile(tmp, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0600)
		if err != nil {
			return err
		}
		err = json.NewEncoder(f).Encode(a.items)
		if err == nil {
			err = f.Sync()
		}
		closeErr := f.Close()
		if err != nil {
			return err
		}
		if closeErr != nil {
			return closeErr
		}
		return os.Rename(tmp, a.path("index.json"))
	}()
	if err != nil {
		if exists {
			a.items[key] = old
		} else {
			delete(a.items, key)
		}
		return err
	}
	a.revision++
	a.cachedDigest = ""
	if i.Deleted {
		for _, other := range a.items {
			if !other.Deleted && other.Hash == i.Hash {
				return nil
			}
		}
		os.Remove(a.path(i.Hash))
	}
	return nil
}
func (a *albumStore) digest() string {
	if a.cachedDigest == "" {
		data, _ := json.Marshal(a.items)
		a.cachedDigest = fingerprint(data)
	}
	return a.cachedDigest
}
func (a *albumStore) list(game string) []mediaItem {
	result := []mediaItem{}
	for _, i := range a.items {
		if game == "" || game == i.Game && !i.Deleted {
			result = append(result, i)
		}
	}
	sort.Slice(result, func(x, y int) bool { return result[x].key() < result[y].key() })
	return result
}
func (e *engine) importOriginal(i mediaItem, r io.Reader, migrating bool) (*mediaMessage, error) {
	f, err := os.CreateTemp(e.album.dir, "import-*")
	if err != nil {
		return nil, err
	}
	defer os.Remove(f.Name())
	h := sha256.New()
	size, err := io.Copy(io.MultiWriter(f, h), r)
	closeErr := f.Close()
	if err != nil {
		return nil, err
	}
	if closeErr != nil {
		return nil, closeErr
	}
	return e.adoptOriginal(i, f.Name(), hex.EncodeToString(h.Sum(nil)), size, migrating)
}
func (e *engine) adoptOriginal(i mediaItem, path, hash string, size int64, migrating bool) (*mediaMessage, error) {
	var err error
	i.Hash = hash
	i.Size = size
	old := e.album.items[i.key()]
	if old.Version != 0 && (migrating || !old.Deleted) {
		return &mediaMessage{Item: &old}, nil
	}
	i.Version = old.Version + 1
	i.Author = e.id
	i.Deleted = false
	if !i.valid() {
		return nil, errMedia
	}
	if _, err = os.Stat(e.album.path(i.Hash)); os.IsNotExist(err) {
		err = os.Rename(path, e.album.path(i.Hash))
	}
	if err != nil {
		return nil, err
	}
	return &mediaMessage{Item: &i}, e.album.put(i)
}
func appendPart(path string, offset int64, data []byte) (int64, error) {
	f, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0600)
	if err != nil {
		return 0, err
	}
	s, err := f.Stat()
	if err != nil {
		f.Close()
		return 0, err
	}
	actual := s.Size()
	if actual == offset {
		var n int
		n, err = f.Write(data)
		actual += int64(n)
	}
	closeErr := f.Close()
	if err != nil {
		return actual, err
	}
	return actual, closeErr
}

// Only this subset is available over the paired-device connection.
func (e *engine) mediaRequest(m *mediaMessage, peer string) (*mediaMessage, error) {
	if m == nil {
		return nil, errMedia
	}
	a := &e.album
	if m.Op == "list" {
		return &mediaMessage{Items: a.list("")}, nil
	}
	if m.Item == nil || !m.Item.valid() {
		return nil, errMedia
	}
	i := *m.Item
	blob := a.path(i.Hash)
	part := blob + ".part"
	info, err := os.Stat(blob)
	ready := err == nil && info.Size() == i.Size
	if err != nil && !os.IsNotExist(err) {
		return nil, err
	}
	mark := func(n int64) {
		if peer != "" {
			e.transfer = progress{i.Name, peer, n, i.Size}
			e.progressAt = time.Now()
		}
	}
	switch m.Op {
	case "probe":
		if ready {
			return &mediaMessage{Offset: i.Size}, nil
		}
		st, err := os.Stat(part)
		if os.IsNotExist(err) {
			return &mediaMessage{}, nil
		}
		if err != nil {
			return nil, err
		}
		return &mediaMessage{Offset: st.Size()}, nil
	case "read":
		if !ready || i.Deleted || m.Offset < 0 || m.Offset >= i.Size {
			return nil, errMedia
		}
		f, err := os.Open(blob)
		if err != nil {
			return nil, err
		}
		defer f.Close()
		n := i.Size - m.Offset
		if n > chunkSize {
			n = chunkSize
		}
		buf := make([]byte, n)
		if _, err = f.ReadAt(buf, m.Offset); err != nil {
			return nil, err
		}
		mark(m.Offset + n)
		return &mediaMessage{Offset: m.Offset + n, Data: buf}, nil
	case "write":
		if ready {
			return &mediaMessage{Offset: i.Size}, nil
		}
		if i.Deleted || len(m.Data) == 0 || len(m.Data) > chunkSize || m.Offset < 0 || m.Offset > i.Size-int64(len(m.Data)) {
			return nil, errMedia
		}
		n, err := appendPart(part, m.Offset, m.Data)
		if err == nil {
			mark(n)
		}
		return &mediaMessage{Offset: n}, err
	case "commit":
		if !i.newer(a.items[i.key()]) {
			return &mediaMessage{}, nil
		}
		if !i.Deleted && !ready {
			f, err := os.Open(part)
			if err != nil {
				return nil, err
			}
			h := sha256.New()
			n, err := io.Copy(h, f)
			f.Close()
			if err != nil {
				return nil, err
			}
			if n != i.Size || hex.EncodeToString(h.Sum(nil)) != i.Hash {
				os.Remove(part)
				return nil, errMedia
			}
			if err = os.Rename(part, blob); err != nil {
				return nil, err
			}
		}
		return &mediaMessage{}, a.put(i)
	}
	return nil, errMedia
}
func (e *engine) localMedia(q request) (*mediaMessage, error) {
	m := q.Media
	if m == nil {
		return nil, errMedia
	}
	a := &e.album
	switch m.Op {
	case "list":
		if !hashKey(m.Game) {
			return nil, errMedia
		}
		return &mediaMessage{Items: a.list(m.Game)}, nil
	case "stage", "finish", "cancel":
		if !hashKey(m.Token) {
			return nil, errMedia
		}
		path := a.path("stage-" + m.Token)
		if m.Op == "cancel" {
			os.Remove(path)
			return &mediaMessage{}, nil
		}
		if m.Op == "stage" {
			if len(m.Data) == 0 || len(m.Data) > chunkSize || m.Offset < 0 {
				return nil, errMedia
			}
			n, err := appendPart(path, m.Offset, m.Data)
			return &mediaMessage{Offset: n}, err
		}
		if m.Item == nil {
			return nil, errMedia
		}
		f, err := os.Open(path)
		if err != nil {
			return nil, err
		}
		st, err := f.Stat()
		if err != nil || st.Size() != m.Item.Size {
			f.Close()
			return nil, errMedia
		}
		hash := sha256.New()
		size, err := io.Copy(hash, f)
		f.Close()
		if err != nil {
			return nil, err
		}
		reply, err := e.adoptOriginal(*m.Item, path, hex.EncodeToString(hash.Sum(nil)), size, false)
		if err == nil {
			os.Remove(path)
		}
		return reply, err
	case "importPath":
		if m.Item == nil {
			return nil, errMedia
		}
		path := q.Path
		if e.mobile != nil {
			var err error
			path, err = insideFile(e.mobile.staging, path)
			if err != nil {
				return nil, errMedia
			}
			info, err := os.Stat(path)
			if err != nil || !info.Mode().IsRegular() {
				return nil, errMedia
			}
		} else if runtime.GOOS != "darwin" {
			return nil, errMedia
		}
		f, err := os.Open(path)
		if err != nil {
			return nil, err
		}
		defer f.Close()
		return e.importOriginal(*m.Item, f, false)
	case "remove", "read", "path":
		if m.Item == nil {
			return nil, errMedia
		}
		i, ok := a.items[m.Item.key()]
		if !ok || i.Deleted {
			return nil, errMedia
		}
		if m.Op == "remove" {
			i.Version++
			i.Author = e.id
			i.Deleted = true
			return &mediaMessage{}, a.put(i)
		}
		if m.Op == "path" {
			return &mediaMessage{Path: a.path(i.Hash)}, nil
		}
		return e.mediaRequest(&mediaMessage{Op: "read", Item: &i, Offset: m.Offset}, "")
	}
	return nil, errMedia
}
func (e *engine) exchangeAlbum(ctx context.Context, p peer, addr string, manual bool) error {
	remote := func(m *mediaMessage) (*mediaMessage, error) {
		e.Lock()
		_, paired := e.state.Peers[p.ID]
		allowed := paired && (manual || e.state.Auto) && ctx.Err() == nil && e.active(time.Now())
		port := e.port
		e.Unlock()
		if !allowed {
			return nil, errors.New("inactive")
		}
		b, err := json.Marshal(packet{Version: 1, Port: port, Media: m})
		if err != nil {
			return nil, err
		}
		out, _, err := e.sendWithContext(ctx, addr, "/v1/album", p.ID, b)
		if err != nil {
			return nil, err
		}
		if out.Media == nil {
			return nil, errMedia
		}
		return out.Media, nil
	}
	local := func(m *mediaMessage) (*mediaMessage, error) {
		e.Lock()
		defer e.Unlock()
		if ctx.Err() != nil {
			return nil, errors.New("inactive")
		}
		return e.mediaRequest(m, p.Name)
	}
	them, err := remote(&mediaMessage{Op: "list"})
	if err != nil {
		return err
	}
	ours, _ := local(&mediaMessage{Op: "list"})
	type endpointFn func(*mediaMessage) (*mediaMessage, error)
	copyItem := func(i mediaItem, src, dst endpointFn) error {
		if !i.Deleted {
			pos, err := dst(&mediaMessage{Op: "probe", Item: &i})
			if err != nil {
				return err
			}
			offset := pos.Offset
			if offset < 0 || offset > i.Size {
				return errMedia
			}
			for offset < i.Size {
				chunk, err := src(&mediaMessage{Op: "read", Item: &i, Offset: offset})
				if err != nil {
					return err
				}
				ack, err := dst(&mediaMessage{Op: "write", Item: &i, Offset: offset, Data: chunk.Data})
				if err != nil {
					return err
				}
				if ack.Offset <= offset || ack.Offset > i.Size {
					return errMedia
				}
				offset = ack.Offset
			}
		}
		_, err := dst(&mediaMessage{Op: "commit", Item: &i})
		return err
	}
	others := map[string]mediaItem{}
	for _, i := range them.Items {
		if !i.valid() {
			return errMedia
		}
		others[i.key()] = i
	}
	for _, i := range ours.Items {
		other := others[i.key()]
		delete(others, i.key())
		if i.newer(other) {
			err = copyItem(i, local, remote)
		} else if other.newer(i) {
			err = copyItem(other, remote, local)
		}
		if err != nil {
			return err
		}
	}
	for _, i := range others {
		if err = copyItem(i, remote, local); err != nil {
			return err
		}
	}
	return nil
}
