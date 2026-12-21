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

	"github.com/heroiclabs/nakama-common/api"
	"github.com/heroiclabs/nakama-common/runtime"
)

const protocol = "bas7-v3.6"

type command struct {
	Version     string `json:"version"`
	Type        string `json:"type"`
	Dungeon     string `json:"dungeon"`
	Run         string `json:"runId"`
	Revision    int    `json:"revision"`
	Hero        string `json:"hero"`
	Target      string `json:"target"`
	Item        string `json:"item"`
	Slot        string `json:"slot"`
	Vendor      string `json:"vendor"`
	Transaction string `json:"transaction"`
	Quantity    int    `json:"quantity"`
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

func registerGame(ctx context.Context, db *sql.DB, nk runtime.NakamaModule, i runtime.Initializer) error {
	c, err := loadCatalog("/models")
	if err != nil {
		return err
	}
	if err = migrateLegacy(ctx, db, nk); err != nil {
		return err
	}
	if err = backfillHistory(ctx, nk); err != nil {
		return err
	}
	if err = i.RegisterBeforeUpdateAccount(func(_ context.Context, _ runtime.Logger, _ *sql.DB, _ runtime.NakamaModule, in *api.UpdateAccountRequest) (*api.UpdateAccountRequest, error) {
		if in.Username != nil || in.DisplayName != nil {
			return nil, runtime.NewError("Le nom du compte est fixe.", 7)
		}
		return in, nil
	}); err != nil {
		return err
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
	Status    string      `json:"status,omitempty"`
	Error     string      `json:"error,omitempty"`
}

func (c *catalog) rpc(ctx context.Context, l runtime.Logger, _ *sql.DB, nk runtime.NakamaModule, payload string) (string, error) {
	uid, _ := ctx.Value(runtime.RUNTIME_CTX_USER_ID).(string)
	name, _ := ctx.Value(runtime.RUNTIME_CTX_USERNAME).(string)
	if uid == "" {
		return "", runtime.NewError("Session requise.", 16)
	}
	cmd, err := parse(payload)
	if err != nil {
		return "", err
	}
	// A conflict means another command committed first. Re-read all inputs,
	// including the receipt and run revision, before retrying.
	for attempt := 0; attempt < 8; attempt++ {
		b := newBatch(ctx, nk)
		var res response
		res, err = c.execute(b, uid, name, cmd)
		if err != nil {
			break
		}
		var data []byte
		data, err = json.Marshal(res)
		if err != nil {
			break
		}
		err = b.commit()
		if err == nil {
			return string(data), nil
		}
		if !errors.Is(err, runtime.ErrStorageRejectedVersion) {
			break
		}
	}
	l.Error("bas7 transaction: %v", err)
	return "", runtime.NewError("Service indisponible. Réessayez.", 14)
}

func (c *catalog) trade(b *batch, uid string, cmd command) (response, error) {
	var old receipt
	var found bool
	var err error
	if cmd.Type == "buy" || cmd.Type == "sell" {
		if _, err := hex.DecodeString(cmd.Transaction); len(cmd.Transaction) != 32 || err != nil {
			return response{Error: "Identifiant d’achat invalide."}, nil
		}
		found, err = b.read(receipts, cmd.Transaction, uid, &old)
		if err != nil {
			return response{}, err
		}
	}
	a, err := c.account(b, uid)
	out := response{Profile: a}
	if err != nil {
		return out, err
	}
	if found {
		oldType := old.Type
		if oldType == "" {
			oldType = "buy"
		}
		oldVendor := old.Vendor
		if oldVendor == "" && oldType == "buy" {
			oldVendor = c.items[old.Item].vendor()
		}
		if oldType != cmd.Type || old.Item != cmd.Item || oldVendor != cmd.Vendor || purchaseQuantity(old.Quantity) != purchaseQuantity(cmd.Quantity) {
			out.Error = "Reçu incohérent."
		}
		return out, nil
	}
	if !c.shop(a, c.items[cmd.Item], cmd) {
		out.Error = "Achat ou équipement refusé. Vérifiez le solde, les matériaux et l’inventaire."
		return out, nil
	}
	if cmd.Type == "buy" || cmd.Type == "sell" {
		if err = b.put(receipts, cmd.Transaction, uid, receipt{Item: cmd.Item, Quantity: purchaseQuantity(cmd.Quantity), Type: cmd.Type, Vendor: cmd.Vendor}); err != nil {
			return out, err
		}
	}
	return out, b.saveAccount(uid, a, map[string]any{"type": cmd.Type, "item": cmd.Item, "receipt": cmd.Transaction})
}

func (c *catalog) join(b *batch, uid, name string, cmd command, now int64) (response, error) {
	if _, ok := c.dungeons[cmd.Dungeon]; !ok {
		return response{Error: "Donjon inconnu."}, nil
	}
	var q queue
	if _, err := b.read(queues, cmd.Dungeon, "", &q); err != nil {
		return response{}, err
	}
	var r expedition
	if q.Run != "" {
		if _, err := b.read(runs, q.Run, "", &r); err != nil {
			return response{}, err
		}
	}
	if r.ID == "" || r.Phase != "selection" || r.Deadline <= now || len(r.Players) >= 4 {
		id := make([]byte, 16)
		rand.Read(id)
		r = *newRun(hex.EncodeToString(id), cmd.Dungeon, now)
	}
	a, err := c.account(b, uid)
	if err != nil {
		return response{}, err
	}
	if !r.join(c, uid, name, a) {
		return response{Error: "Donjon verrouillé ou salon complet."}, nil
	}
	if q.Run != r.ID {
		if err := b.put(queues, cmd.Dungeon, "", queue{r.ID}); err != nil {
			return response{}, err
		}
	}
	if err = b.saveRun(&r); err != nil {
		return response{}, err
	}
	err = b.put(members, "current", uid, membership{r.ID, now})
	return response{State: &r, Profile: a, Remaining: r.Deadline - now}, err
}

func (c *catalog) execute(b *batch, uid, name string, cmd command) (response, error) {
	switch cmd.Type {
	case "ping":
		return response{Status: "ok"}, nil
	case "buy", "sell", "equip", "unequip", "shop_hero":
		return c.trade(b, uid, cmd)
	}
	var m membership
	if _, err := b.read(members, "current", uid, &m); err != nil {
		return response{}, err
	}
	var r expedition
	if m.Run != "" {
		if _, err := b.read(runs, m.Run, "", &r); err != nil {
			return response{}, err
		}
	}
	if cmd.Type == "profile" {
		a, err := c.account(b, uid)
		if err != nil {
			return response{}, err
		}
		out := response{Profile: a}
		if r.Phase != "ended" && r.player(uid) != nil {
			out.Active = r.ID
		}
		if a.migratedGear || a.migratedKills || b.versions[runtime.StorageRead{Collection: profiles, Key: "profile", UserID: uid}] == "" {
			err = b.saveAccount(uid, a, nil)
		}
		return out, err
	}
	now := time.Now().UnixMilli()
	var err error
	if cmd.Type == "join" && (r.ID == "" || r.Phase == "ended") {
		return c.join(b, uid, name, cmd, now)
	}
	if r.player(uid) == nil || cmd.Type != "join" && cmd.Run != r.ID {
		return response{Error: "Expédition introuvable."}, nil
	}
	out := response{State: &r, Remaining: max(0, r.Deadline-now)}
	if r.Phase == "ended" {
		out.Profile, err = c.account(b, uid)
		return out, err
	}
	if cmd.Type == "leave" && r.Phase == "selection" && now < r.Deadline {
		r.leave(uid)
		b.remove(members, "current", uid)
		if len(r.Players) == 0 {
			b.remove(runs, r.ID, "")
			return response{}, nil
		}
		if r.allReady() {
			r.begin(c)
			if r.Phase == "ended" {
				if _, err := c.settleRun(b, &r, now, ""); err != nil {
					return response{}, err
				}
			}
		}
		return response{}, b.saveRun(&r)
	}
	changed, err := r.presence(b, uid, now, m)
	if err != nil {
		return out, err
	}
	if r.Phase == "selection" && now >= r.Deadline {
		r.begin(c)
		changed = true
	}
	if r.reassign(c) {
		changed = true
	}
	if cmd.Type != "poll" && cmd.Type != "join" {
		if cmd.Type == "start_solo" && r.Phase != "selection" {
			out.Error = "L’expédition a déjà commencé."
		} else if cmd.Type == "start_solo" && len(r.Players) > 1 {
			out.Error = "Un autre joueur a rejoint le groupe. Le départ solo est indisponible."
		} else if changed || cmd.Revision != r.Revision {
			out.Error = "État actualisé. Réessayez."
		} else {
			var a *account
			if cmd.Type == "select" {
				a, err = c.account(b, uid)
				if err != nil {
					return out, err
				}
			}
			if !r.act(c, uid, a, cmd) {
				if r.Phase == "selection" {
					out.Error = "Action indisponible pendant la préparation du groupe."
				} else {
					out.Error = "Action refusée. Vérifiez le tour, la cible ou la capacité."
				}
			} else {
				if cmd.Type == "select" && a.SelectedHero != cmd.Hero {
					a.SelectedHero = cmd.Hero
					if err = b.saveAccount(uid, a, nil); err != nil {
						return out, err
					}
					out.Profile = a
				}
				changed = true
				r.reassign(c)
			}
		}
	}
	if r.Phase == "ended" {
		out.Profile, err = c.settleRun(b, &r, now, uid)
		if err != nil {
			return out, err
		}
	}
	if changed {
		err = b.saveRun(&r)
	} else if cmd.Type == "poll" && cmd.Revision == r.Revision {
		out.State = nil
	}
	return out, err
}

func (c *catalog) settleRun(b *batch, r *expedition, now int64, uid string) (*account, error) {
	var profile *account
	for _, p := range r.Players {
		a, err := c.account(b, p.User)
		if err != nil {
			return nil, err
		}
		if err = c.settle(r, p, a); err != nil {
			return nil, err
		}
		if err = b.saveAccount(p.User, a, map[string]any{"type": "expedition", "runId": r.ID, "dungeon": r.Dungeon, "reason": r.End}); err != nil {
			return nil, err
		}
		if err = b.recordGame(r, p, time.UnixMilli(now)); err != nil {
			return nil, err
		}
		if p.User == uid {
			profile = a
		}
	}
	return profile, nil
}

func (r *expedition) reassign(c *catalog) bool {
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
		r.log("%s est absent et passe son tour.", p.title())
		r.advance(c)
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
	materials, err := r.materialsFor(p)
	if err != nil {
		return err
	}
	for id := range materials {
		if c.items[id].Kind != "Resource" {
			return errInvalidReward
		}
	}
	r.Rewards[p.User] = gold
	a.Wallet += gold
	a.Treasure += gold
	for id, count := range materials {
		a.Inventory[id] += count
		a.Resources[id] += count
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
