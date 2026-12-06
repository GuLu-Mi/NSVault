package main

import (
	"encoding/json"
	"errors"
	"math"
	"reflect"
	"regexp"
	"sort"
	"strings"
)

type record map[string]json.RawMessage
type document struct {
	Version int      `json:"version"`
	Rows    []record `json:"rows"`
	Wishes  []record `json:"wishes"`
}
type clock map[string]uint64
type value struct {
	Data   string
	Clock  clock
	Author string
}
type observed map[string]map[string]clock
type fields map[string][]value
type library map[string]fields
type snapshot map[string]map[string]string

var uuid = regexp.MustCompile(`(?i)^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$`)

func canonical(r record, keys ...string) string {
	x := map[string]any{}
	for _, k := range keys {
		if v := r[k]; len(v) > 0 && string(v) != "null" && string(v) != `""` && !(k == "paidUnrecorded" && string(v) == "false") {
			var decoded any
			if json.Unmarshal(v, &decoded) == nil {
				if n, ok := decoded.(float64); ok && (k == "addedAt" || k == "createdAt") {
					decoded = math.Round(n*1000) / 1000
				}
				x[k] = decoded
			}
		}
	}
	b, _ := json.Marshal(x)
	return string(b)
}
func rows(d document) (snapshot, error) {
	s := snapshot{}
	for i, list := range [][]record{d.Rows, d.Wishes} {
		for _, r := range list {
			var id string
			if json.Unmarshal(r["id"], &id) != nil || !uuid.MatchString(id) {
				return nil, errors.New("invalid-library")
			}
			id = strings.ToUpper(id)
			if s[id] != nil {
				return nil, errors.New("invalid-library")
			}
			kind := "copy"
			if i == 1 {
				kind = "wish"
			}
			f := map[string]string{"kind": kind, "game": canonical(r, "game", "gen"), "market": canonical(r, "region", "catalogMarket"), "targetPrice": canonical(r, "targetPrice")}
			if kind == "copy" {
				f["copyPrice"] = canonical(r, "cents", "currency", "paidUnrecorded")
				if created := canonical(r, "createdAt"); created != "{}" {
					f["createdAt"] = created
				}
				if raw, ok := r["wear"]; ok && string(raw) != "null" {
					var wear int
					if json.Unmarshal(raw, &wear) == nil && wear >= 0 && wear <= 100 {
						f["wear"] = canonical(r, "wear")
					}
				}
			} else {
				f["wishPrice"] = canonical(r, "currency", "targetCents")
			}
			for _, key := range []string{"printedCode", "physicalEdition", "addedAt", "source", "note", "acquired"} {
				f[key] = canonical(r, key)
			}
			if r["custom"] != nil {
				f["custom"] = canonical(r, "custom")
			}
			s[id] = f
		}
	}
	return s, nil
}
func dominates(a, b clock) bool {
	for k, n := range b {
		if a[k] < n {
			return false
		}
	}
	return true
}
func combine(a []value, b value) []value {
	for _, v := range a {
		if dominates(v.Clock, b.Clock) {
			return a
		}
	}
	out := []value{}
	for _, v := range a {
		if !dominates(b.Clock, v.Clock) {
			out = append(out, v)
		}
	}
	out = append(out, b)
	sort.Slice(out, func(i, j int) bool { return out[i].Author < out[j].Author })
	return out
}
func known(vs []value) clock {
	c := clock{}
	for _, v := range vs {
		for id, n := range v.Clock {
			if c[id] < n {
				c[id] = n
			}
		}
	}
	return c
}
func (l library) observed() observed {
	result := observed{}
	for id, f := range l {
		result[id] = map[string]clock{}
		for key, vs := range f {
			result[id][key] = known(vs)
		}
	}
	return result
}
func (l library) localField(id, key, data, device string, seen observed) {
	if seen[id] == nil {
		seen[id] = map[string]clock{}
	}
	c := clock{}
	for k, n := range seen[id][key] {
		c[k] = n
	}
	for _, v := range l[id][key] {
		if v.Clock[device] > c[device] {
			c[device] = v.Clock[device]
		}
	}
	c[device]++
	l[id][key] = combine(l[id][key], value{data, c, device})
	seen[id][key] = c
}
func writeField(f fields, k, data, device string) {
	c := clock{}
	for _, v := range f[k] {
		for id, n := range v.Clock {
			if c[id] < n {
				c[id] = n
			}
		}
	}
	c[device]++
	f[k] = []value{{data, c, device}}
}
func chosen(vs []value) string {
	if len(vs) == 0 {
		return ""
	}
	for _, v := range vs {
		if v.Data == "deleted" {
			return "deleted"
		}
	}
	for _, v := range vs {
		if v.Data == "copy" {
			return "copy"
		}
	}
	return vs[len(vs)-1].Data
}
func (l library) edit(before, after snapshot, id string, seen observed) {
	for k := range before {
		if before[k]["kind"] == "wish" && after[k]["kind"] != "wish" {
			old := before[k]
			for other, fields := range l {
				if other != k && before[other] == nil && chosen(fields["kind"]) == "wish" && chosen(fields["game"]) == old["game"] && chosen(fields["market"]) == old["market"] && strings.EqualFold(chosen(fields["physicalEdition"]), old["physicalEdition"]) {
					writeField(fields, "kind", "deleted", id)
				}
			}
		}
		if after[k] == nil && l[k] != nil {
			l.localField(k, "kind", "deleted", id, seen)
		}
	}
	for k, r := range after {
		f := l[k]
		if f == nil {
			f = fields{}
			l[k] = f
		}
		for field, data := range r {
			if before[k][field] != data && chosen(f[field]) != data {
				l.localField(k, field, data, id, seen)
			}
		}
	}
}
func (l library) merge(other library) error {
	for id, f := range other {
		if !uuid.MatchString(id) || len(f) > 16 {
			return errors.New("invalid-library")
		}
		if l[id] == nil {
			l[id] = fields{}
		}
		for k, vs := range f {
			if k == "storageLocation" || k == "pcb" {
				continue
			} // Ignore retired fields from an earlier preview.
			for _, v := range vs {
				if v.Clock[v.Author] == 0 || len(v.Clock) > 128 || len(v.Data) > 1024*1024 {
					return errors.New("invalid-library")
				}
				l[id][k] = combine(l[id][k], v)
			}
		}
	}
	return nil
}

