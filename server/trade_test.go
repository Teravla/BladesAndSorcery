package main

import (
	"context"
	"encoding/json"
	"testing"

	"github.com/heroiclabs/nakama-common/api"
	"github.com/heroiclabs/nakama-common/runtime"
)

type receiptFixture struct {
	runtime.NakamaModule
	value string
}

type walletFixture struct {
	runtime.NakamaModule
	profile string
	wallet  string
}

func (f *walletFixture) StorageRead(_ context.Context, reads []*runtime.StorageRead) ([]*api.StorageObject, error) {
	if reads[0].Collection == profiles && f.profile != "" {
		return []*api.StorageObject{{Value: f.profile, Version: "1"}}, nil
	}
	return nil, nil
}

func (f *walletFixture) AccountGetId(_ context.Context, _ string) (*api.Account, error) {
	return &api.Account{Wallet: f.wallet}, nil
}

func TestKillWalletMigration(t *testing.T) {
	c, _, _ := fixture(t)
	f := &walletFixture{profile: `{"kills":{"SLIME":8,"GOBLIN":3}}`, wallet: `{"gold":42,"kills:SLIME":10}`}
	b := newBatch(context.Background(), f)
	a, err := c.account(b, "user")
	if err != nil || a.Kills["SLIME"] != 10 || a.Kills["GOBLIN"] != 3 || !a.migratedKills {
		t.Fatal("migration read", a, err)
	}
	a.Kills["SLIME"]++
	if err = b.saveAccount("user", a, nil); err != nil {
		t.Fatal(err)
	}
	changes := b.wallets[0].Changeset
	if changes["kills:SLIME"] != 1 || changes["kills:GOBLIN"] != 3 {
		t.Fatal("migration or new kills credited incorrectly", changes)
	}
	var saved map[string]any
	if err = json.Unmarshal([]byte(b.writes[0].Value), &saved); err != nil || saved["kills"] != nil {
		t.Fatal("kills must not be stored twice", saved, err)
	}
	f.profile = b.writes[0].Value
	f.wallet = `{"gold":42,"kills:SLIME":11,"kills:GOBLIN":3}`
	b = newBatch(context.Background(), f)
	a, err = c.account(b, "user")
	if err != nil || a.migratedKills || a.Kills["SLIME"] != 11 || a.Kills["GOBLIN"] != 3 {
		t.Fatal("wallet reread", a, err)
	}
	if err = b.saveAccount("user", a, nil); err != nil || len(b.wallets) != 0 {
		t.Fatal("migration credited twice", err)
	}
}

func TestSellEquipment(t *testing.T) {
	c, _, _ := fixture(t)
	m := c.items["AshBomb"]
	a := newAccount()
	a.Inventory[m.ID] = 1
	a.Loadouts["ADVENTURER"] = map[string]string{"Artifact1": m.ID}
	a.Loadouts["WARRIOR"] = map[string]string{"Artifact2": m.ID}
	a.Artifacts = 1
	if !c.shop(a, m, command{Type: "sell", Vendor: "Merchant"}) || a.Wallet != m.Value ||
		a.Inventory[m.ID] != 0 || len(a.Loadouts["ADVENTURER"]) != 0 || len(a.Loadouts["WARRIOR"]) != 0 {
		t.Fatal("sale did not remove equipment from every hero", a)
	}
	if c.shop(a, m, command{Type: "sell", Vendor: "Merchant"}) {
		t.Fatal("sold missing item")
	}
	a.Wallet = m.Price.Gold
	if !c.shop(a, m, command{Type: "buy", Vendor: m.vendor()}) || a.Artifacts != 1 {
		t.Fatal("repurchase changed distinct artifact progress", a)
	}
}

func (f *receiptFixture) StorageRead(_ context.Context, reads []*runtime.StorageRead) ([]*api.StorageObject, error) {
	if reads[0].Collection == receipts {
		return []*api.StorageObject{{Value: f.value, Version: "1"}}, nil
	}
	return nil, nil
}

func (f *receiptFixture) AccountGetId(_ context.Context, _ string) (*api.Account, error) {
	return &api.Account{Wallet: `{"gold":100}`}, nil
}

func TestBulkReceiptRetry(t *testing.T) {
	c, _, _ := fixture(t)
	f := &receiptFixture{value: `{"item":"IronIngot","quantity":5}`}
	cmd := command{Type: "buy", Item: "IronIngot", Vendor: "Blacksmith",
		Quantity: 5, Transaction: "0123456789abcdef0123456789abcdef"}
	b := newBatch(context.Background(), f)
	res, err := c.trade(b, "user", cmd)
	if err != nil || res.Error != "" || len(b.writes) != 0 || len(b.wallets) != 0 {
		t.Fatal("retry must not charge twice", res, err)
	}
	cmd.Quantity = 10
	b = newBatch(context.Background(), f)
	res, err = c.trade(b, "user", cmd)
	if err != nil || res.Error == "" || len(b.writes) != 0 || len(b.wallets) != 0 {
		t.Fatal("receipt reused for a different quantity", res, err)
	}
	f.value = `{"item":"IronIngot"}`
	cmd.Quantity = 1
	b = newBatch(context.Background(), f)
	res, err = c.trade(b, "user", cmd)
	if err != nil || res.Error != "" {
		t.Fatal("legacy single-item receipt rejected", res, err)
	}
	f.value = `{"item":"AshBomb","quantity":1,"type":"sell","vendor":"Merchant"}`
	cmd = command{Type: "sell", Item: "AshBomb", Vendor: "Merchant", Transaction: cmd.Transaction}
	b = newBatch(context.Background(), f)
	res, err = c.trade(b, "user", cmd)
	if err != nil || res.Error != "" || len(b.wallets) != 0 || len(b.writes) != 0 {
		t.Fatal("sale retry must not pay twice", res, err)
	}
	cmd.Type = "buy"
	b = newBatch(context.Background(), f)
	res, err = c.trade(b, "user", cmd)
	if err != nil || res.Error == "" {
		t.Fatal("receipt reused for a different transaction", res, err)
	}
}
