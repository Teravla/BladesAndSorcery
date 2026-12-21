package main

import (
	"context"
	"testing"

	"github.com/heroiclabs/nakama-common/api"
	"github.com/heroiclabs/nakama-common/runtime"
)

type receiptFixture struct {
	runtime.NakamaModule
	value string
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
}
