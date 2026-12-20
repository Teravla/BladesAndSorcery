package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"fmt"

	"github.com/heroiclabs/nakama-common/runtime"
)

// One-time import for the local V3 database. The old tables remain read-only
// backups. The marker, profiles and opening balances commit together.

func migrateLegacy(ctx context.Context, db *sql.DB, nk runtime.NakamaModule) error {
	b := newBatch(ctx, nk)
	var marker map[string]bool
	found, err := b.read("bas7_migrations", "native_v1", "", &marker)
	if err != nil || found {
		return err
	}
	var legacy bool
	if err = db.QueryRowContext(ctx, "SELECT to_regclass('bas7_profiles') IS NOT NULL").Scan(&legacy); err != nil || !legacy {
		return err
	}
	rows, err := db.QueryContext(ctx, `
 SELECT 'bas7_profiles', 'profile', uid, data FROM bas7_profiles p JOIN users u ON u.id::text=p.uid
 UNION ALL SELECT 'bas7_receipts',receipt,uid,jsonb_build_object('item',item) FROM bas7_receipts p JOIN users u ON u.id::text=p.uid
 UNION ALL SELECT 'bas7_members','current',uid,jsonb_build_object('run',run,'seen',seen) FROM bas7_members p JOIN users u ON u.id::text=p.uid
 UNION ALL SELECT 'bas7_runs',id,'',state FROM bas7_runs
 UNION ALL SELECT 'bas7_queues',dungeon,'',jsonb_build_object('run',id) FROM
 (SELECT DISTINCT ON (dungeon) dungeon,id FROM bas7_runs WHERE open ORDER BY dungeon,deadline DESC) q`)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var collection, key, uid string
		var raw json.RawMessage
		if err = rows.Scan(&collection, &key, &uid, &raw); err != nil {
			return err
		}
		if collection == profiles {
			a := newAccount()
			if err = json.Unmarshal(raw, a); err != nil {
				return err
			}
			b.balances[uid] = 0
			err = b.saveAccount(uid, a, map[string]any{"type": "migration", "source": "bas7_profiles"})
		} else {
			err = b.put(collection, key, uid, raw)
		}
		if err != nil {
			return err
		}
	}
	if err = rows.Err(); err != nil {
		return err
	}
	if err = b.put("bas7_migrations", "native_v1", "", map[string]bool{"done": true}); err != nil {
		return err
	}
	if err = b.commit(); err != nil {
		return fmt.Errorf("native migration: %w", err)
	}
	return nil
}
