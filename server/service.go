package main

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/heroiclabs/nakama-common/api"
	"github.com/heroiclabs/nakama-common/runtime"
)

const protocol = "bas7-v3.1"

type command struct {
	Display     string `json:"displayName"`
	Version     string `json:"version"`
	Type        string `json:"type"`
	Dungeon     string `json:"dungeon"`
	Run         string `json:"runId"`
	Revision    int    `json:"revision"`
	Hero        string `json:"hero"`
	Target      string `json:"target"`
	Item        string `json:"item"`
	Vendor      string `json:"vendor"`
	Transaction string `json:"transaction"`
}

func parse(payload string) (command, error) {
	var cmd command
	d := json.NewDecoder(strings.NewReader(payload))
	d.DisallowUnknownFields()
	if len(payload) > 2048 || d.Decode(&cmd) != nil || d.Decode(new(any)) != io.EOF || cmd.Type == "" {
		return cmd, runtime.NewError("Commande invalide.", 3)
	}
	if cmd.Version != protocol {
		return cmd, upgrade()
	}
	return cmd, nil
}

func upgrade() error { return runtime.NewError("Mettez à jour le client Blades & Sorcery.", 9) }

func deny[T any](_ context.Context, _ runtime.Logger, _ *sql.DB, _ runtime.NakamaModule, _ *T) (*T, error) {
	return nil, runtime.NewError("Écriture client interdite.", 7)
}

func registerGame(ctx context.Context, db *sql.DB, i runtime.Initializer) error {
	c, err := loadCatalog("/models")
	if err != nil {
		return err
	}
	for _, ddl := range []string{
		`CREATE TABLE IF NOT EXISTS bas7_profiles(uid TEXT PRIMARY KEY, data JSONB NOT NULL)`,
		`CREATE TABLE IF NOT EXISTS bas7_runs(id TEXT PRIMARY KEY,dungeon TEXT NOT NULL,deadline BIGINT NOT NULL,open BOOLEAN NOT NULL,state JSONB NOT NULL)`,
		`CREATE INDEX IF NOT EXISTS bas7_queue ON bas7_runs(dungeon,deadline) WHERE open`,
		`CREATE TABLE IF NOT EXISTS bas7_members(uid TEXT PRIMARY KEY,run TEXT NOT NULL REFERENCES bas7_runs(id),seen BIGINT NOT NULL)`,
		`CREATE INDEX IF NOT EXISTS bas7_party ON bas7_members(run)`,
		`CREATE TABLE IF NOT EXISTS bas7_receipts(uid TEXT,receipt TEXT,item TEXT NOT NULL,PRIMARY KEY(uid,receipt))`,
	} {
		if _, err = db.ExecContext(ctx, ddl); err != nil {
			return err
		}
	}
	if err = i.RegisterBeforeWriteStorageObjects(deny[api.WriteStorageObjectsRequest]); err != nil {
		return err
	}
	if err = i.RegisterBeforeDeleteStorageObjects(deny[api.DeleteStorageObjectsRequest]); err != nil {
		return err
	}
	if err = i.RegisterBeforeAuthenticateEmail(func(_ context.Context, _ runtime.Logger, _ *sql.DB, _ runtime.NakamaModule, in *api.AuthenticateEmailRequest) (*api.AuthenticateEmailRequest, error) {
		if in.GetAccount().GetVars()["bas7"] != protocol {
			return nil, upgrade()
		}
		return in, nil
	}); err != nil {
		return err
	}
	if err = i.RegisterBeforeAuthenticate(func(_ context.Context, _ runtime.Logger, _ *sql.DB, _ runtime.NakamaModule, in *api.AuthenticateRequest) (*api.AuthenticateRequest, error) {
		if in.GetAccount().GetVars()["bas7"] != protocol {
			return nil, upgrade()
		}
		return in, nil
	}); err != nil {
		return err
	}
	if err = i.RegisterBeforeAuthenticateSteam(func(_ context.Context, _ runtime.Logger, _ *sql.DB, _ runtime.NakamaModule, in *api.AuthenticateSteamRequest) (*api.AuthenticateSteamRequest, error) {
		if in.GetCreate() == nil || in.GetCreate().Value || in.GetAccount().GetVars()["bas7"] != protocol {
			return nil, runtime.NewError("Associez Steam au compte Nakama existant.", 9)
		}
		return in, nil
	}); err != nil {
		return err
	}
	return i.RegisterRpc("bas7", c.rpc)
}

