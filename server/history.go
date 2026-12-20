package main

import (
	"context"
	"encoding/json"
	"time"

	"github.com/heroiclabs/nakama-common/runtime"
)

const history = "bas7_history"

// One create-only object per player and completed expedition.
func (b *batch) recordGame(r *expedition, p *fighter, ended time.Time) error {
	materials := map[string]int{}
	for _, drop := range r.RunLoot {
		if drop.Type == "Resource" && (!p.Dead || drop.Room <= p.DeathRoom) {
			materials[drop.ID]++
		}
	}
	return b.put(history, r.ID, p.User, map[string]any{
		"runId": r.ID, "endedAt": ended.UTC().Format(time.RFC3339Nano),
		"dungeon": r.Dungeon, "endReason": r.End, "room": r.Room,
		"partySize": len(r.Players), "hero": p.Hero, "dead": p.Dead,
		"deathRoom": p.DeathRoom, "kills": p.Kills, "gold": r.Rewards[p.User],
		"resources": materials,
	})
}

// Import only recorded results. Never settle an expedition a second time.
func backfillHistory(ctx context.Context, nk runtime.NakamaModule) error {
	b := newBatch(ctx, nk)
	var marker map[string]bool
	if done, err := b.read("bas7_migrations", "history_v1", "", &marker); err != nil || done {
		return err
	}
	cursor := ""
	for {
		objects, next, err := nk.StorageList(ctx, "", "", runs, 100, cursor)
		if err != nil {
			return err
		}
		for _, obj := range objects {
			var r expedition
			if err = json.Unmarshal([]byte(obj.Value), &r); err != nil {
				return err
			}
			if r.Phase != "ended" || len(r.Rewards) == 0 {
				continue
			}
			ids := make([]string, 0, len(r.Rewards))
			for id := range r.Rewards {
				ids = append(ids, id)
			}
			users, err := nk.UsersGetId(ctx, ids, nil)
			if err != nil {
				return err
			}
			for _, u := range users {
				p := r.player(u.Id)
				if p == nil {
					continue
				}
				var existing json.RawMessage
				found, err := b.read(history, r.ID, u.Id, &existing)
				if err != nil {
					return err
				}
				if !found {
					if err = b.recordGame(&r, p, obj.UpdateTime.AsTime()); err != nil {
						return err
					}
				}
			}
		}
		if next == "" {
			break
		}
		if err = b.commit(); err != nil {
			return err
		}
		b = newBatch(ctx, nk)
		cursor = next
	}
	if err := b.put("bas7_migrations", "history_v1", "", map[string]bool{"done": true}); err != nil {
		return err
	}
	return b.commit()
}
