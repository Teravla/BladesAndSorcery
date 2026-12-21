package main

import (
	"context"
	"encoding/json"
	"errors"
	"math"
	"strings"

	"github.com/heroiclabs/nakama-common/runtime"
)

const (
	profiles = "bas7_profiles"
	runs     = "bas7_runs"
	members  = "bas7_members"
	queues   = "bas7_queues"
	receipts = "bas7_receipts"
)

type membership struct {
	Run  string `json:"run"`
	Seen int64  `json:"seen"`
}
type queue struct {
	Run string `json:"run"`
}
type receipt struct {
	Item     string `json:"item"`
	Quantity int    `json:"quantity,omitempty"`
	Type     string `json:"type,omitempty"`
	Vendor   string `json:"vendor,omitempty"`
}

// Collect a command's conditional writes and wallet changes for one Nakama transaction.
type batch struct {
	ctx          context.Context
	nk           runtime.NakamaModule
	versions     map[runtime.StorageRead]string
	balances     map[string]int64
	killBalances map[string]map[string]int64
	writes       []*runtime.StorageWrite
	deletes      []*runtime.StorageDelete
	wallets      []*runtime.WalletUpdate
}

func newBatch(ctx context.Context, nk runtime.NakamaModule) *batch {
	return &batch{ctx: ctx, nk: nk, versions: map[runtime.StorageRead]string{}, balances: map[string]int64{}, killBalances: map[string]map[string]int64{}}
}

func (b *batch) read(collection, key, uid string, value any) (bool, error) {
	id := runtime.StorageRead{Collection: collection, Key: key, UserID: uid}
	objects, err := b.nk.StorageRead(b.ctx, []*runtime.StorageRead{&id})
	if err != nil {
		return false, err
	}
	if len(objects) == 0 {
		return false, nil
	}
	b.versions[id] = objects[0].Version
	return true, json.Unmarshal([]byte(objects[0].Value), value)
}

func (b *batch) put(collection, key, uid string, value any) error {
	data, err := json.Marshal(value)
	if err != nil {
		return err
	}
	version := b.versions[runtime.StorageRead{Collection: collection, Key: key, UserID: uid}]
	if version == "" {
		version = "*"
	}
	b.writes = append(b.writes, &runtime.StorageWrite{Collection: collection, Key: key, UserID: uid, Value: string(data), Version: version, PermissionRead: 0, PermissionWrite: 0})
	return nil
}

func (b *batch) remove(collection, key, uid string) {
	version := b.versions[runtime.StorageRead{Collection: collection, Key: key, UserID: uid}]
	if version != "" {
		b.deletes = append(b.deletes, &runtime.StorageDelete{Collection: collection, Key: key, UserID: uid, Version: version})
	}
}

func (b *batch) commit() error {
	if len(b.writes)+len(b.deletes)+len(b.wallets) == 0 {
		return nil
	}
	_, _, err := b.nk.MultiUpdate(b.ctx, nil, b.writes, b.deletes, b.wallets, true)
	return err
}

func (c *catalog) account(b *batch, uid string) (*account, error) {
	a := newAccount()
	_, err := b.read(profiles, "profile", uid, a)
	if err != nil {
		return nil, err
	}
	c.migrateGear(a)
	user, err := b.nk.AccountGetId(b.ctx, uid)
	if err != nil {
		return nil, err
	}
	var wallet map[string]int64
	if err = json.Unmarshal([]byte(user.Wallet), &wallet); err != nil {
		return nil, err
	}
	a.Wallet = wallet["gold"]
	b.balances[uid] = a.Wallet
	b.killBalances[uid] = map[string]int64{}
	if a.Kills == nil {
		a.Kills = map[string]int{}
	}
	for key, count := range wallet {
		if !strings.HasPrefix(key, "kills:") {
			continue
		}
		id := strings.TrimPrefix(key, "kills:")
		if id == "" || count < 0 || count > int64(math.MaxInt) {
			return nil, errors.New("invalid enemy kill wallet state")
		}
		a.Kills[id] = int(count)
		b.killBalances[uid][id] = count
	}
	for id, count := range a.Kills {
		if id == "" || count < 0 {
			return nil, errors.New("invalid enemy kill state")
		}
		if _, exists := b.killBalances[uid][id]; !exists && count != 0 {
			a.migratedKills = true
		}
	}
	return a, nil
}

func (b *batch) saveAccount(uid string, a *account, metadata map[string]any) error {
	original, ok := b.balances[uid]
	if !ok || a.Wallet < 0 {
		return errors.New("invalid wallet state")
	}
	changes := map[string]int64{}
	if delta := a.Wallet - original; delta != 0 {
		changes["gold"] = delta
	}
	for id, count := range a.Kills {
		if id == "" || count < 0 || int64(count) < b.killBalances[uid][id] {
			return errors.New("invalid enemy kill change")
		}
		if delta := int64(count) - b.killBalances[uid][id]; delta != 0 {
			changes["kills:"+id] = delta
		}
	}
	if len(changes) != 0 {
		b.wallets = append(b.wallets, &runtime.WalletUpdate{UserID: uid, Changeset: changes, Metadata: metadata})
	}
	// The RPC still exposes the values; the wallet is authoritative.
	return b.put(profiles, "profile", uid, struct {
		*account
		Wallet *int64          `json:"wallet,omitempty"`
		Kills  *map[string]int `json:"kills,omitempty"`
	}{account: a})
}

func (b *batch) saveRun(r *expedition) error {
	r.Revision++
	return b.put(runs, r.ID, "", r)
}

func (r *expedition) presence(b *batch, uid string, now int64, own membership) (bool, error) {
	if now-own.Seen >= 3000 {
		own.Seen = now
		if err := b.put(members, "current", uid, own); err != nil {
			return false, err
		}
	}
	changed := false
	for _, p := range r.Players {
		id := p.User
		online := id == uid
		if !online {
			var m membership
			if _, err := b.read(members, "current", id, &m); err != nil {
				return false, err
			}
			online = m.Run == r.ID && now-m.Seen < 30000
		}
		if r.Connected[id] != online {
			r.Connected[id] = online
			delete(r.EscapeVotes, id)
			changed = true
		}
	}
	return changed, nil
}
