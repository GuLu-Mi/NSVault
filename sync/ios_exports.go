//go:build ios && cgo

package main

/*
#include <stdint.h>
#include <stdlib.h>
*/
import "C"

import (
	"encoding/json"
	"errors"
	"path/filepath"
	"sync"
	"sync/atomic"
	"unsafe"
)

var nextHandle atomic.Uint64

// Token values, never Go pointers, cross the C boundary.
var vaultSyncHandles sync.Map
var vaultWebHandles sync.Map

func cReply(result any, err error) *C.char {
	if err != nil {
		result = map[string]string{"error": err.Error()}
	}
	data, err := json.Marshal(result)
	if err != nil {
		return C.CString(`{"error":"encode"}`)
	}
	return C.CString(string(data))
}

func catchPanic(out **C.char) {
	if recover() != nil {
		*out = C.CString(`{"error":"native-panic"}`)
	}
}

//export VaultSyncStart
func VaultSyncStart(dir, name, optionsJSON *C.char) (out *C.char) {
	defer catchPanic(&out)
	var options struct{ Discovery bool }
	raw := C.GoString(optionsJSON)
	if raw != "" && (len(raw) > 1024 || json.Unmarshal([]byte(raw), &options) != nil) {
		return cReply(nil, errors.New("invalid-options"))
	}
	if options.Discovery {
		return cReply(nil, errors.New("unsupported-discovery"))
	}
	root := C.GoString(dir)
	if !filepath.IsAbs(root) {
		return cReply(nil, errors.New("invalid-directory"))
	}
	engine, err := newMobileEngine(root, C.GoString(name))
	if err != nil {
		return cReply(nil, err)
	}
	handle := nextHandle.Add(1)
	vaultSyncHandles.Store(handle, engine)
	return cReply(map[string]uint64{"handle": handle}, nil)
}

//export VaultSyncRequest
func VaultSyncRequest(handle C.uint64_t, requestJSON *C.char) (out *C.char) {
	defer catchPanic(&out)
	value, ok := vaultSyncHandles.Load(uint64(handle))
	if !ok {
		return cReply(nil, errors.New("invalid-handle"))
	}
	raw := C.GoString(requestJSON)
	var q request
	if len(raw) == 0 || len(raw) > maxPacket || json.Unmarshal([]byte(raw), &q) != nil {
		return cReply(nil, errors.New("invalid-request"))
	}
	if q.Op == "ping" {
		return cReply(map[string]bool{"pong": true}, nil)
	}
	if q.Op == "album" {
		if q.Media == nil {
			return cReply(nil, errMedia)
		}
		switch q.Media.Op {
		case "list", "path", "remove", "importPath":
		default:
			return cReply(nil, errMedia)
		}
	}
	return cReply(value.(*engine).requestResponse(q, nil), nil)
}

//export VaultSyncStop
func VaultSyncStop(handle C.uint64_t) (out *C.char) {
	defer catchPanic(&out)
	if value, ok := vaultSyncHandles.LoadAndDelete(uint64(handle)); ok {
		value.(*engine).stopMobile()
	}
	return cReply(struct{}{}, nil)
}

//export VaultWebStart
func VaultWebStart(bundleWebPath *C.char) (out *C.char) {
	defer catchPanic(&out)
	root := C.GoString(bundleWebPath)
	if !filepath.IsAbs(root) {
		return cReply(nil, errors.New("invalid-directory"))
	}
	server, err := startVaultWeb(root)
	if err != nil {
		return cReply(nil, err)
	}
	handle := nextHandle.Add(1)
	vaultWebHandles.Store(handle, server)
	return cReply(struct {
		Handle   uint64 `json:"handle"`
		Origin   string `json:"origin"`
		EntryURL string `json:"entryURL"`
	}{handle, server.origin, server.entryURL()}, nil)
}

//export VaultWebFile
func VaultWebFile(handle C.uint64_t, path *C.char) (out *C.char) {
	defer catchPanic(&out)
	value, ok := vaultWebHandles.Load(uint64(handle))
	file := C.GoString(path)
	if !ok || !filepath.IsAbs(file) {
		return cReply(nil, errors.New("invalid-display-file"))
	}
	url, err := value.(*vaultWeb).register(file)
	return cReply(map[string]string{"url": url}, err)
}

//export VaultWebStop
func VaultWebStop(handle C.uint64_t) (out *C.char) {
	defer catchPanic(&out)
	if value, ok := vaultWebHandles.LoadAndDelete(uint64(handle)); ok {
		value.(*vaultWeb).stop()
	}
	return cReply(struct{}{}, nil)
}

// VaultFree releases every returned string on the C side.
//
//export VaultFree
func VaultFree(value *C.char) {
	C.free(unsafe.Pointer(value))
}