type response struct {
	Profile   *account    `json:"profile,omitempty"`
	State     *expedition `json:"state,omitempty"`
	Active    string      `json:"activeRun,omitempty"`
	Remaining int64       `json:"selectionRemainingMs"`
	Error     string      `json:"error,omitempty"`
}

func (c *catalog) rpc(ctx context.Context, l runtime.Logger, db *sql.DB, _ runtime.NakamaModule, payload string) (string, error) {
	uid, _ := ctx.Value(runtime.RUNTIME_CTX_USER_ID).(string)
	name, _ := ctx.Value(runtime.RUNTIME_CTX_USERNAME).(string)
	if uid == "" {
		return "", runtime.NewError("Session requise.", 16)
	}
	cmd, err := parse(payload)
	if err != nil {
		return "", err
	}
	tx, err := db.BeginTx(ctx, nil)
	if err == nil {
		defer tx.Rollback()
		var res response
		res, err = c.execute(ctx, tx, uid, name, cmd)
		if err == nil {
			var b []byte
			b, err = json.Marshal(res)
			if err == nil {
				err = tx.Commit()
				if err == nil {
					return string(b), nil
				}
			}
		}
	}
	l.Error("bas7 transaction: %v", err)
	return "", runtime.NewError("Service indisponible. Réessayez.", 14)
}

func readAccount(ctx context.Context, tx *sql.Tx, uid string) (*account, error) {
	a := newAccount()
	if _, err := tx.ExecContext(ctx, `INSERT INTO bas7_profiles VALUES($1,'{}') ON CONFLICT DO NOTHING`, uid); err != nil {
		return nil, err
	}
	var raw []byte
	if err := tx.QueryRowContext(ctx, `SELECT data FROM bas7_profiles WHERE uid=$1 FOR UPDATE`, uid).Scan(&raw); err != nil {
		return nil, err
	}
	return a, json.Unmarshal(raw, a)
}

func saveAccount(ctx context.Context, tx *sql.Tx, uid string, a *account) error {
	data, err := json.Marshal(a)
	if err != nil {
		return err
	}
	_, err = tx.ExecContext(ctx, `UPDATE bas7_profiles SET data=$2 WHERE uid=$1`, uid, string(data))
	return err
}

func (c *catalog) trade(ctx context.Context, tx *sql.Tx, uid string, cmd command) (response, error) {
	a, err := readAccount(ctx, tx, uid)
	out := response{Profile: a}
	if err != nil {
		return out, err
	}
	if cmd.Type == "buy" {
		if _, err := hex.DecodeString(cmd.Transaction); len(cmd.Transaction) != 32 || err != nil {
			return response{Error: "Identifiant d’achat invalide."}, nil
		}
		var old string
		err = tx.QueryRowContext(ctx, `SELECT item FROM bas7_receipts WHERE uid=$1 AND receipt=$2`, uid, cmd.Transaction).Scan(&old)
		if err == nil {
			if old != cmd.Item || c.items[old].vendor() != cmd.Vendor {
				out.Error = "Reçu incohérent."
			}
			return out, nil
		}
		if !errors.Is(err, sql.ErrNoRows) {
			return out, err
		}
	}
	if !a.shop(c.items[cmd.Item], cmd) {
		out.Error = "Achat ou équipement refusé. Vérifiez le solde, les matériaux et l’inventaire."
		return out, nil
	}
	if cmd.Type == "buy" {
		if _, err = tx.ExecContext(ctx, `INSERT INTO bas7_receipts VALUES($1,$2,$3)`, uid, cmd.Transaction, cmd.Item); err != nil {
			return out, err
		}
	}
	return out, saveAccount(ctx, tx, uid, a)
}

func saveRun(ctx context.Context, tx *sql.Tx, r *expedition) error {
	r.Revision++
	data, err := json.Marshal(r)
	if err != nil {
		return err
	}
	_, err = tx.ExecContext(ctx, `INSERT INTO bas7_runs VALUES($1,$2,$3,$4,$5) ON CONFLICT(id) DO UPDATE SET open=excluded.open,state=excluded.state`, r.ID, r.Dungeon, r.Deadline, r.Phase == "selection" && len(r.Players) < 4 && len(r.Players) > 0, string(data))
	return err
}

