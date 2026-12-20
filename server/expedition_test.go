package main

import (
	"fmt"
	"testing"
)

func fixture(t *testing.T) (*catalog, *expedition, *account) {
	t.Helper()
	c, err := loadCatalog("../models")
	if err != nil {
		t.Fatal(err)
	}
	r := newRun("run", "dungeon_01", 0)
	a := newAccount()
	for _, id := range []string{"a", "b", "c", "d"} {
		if !r.join(c, id, id, a) {
			t.Fatal("join", id)
		}
	}
	if r.join(c, "e", "e", a) || r.join(c, "a", "a", a) {
		t.Fatal("overfilled party")
	}
	return c, r, a
}

func TestAbilities(t *testing.T) {
	c, r, a := fixture(t)
	if r.act(c, "a", a, command{Type: "select", Hero: "WARRIOR"}) {
		t.Fatal("locked hero")
	}
	for i, h := range []string{"WARRIOR", "ALCHEMIST", "NECROMANCER", "ROGUE"} {
		a.Heroes[h] = true
		if !r.act(c, r.Players[i].User, a, command{Type: "select", Hero: h}) {
			t.Fatal(h)
		}
	}
	r.LeaderVotes = map[string]string{"a": "b", "b": "c"}
	r.begin(c)
	if r.Leader != "b" {
		t.Fatal("tie")
	}
	r.Turn = "P:a"
	r.Order = []string{"P:b", "P:c", "P:d"}
	r.Index = 0
	for _, p := range r.Players {
		p.Stunned = false
		p.HP = p.Max
		p.Stats["RegenChance"] = 0
	}
	guard := command{Type: "bodyguard", Target: "b"}
	if !r.act(c, "a", a, guard) || r.act(c, "a", a, guard) || r.Turn != "P:a" {
		t.Fatal("guard")
	}
	lich := c.enemies["LICH"].fighter(true)
	lich.Mark = "charged"
	lich.Target = "P:b"
	lich.Stats["Accuracy"] = 200
	r.enemyAction(lich)
	p := r.player("a")
	if p.Guard != "" || p.HP == p.Max || lich.Mark != "spent" {
		t.Fatal("marked hit not redirected")
	}
	r.Turn = "P:b"
	if !r.act(c, "b", a, command{Type: "potion", Target: "a"}) || !r.player("b").PotionUsed || p.HP != p.Max {
		t.Fatal("potion")
	}
	r.Turn = "P:c"
	r.Index = 2
	corpse := c.enemies["GOBLIN"].fighter(true)
	corpse.Shield = true
	corpse.Slow = 2
	r.Corpses = []*fighter{corpse}
	if !r.act(c, "c", a, command{Type: "reanimate"}) {
		t.Fatal("reanimate")
	}
	s := r.player("c").Summon
	if s == nil || s.Ability != "" || s.Shield || s.Slow != 0 || s.Left != 3 || s.HP != (corpse.Max+1)/2 {
		t.Fatal("summon")
	}
	rogue := r.player("d")
	rogue.Stats["CritChance"] = 100
	rogue.Stats["Accuracy"] = 200
	r.hit(rogue, r.Enemies[0], false)
	if !rogue.Momentum {
		t.Fatal("missing momentum")
	}
}

func TestVotesInterruptionsAndWipe(t *testing.T) {
	c, r, a := fixture(t)
	r.begin(c)
	r.Phase = "reward"
	r.Connected["a"] = false
	if !r.reassign() || r.Leader != "b" || r.act(c, "a", a, command{Type: "next_room"}) {
		t.Fatal("leader handoff")
	}
	r.vote("c", true)
	if r.Phase == "ended" {
		t.Fatal("minority extraction")
	}
	r.vote("d", true)
	if r.End != "extracted" {
		t.Fatal("majority extraction")
	}
	_, r, _ = fixture(t)
	r.begin(c)
	for _, p := range r.Players {
		p.Dead = true
		p.HP = 0
		p.DeathRoom = 1
	}
	r.check()
	if r.End != "team_wipe" || c.settle(r, r.Players[0], a) != nil || c.settle(r, r.Players[0], a) == nil || a.Games != 1 {
		t.Fatal("wipe or duplicate settlement")
	}
}

