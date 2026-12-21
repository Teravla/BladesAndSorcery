package main

import (
	"context"
	"encoding/json"
	"testing"
	"time"
)

func TestHistoryPerPlayer(t *testing.T) {
	b := newBatch(context.Background(), nil)
	r := newRun("run", "dungeon_01", 0)
	r.Players = []*fighter{{User: "a", Dead: true, DeathRoom: 1}, {User: "b"}}
	r.End = "extracted"
	r.Room = 2
	r.Rewards = map[string]int64{"a": 0, "b": 30}
	r.RunLoot = []rewardLoot{
		{Type: "Resource", ID: "ore", Room: 1},
		{Type: "Resource", ID: "ore", Room: 2},
		{Type: "Gold", Room: 1, Value: 30},
	}
	for i, p := range r.Players {
		if err := b.recordGame(r, p, time.Unix(42, 0)); err != nil {
			t.Fatal(err)
		}
		w := b.writes[i]
		if w.UserID != p.User || w.Collection != "bas7_history" || w.Key != r.ID || w.Version != "*" || w.PermissionRead != 0 || w.PermissionWrite != 0 {
			t.Fatalf("unexpected history write: %+v", w)
		}
		var result struct {
			Gold      int64
			Resources map[string]int
			PartySize int
			EndedAt   string
		}
		if err := json.Unmarshal([]byte(w.Value), &result); err != nil {
			t.Fatal(err)
		}
		if result.Gold != r.Rewards[p.User] || len(result.Resources) != 1 || result.Resources["ore"] != 1 || result.PartySize != 2 || result.EndedAt != "1970-01-01T00:00:42Z" {
			t.Fatalf("unexpected history: %s", w.Value)
		}
	}
	if len(b.wallets) != 0 {
		t.Fatal("history must not credit the wallet")
	}
}