type conflict struct {
	ID, Field, Game string
	Options         []string
}

func (l library) materialize(order document) (document, []conflict) {
	d := document{5, []record{}, []record{}}
	ids := []string{}
	seen := map[string]bool{}
	for _, list := range [][]record{order.Rows, order.Wishes} {
		for _, r := range list {
			var id string
			json.Unmarshal(r["id"], &id)
			id = strings.ToUpper(id)
			if !seen[id] {
				seen[id] = true
				ids = append(ids, id)
			}
		}
	}
	extra := []string{}
	for id := range l {
		if !seen[id] {
			extra = append(extra, id)
		}
	}
	sort.Strings(extra)
	ids = append(ids, extra...)
	conflicts := []conflict{}
	// Independent copies may intentionally have identical game, edition and region.
	// Equivalent wishlist entries are represented once, consistently on every peer.
	wishIDs := map[string]int{}
	for _, id := range ids {
		f := l[id]
		kind := chosen(f["kind"])
		if kind != "copy" && kind != "wish" {
			continue
		}
		r := record{}
		r["id"], _ = json.Marshal(id)
		var identity struct{ Game string }
		json.Unmarshal([]byte(chosen(f["game"])), &identity)
		game := identity.Game
		for k, vs := range f {
			if k == "kind" || k == "pcb" || (k == "copyPrice" || k == "wear") && kind != "copy" || k == "wishPrice" && kind != "wish" {
				continue
			}
			opts := []string{}
			for _, v := range vs {
				found := false
				for _, s := range opts {
					if s == v.Data {
						found = true
					}
				}
				if !found {
					opts = append(opts, v.Data)
				}
			}
			if len(opts) > 1 {
				conflicts = append(conflicts, conflict{id, k, game, opts})
			}
			var part record
			json.Unmarshal([]byte(chosen(vs)), &part)
			for key, val := range part {
				r[key] = val
			}
		}
		if r["custom"] != nil {
			d.Version = 6
		}
		if kind == "copy" {
			for _, k := range []string{"acquired", "source", "note"} {
				if r[k] == nil {
					r[k] = json.RawMessage(`""`)
				}
			}
			d.Rows = append(d.Rows, r)
		} else {
			var edition string
			json.Unmarshal(r["physicalEdition"], &edition)
			key := canonical(r, "game", "gen", "region", "catalogMarket") + strings.ToLower(strings.Join(strings.Fields(edition), " "))
			if idx, ok := wishIDs[key]; ok {
				if string(r["id"]) < string(d.Wishes[idx]["id"]) {
					d.Wishes[idx] = r
				}
				continue
			}
			wishIDs[key] = len(d.Wishes)
			d.Wishes = append(d.Wishes, r)
		}
	}
	return d, conflicts
}
func same(a, b any) bool { return reflect.DeepEqual(a, b) }
