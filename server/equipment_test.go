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
			if m.Price == nil || c.shop(a, m, equip) || c.shop(a, m, buy) {
				t.Fatal("missing cost or ownership check")
			}
			a.Wallet = m.Price.Gold
			if len(m.Price.Materials) > 0 && c.shop(a, m, buy) {
				t.Fatal("missing materials")
			}
			for _, r := range m.Price.Materials {
				if c.items[r.ID].Kind != "Resource" {
					t.Fatal(r.ID)
				}
				a.Inventory[r.ID] = r.Qty
			}
			if !c.shop(a, m, buy) || a.Wallet != 0 || !c.shop(a, m, equip) {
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
			if c.shop(a, m, buy) || a.Wallet != m.Price.Gold {
				t.Fatal("duplicate purchase")
			}
			for hero := range c.heroes {
				a.Heroes[hero] = true
				if !c.shop(a, m, command{Type: "equip", Hero: hero}) {
					t.Fatal(hero)
				}
				p := &fighter{}
				if !c.selectHero(p, hero, a) || !maps.Equal(p.Gear, a.Loadouts[hero]) || p.Stats["DamageMax"] < p.Stats["DamageMin"] {
					t.Fatal(hero)
				}
			}
			if !c.shop(a, m, command{Type: "unequip"}) || len(a.Loadouts["ADVENTURER"]) != 0 || a.Inventory[id] != 1 {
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
		if c.shop(a, c.items[id], command{Type: "equip"}) != (id != "HeavyRing") {
			t.Fatal(id)
		}
	}
	c.selectHero(p, "WARRIOR", a)
	if p.Gear["Artifact3"] != "" || a.Loadouts["ADVENTURER"]["Artifact3"] != "OakLeafTalisman" {
		t.Fatal("hero slots")
	}
	c.selectHero(p, "ADVENTURER", a)
	if p.Stats["RegenChance"] != base["RegenChance"]+15 || p.Stats["RegenValue"] != base["RegenValue"]+6 || p.Stats["Dodge"] != base["Dodge"]+5 || p.Stats["Accuracy"] != base["Accuracy"]+5 {
		t.Fatal(p.Stats)
	}
	if !c.shop(a, c.items["AshBomb"], command{Type: "unequip"}) || a.Loadouts["ADVENTURER"]["Artifact1"] != "CharmOfFocus" || a.Loadouts["ADVENTURER"]["Artifact2"] != "OakLeafTalisman" || a.Loadouts["ADVENTURER"]["Artifact3"] != "" {
		t.Fatal(a.Loadouts["ADVENTURER"])
	}
}

func TestLegacyLoadoutsAreIndependent(t *testing.T) {
	c, _, a := fixture(t)
	a.Heroes["WARRIOR"] = true
	a.LegacyGear = map[string]string{"Artifact1": "AshBomb", "Artifact2": "CharmOfFocus", "Artifact3": "HeavyRing"}
	for _, id := range a.LegacyGear {
		a.Inventory[id] = 1
	}
	c.migrateGear(a)
	if a.LegacyGear != nil || len(a.Loadouts) != 2 || len(a.Loadouts["WARRIOR"]) != 2 {
		t.Fatal(a.Loadouts)
	}
	if c.shop(a, c.items["HeavyRing"], command{Type: "equip", Hero: "WARRIOR"}) {
		t.Fatal("third slot")
	}
	if !c.shop(a, c.items["AshBomb"], command{Type: "unequip", Hero: "WARRIOR"}) {
		t.Fatal("remove")
	}
	c.migrateGear(a)
	if a.Loadouts["WARRIOR"]["Artifact1"] != "CharmOfFocus" || a.Loadouts["ADVENTURER"]["Artifact1"] != "AshBomb" || a.Inventory["AshBomb"] != 1 {
		t.Fatal(a.Loadouts)
	}
}
