package main

import (
	"maps"
	"strings"
	"testing"
)

func TestShopEquipmentCatalog(t *testing.T) {
	c, _, _ := fixture(t)
	counts := map[string]int{}
	for id, m := range c.items {
		if m.Kind != "Apparel" && m.Kind != "Artifact" {
			continue
		}
		counts[m.Kind]++
		t.Run(id, func(t *testing.T) {
			a := newAccount()
			vendor := "BlackMarket"
			switch id {
			case "BattleMonkAttire":
				vendor = "Merchant"
			case "CelestialGarment":
				vendor = "Blacksmith"
			}
			buy := command{Type: "buy", Vendor: vendor}
			equip := command{Type: "equip"}
			if m.Price == nil || a.shop(m, equip) || a.shop(m, buy) {
				t.Fatal("missing cost or ownership check")
			}
			a.Wallet = m.Price.Gold
			if len(m.Price.Materials) > 0 && a.shop(m, buy) {
				t.Fatal("missing materials")
			}
			for _, r := range m.Price.Materials {
				if c.items[r.ID].Kind != "Resource" {
					t.Fatal(r.ID)
				}
				a.Inventory[r.ID] = r.Qty
			}
			if !a.shop(m, buy) || a.Wallet != 0 || !a.shop(m, equip) {
				t.Fatal("buy or equip")
			}
			for _, r := range m.Price.Materials {
				if a.Inventory[r.ID] != 0 {
					t.Fatal("materials not consumed")
				}
			}
			if len(m.Price.Materials) > 0 && a.Levels[strings.ToLower(m.Kind)] != 1 {
				t.Fatal("level")
			}
			a.Wallet = m.Price.Gold
			if a.shop(m, buy) || a.Wallet != m.Price.Gold {
				t.Fatal("duplicate purchase")
			}
			for hero := range c.heroes {
				a.Heroes[hero] = true
				p := &fighter{}
				if !c.selectHero(p, hero, a) || !maps.Equal(p.Gear, a.Gear) || p.Stats["DamageMax"] < p.Stats["DamageMin"] {
					t.Fatal(hero)
				}
			}
			if !a.shop(m, command{Type: "unequip"}) || len(a.Gear) != 0 || a.Inventory[id] != 1 {
				t.Fatal("remove")
			}
		})
	}
	if counts["Apparel"] != 22 || counts["Artifact"] != 27 {
		t.Fatal(counts)
	}
}

func TestArtifactCapacityAndHeroStats(t *testing.T) {
	c, _, a := fixture(t)
	p := &fighter{}
	a.Heroes["WARRIOR"] = true
	c.selectHero(p, "ADVENTURER", a)
	base := p.Stats
	for _, id := range []string{"ApprenticeRobe", "AshBomb", "CharmOfFocus", "OakLeafTalisman", "HeavyRing"} {
		a.Inventory[id] = 1
		if a.shop(c.items[id], command{Type: "equip"}) != (id != "HeavyRing") {
			t.Fatal(id)
		}
	}
	c.selectHero(p, "WARRIOR", a)
	if p.Gear["Artifact3"] != "" || a.Gear["Artifact3"] != "OakLeafTalisman" {
		t.Fatal("hero slots")
	}
	c.selectHero(p, "ADVENTURER", a)
	if p.Stats["RegenChance"] != base["RegenChance"]+15 || p.Stats["RegenValue"] != base["RegenValue"]+6 || p.Stats["Dodge"] != base["Dodge"]+5 || p.Stats["Accuracy"] != base["Accuracy"]+5 {
		t.Fatal(p.Stats)
	}
	if !a.shop(c.items["AshBomb"], command{Type: "unequip"}) || a.Gear["Artifact1"] != "CharmOfFocus" || a.Gear["Artifact2"] != "OakLeafTalisman" || a.Gear["Artifact3"] != "" {
		t.Fatal(a.Gear)
	}
}