func TestCatalogProgress(t *testing.T) {
	c, r, a := fixture(t)
	if len(c.heroes) != 7 || len(c.enemies) != 6 || len(c.dungeons) != 11 {
		t.Fatal("catalog")
	}
	if c.dungeons["dungeon_02"].Unlock.met(a) {
		t.Fatal("locked D02")
	}
	r.Room = 8
	r.finish("victory")
	r.Players[0].Kills["SLIME"] = 20
	if err := c.settle(r, r.Players[0], a); err != nil {
		t.Fatal(err)
	}
	if !c.dungeons["dungeon_02"].Unlock.met(a) || !a.Heroes["WARRIOR"] || len(a.Heroes) != 2 {
		t.Fatal("first victory")
	}
	a.Completed["D02"] = true
	if c.dungeons["dungeon_03"].Unlock.met(a) {
		t.Fatal("Any condition bypassed")
	}
	a.Resources["Leather"] = 20
	if !c.dungeons["dungeon_03"].Unlock.met(a) {
		t.Fatal("Any condition")
	}
	a.Wallet = 200
	purchase := command{Type: "buy", Vendor: "Blacksmith"}
	m := c.items["MilitiaSword"]
	if c.shop(a, m, purchase) || a.Wallet != 200 {
		t.Fatal("missing material")
	}
	a.Inventory["IronIngot"] = 2
	if !c.shop(a, m, purchase) || c.shop(a, m, purchase) || a.Wallet != 180 || a.Levels["weapon"] != 1 {
		t.Fatal("craft")
	}
	for _, hero := range c.heroes {
		for _, item := range c.items {
			if item.Kind != "Weapon" {
				continue
			}
			a.Heroes[hero.ID] = true
			a.Inventory[item.ID] = 1
			if !c.shop(a, item, command{Type: "equip", Hero: hero.ID}) {
				t.Fatal(item.ID)
			}
			p := &fighter{}
			c.selectHero(p, hero.ID, a)
			if p.Stats["DamageMin"] < 0 || p.Stats["DamageMax"] < p.Stats["DamageMin"] {
				t.Fatal(hero.ID, item.ID)
			}
		}
	}
}
func TestDungeonSimulation(t *testing.T) {
	c, _, _ := fixture(t)
	for id, d := range c.dungeons {
		t.Run(id, func(t *testing.T) {
			_, r, a := fixture(t)
			r.Dungeon = id
			for _, p := range r.Players {
				p.Max = 100000
				p.HP = p.Max
				p.Stats["Accuracy"] = 200
				p.Stats["DamageMin"] = 999
				p.Stats["DamageMax"] = 999
			}
			r.begin(c)
			for i := 0; i < 500 && r.Phase != "ended"; i++ {
				if r.Phase == "reward" {
					if r.Room == d.Count && r.Enemies[len(r.Enemies)-1].Boss != d.Boss.ID {
						t.Fatal("boss")
					}
					if d.Count == 0 && r.Room == 6 {
						return
					}
					if !r.act(c, r.Leader, a, command{Type: "next_room"}) {
						t.Fatal("next")
					}
				} else {
					for _, e := range r.Enemies {
						if e.HP > 0 {
							if !r.act(c, r.Turn[2:], a, command{Type: "attack", Target: e.ID}) {
								t.Fatal("attack")
							}
							break
						}
					}
				}
			}
			if r.End != "victory" || r.Room != d.Count || len(r.RunLoot) != r.Room*2 {
				t.Fatal(fmt.Sprint(r.End, r.Room))
			}
		})
	}
}