func (c *catalog) join(ctx context.Context, tx *sql.Tx, uid, name string, cmd command, now int64) (response, error) {
	// Serialize queue allocation for this dungeon, including the first empty slot.
	if _, err := tx.ExecContext(ctx, `SELECT pg_advisory_xact_lock(73,hashtext($1))`, cmd.Dungeon); err != nil {
		return response{}, err
	}
	var r expedition
	var raw []byte
	err := tx.QueryRowContext(ctx, `SELECT state FROM bas7_runs WHERE dungeon=$1 AND open AND deadline>$2 ORDER BY deadline LIMIT 1 FOR UPDATE`, cmd.Dungeon, now).Scan(&raw)
	if errors.Is(err, sql.ErrNoRows) {
		id := make([]byte, 16)
		rand.Read(id)
		r = *newRun(hex.EncodeToString(id), cmd.Dungeon, now)
	} else if err != nil {
		return response{}, err
	} else if err = json.Unmarshal(raw, &r); err != nil {
		return response{}, err
	}
	a, err := readAccount(ctx, tx, uid)
	if err != nil {
		return response{}, err
	}
	if a.Display != "" {
		name = a.Display
	}
	if !r.join(c, uid, name, a) {
		return response{Error: "Donjon verrouillé ou salon complet."}, nil
	}
	if err = saveRun(ctx, tx, &r); err != nil {
		return response{}, err
	}
	_, err = tx.ExecContext(ctx, `INSERT INTO bas7_members VALUES($1,$2,$3) ON CONFLICT(uid) DO UPDATE SET run=excluded.run,seen=excluded.seen`, uid, r.ID, now)
	return response{State: &r, Profile: a, Remaining: r.Deadline - now}, err
}

func (c *catalog) execute(ctx context.Context, tx *sql.Tx, uid, name string, cmd command) (response, error) {
	// A user can only enter one party, even with multiple sessions.
	if _, err := tx.ExecContext(ctx, `SELECT pg_advisory_xact_lock(72,hashtext($1))`, uid); err != nil {
		return response{}, err
	}
	switch cmd.Type {
	case "buy", "equip", "unequip":
		return c.trade(ctx, tx, uid, cmd)
	case "rename":
		name := strings.TrimSpace(cmd.Display)
		if name == "" || utf8.RuneCountInString(name) > 32 || strings.IndexFunc(name, unicode.IsControl) >= 0 {
			return response{Error: "Nom de profil invalide."}, nil
		}
		a, err := readAccount(ctx, tx, uid)
		if err != nil {
			return response{}, err
		}
		a.Display = name
		return response{Profile: a}, saveAccount(ctx, tx, uid, a)
	case "profile":
		a, err := readAccount(ctx, tx, uid)
		if err != nil {
			return response{}, err
		}
		out := response{Profile: a}
		err = tx.QueryRowContext(ctx, `SELECT run FROM bas7_members m JOIN bas7_runs r ON m.run=r.id WHERE m.uid=$1 AND r.state->>'phase'<>'ended'`, uid).Scan(&out.Active)
		if errors.Is(err, sql.ErrNoRows) {
			err = nil
		}
		return out, err
	}
	var raw []byte
	err := tx.QueryRowContext(ctx, `SELECT state FROM bas7_runs WHERE id=(SELECT run FROM bas7_members WHERE uid=$1) FOR UPDATE`, uid).Scan(&raw)
	now := time.Now().UnixMilli()
	var r expedition
	if err == nil {
		if err = json.Unmarshal(raw, &r); err != nil {
			return response{}, err
		}
	} else if !errors.Is(err, sql.ErrNoRows) {
		return response{}, err
	}
	if cmd.Type == "join" && (r.ID == "" || r.Phase == "ended") {
		return c.join(ctx, tx, uid, name, cmd, now)
	}
	if r.player(uid) == nil || cmd.Type != "join" && cmd.Run != r.ID {
		return response{Error: "Expédition introuvable."}, nil
	}
	out := response{State: &r, Remaining: max(0, r.Deadline-now)}
	if r.Phase == "ended" {
		out.Profile, err = readAccount(ctx, tx, uid)
		return out, err
	}
	if cmd.Type == "leave" && r.Phase == "selection" && now < r.Deadline {
		r.leave(uid)
		if _, err = tx.ExecContext(ctx, `DELETE FROM bas7_members WHERE uid=$1`, uid); err != nil {
			return response{}, err
		}
		if len(r.Players) == 0 {
			_, err = tx.ExecContext(ctx, `DELETE FROM bas7_runs WHERE id=$1`, r.ID)
			return response{}, err
		}
		return response{}, saveRun(ctx, tx, &r)
	}
	changed, err := r.presence(ctx, tx, uid, now)
	if err != nil {
		return out, err
	}
	if r.Phase == "selection" && now >= r.Deadline {
		r.begin(c)
		changed = true
	}
	if r.reassign() {
		changed = true
	}
	if cmd.Type != "poll" && cmd.Type != "join" {
		if changed || cmd.Revision != r.Revision {
			out.Error = "État actualisé. Réessayez."
		} else {
			var a *account
			if cmd.Type == "select" {
				a, err = readAccount(ctx, tx, uid)
				if err != nil {
					return out, err
				}
			}
			if !r.act(c, uid, a, cmd) {
				out.Error = "Action refusée. Vérifiez le tour, la cible ou la capacité."
			} else {
				changed = true
				r.reassign()
			}
		}
	}
	if r.Phase == "ended" {
		// Only the transaction holding the live run lock can cross this boundary.
		for _, p := range r.Players {
			a, e := readAccount(ctx, tx, p.User)
			if e != nil {
				return out, e
			}
			if e = c.settle(&r, p, a); e != nil {
				return out, e
			}
			if e = saveAccount(ctx, tx, p.User, a); e != nil {
				return out, e
			}
			if p.User == uid {
				out.Profile = a
			}
		}
	}
	if changed {
		err = saveRun(ctx, tx, &r)
	} else if cmd.Type == "poll" && cmd.Revision == r.Revision {
		out.State = nil
	}
	return out, err
}

