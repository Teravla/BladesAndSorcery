package main

import (
	"context"
	"encoding/json"
	"reflect"
	"testing"
	"time"

	"github.com/heroiclabs/nakama-common/api"
	"github.com/heroiclabs/nakama-common/runtime"
)

type selectionFixture struct {
	runtime.NakamaModule
	objects map[string]string
}

func (f *selectionFixture) StorageRead(_ context.Context, reads []*runtime.StorageRead) ([]*api.StorageObject, error) {
	value, ok := f.objects[reads[0].Collection]
	if !ok {
		return nil, nil
	}
	return []*api.StorageObject{{Value: value, Version: "1"}}, nil
}

func TestBulkResourcePurchase(t *testing.T) {
	c, _, _ := fixture(t)
	m := c.items["IronIngot"]
	for _, quantity := range []int{1, 5, 10} {
		a := newAccount()
		a.Wallet = m.Price.Gold * int64(quantity)
		if !c.shop(a, m, command{Type: "buy", Vendor: m.vendor(), Quantity: quantity}) ||
			a.Inventory[m.ID] != quantity || a.Resources[m.ID] != quantity || a.Wallet != 0 {
			t.Fatalf("quantity %d: %+v", quantity, a)
		}
	}
	for _, quantity := range []int{-1, 2, 11} {
		a := newAccount()
		a.Wallet = 100000
		if c.shop(a, m, command{Type: "buy", Vendor: m.vendor(), Quantity: quantity}) || a.Wallet != 100000 || a.Inventory[m.ID] != 0 {
			t.Fatal("invalid quantity accepted", quantity)
		}
	}
	a := newAccount()
	a.Wallet = m.Price.Gold*5 - 1
	if c.shop(a, m, command{Type: "buy", Vendor: m.vendor(), Quantity: 5}) || a.Inventory[m.ID] != 0 {
		t.Fatal("insufficient funds accepted")
	}
	a.Wallet = 100000
	gear := c.items["ApprenticeRobe"]
	if c.shop(a, gear, command{Type: "buy", Vendor: gear.vendor(), Quantity: 5}) {
		t.Fatal("bulk equipment purchase accepted")
	}
}

func TestSharedMaterials(t *testing.T) {
	r := newRun("run", "dungeon_01", 0)
	r.Room = 4
	r.Players = []*fighter{{User: "a"}, {User: "b", Dead: true, DeathRoom: 2}, {User: "c"}}
	r.RunLoot = []rewardLoot{
		{Type: "Resource", ID: "ore", Room: 1},
		{Type: "Resource", ID: "gem", Room: 1},
		{Type: "Resource", ID: "ore", Room: 2},
		{Type: "Resource", ID: "gem", Room: 3},
		{Type: "Resource", ID: "ore", Room: 4},
	}
	want := []map[string]int{{"ore": 1, "gem": 1}, {"gem": 1}, {"ore": 2}}
	for i, player := range r.Players {
		got, err := r.materialsFor(player)
		if err != nil || !reflect.DeepEqual(got, want[i]) {
			t.Fatalf("%s: got %v, %v", player.User, got, err)
		}
	}
	r.SharedMaterials = false
	got, err := r.materialsFor(r.Players[1])
	if err != nil || !reflect.DeepEqual(got, map[string]int{"ore": 2, "gem": 1}) {
		t.Fatal("legacy expedition rewards changed", got, err)
	}
}

func TestSharedMaterialsSettlement(t *testing.T) {
	c, r, _ := fixture(t)
	r.leave("c")
	r.leave("d")
	r.Room = 2
	r.Phase, r.End = "ended", "extracted"
	r.RunLoot = []rewardLoot{
		{Type: "Resource", ID: "IronIngot", Room: 1},
		{Type: "Resource", ID: "IronIngot", Room: 2},
		{Type: "Resource", ID: "SlimeBall", Room: 2},
	}
	total := map[string]int{}
	for _, player := range r.Players {
		account := newAccount()
		if err := c.settle(r, player, account); err != nil {
			t.Fatal(err)
		}
		for id, count := range account.Inventory {
			total[id] += count
			if account.Resources[id] != count {
				t.Fatal("inventory and resource progress disagree")
			}
		}
		if c.settle(r, player, account) == nil {
			t.Fatal("duplicate settlement accepted")
		}
	}
	if !reflect.DeepEqual(total, map[string]int{"IronIngot": 2, "SlimeBall": 1}) {
		t.Fatal("shared loot was lost or duplicated", total)
	}
}

func TestAllReadyStartsAnyPartySize(t *testing.T) {
	for size := 1; size <= 4; size++ {
		c, r, a := fixture(t)
		for len(r.Players) > size {
			r.leave(r.Players[len(r.Players)-1].User)
		}

		for _, player := range r.Players {
			player.HP, player.Max = 100000, 100000
		}
		for i, player := range r.Players {
			if !r.act(c, player.User, a, command{Type: "ready"}) {
				t.Fatal("ready rejected", size, player.User)
			}
			if i < size-1 && r.Phase != "selection" {
				t.Fatal("started before all players were ready", size)
			}
		}
		if r.Phase != "combat" {
			t.Fatal("all-ready party did not start", size)
		}
	}
}

func TestDepartureStartsRemainingReadyParty(t *testing.T) {
	c, r, _ := fixture(t)
	r.leave("c")
	r.leave("d")
	r.Deadline = time.Now().Add(time.Minute).UnixMilli()
	r.Players[0].Ready = true
	r.Players[0].HP, r.Players[0].Max = 100000, 100000
	run, err := json.Marshal(r)
	if err != nil {
		t.Fatal(err)
	}
	f := &selectionFixture{objects: map[string]string{
		members: `{"run":"run"}`, runs: string(run),
	}}
	b := newBatch(context.Background(), f)
	if _, err := c.execute(b, "b", "b", command{Type: "leave", Run: "run"}); err != nil {
		t.Fatal(err)
	}
	if len(b.writes) != 1 || b.writes[0].Collection != runs || len(b.deletes) != 1 {
		t.Fatal("departure did not persist the remaining run")
	}
	var saved expedition
	if err := json.Unmarshal([]byte(b.writes[0].Value), &saved); err != nil || saved.Phase != "combat" || len(saved.Players) != 1 {
		t.Fatal("remaining ready player did not start", saved.Phase, err)
	}
}