func (r *expedition) presence(ctx context.Context, tx *sql.Tx, uid string, now int64) (bool, error) {
	if _, err := tx.ExecContext(ctx, `UPDATE bas7_members SET seen=$2 WHERE uid=$1 AND seen<$2::bigint-3000`, uid, now); err != nil {
		return false, err
	}
	rows, err := tx.QueryContext(ctx, `SELECT uid,seen FROM bas7_members WHERE run=$1`, r.ID)
	if err != nil {
		return false, err
	}
	defer rows.Close()
	changed := false
	for rows.Next() {
		var id string
		var seen int64
		if err = rows.Scan(&id, &seen); err != nil {
			return false, err
		}
		online := now-seen < 30000
		if r.Connected[id] != online {
			r.Connected[id] = online
			delete(r.EscapeVotes, id)
			changed = true
		}
	}
	return changed, rows.Err()
}

func (r *expedition) reassign() bool {
	if r.Phase != "combat" && r.Phase != "reward" {
		return false
	}
	var first string
	for _, p := range r.Players {
		if !p.Dead && r.Connected[p.User] {
			first = p.User
			break
		}
	}
	if first == "" {
		return false
	}
	changed := false
	if !r.Connected[r.Leader] || r.player(r.Leader).Dead {
		r.Leader = first
		changed = true
	}
	// Pass absent players' turns only while another living player is present.
	for r.Phase == "combat" && !r.Connected[r.Turn[2:]] {
		if r.player(first).Dead {
			break
		}
		p := r.entity(r.Turn)
		p.Resist = 0
		r.log("%s est absent et passe son tour.", p.Hero)
		r.advance()
		changed = true
	}
	return changed
}

func (c *catalog) settle(r *expedition, p *fighter, a *account) error {
	state := rewardState{Phase: r.Phase, EndReason: r.End, Room: int64(r.Room), RunLoot: r.RunLoot}
	flawless := len(r.Players) == 4
	for _, q := range r.Players {
		state.Players = append(state.Players, rewardPlayer{q.User, q.Dead, q.DeathRoom})
		flawless = flawless && !q.Dead
	}
	gold, err := calculateReward(state, p.User)
	if err != nil {
		return err
	}
	if _, exists := r.Rewards[p.User]; exists {
		return errInvalidReward
	}
	r.Rewards[p.User] = gold
	a.Wallet += gold
	a.Treasure += gold
	for _, drop := range r.RunLoot {
		if drop.Type == "Resource" && (!p.Dead || drop.Room <= p.DeathRoom) {
			if c.items[drop.ID].Kind != "Resource" {
				return errInvalidReward
			}
			a.Inventory[drop.ID]++
			a.Resources[drop.ID]++
		}
	}
	a.Games++
	a.Best = max(a.Best, r.Room)
	for k, v := range p.Kills {
		a.Kills[k] += v
	}
	if flawless && len(r.RunLoot) > 0 {
		a.Flawless++
	}
	if r.End == "victory" && !p.Dead {
		d := c.dungeons[r.Dungeon]
		a.Wins++
		a.Completed[d.ID] = true
		a.BossKills++
		if flawless {
			a.Bosses[d.Boss.ID]++
		}
		for _, id := range c.order[:min(len(c.order), len(a.Completed))] {
			a.Heroes[id] = true
		}
	}
	return nil
}
