package main

import (
	"encoding/json"
	"fmt"
	"math"
	"math/rand/v2"
	"reflect"
	"slices"
	"strconv"
	"strings"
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

func TestSoloLeader(t *testing.T) {
	c, r, a := fixture(t)
	r.player("d").Max, r.player("d").HP = 100000, 100000
	start := command{Type: "start_solo"}
	if r.act(c, r.Leader, a, start) {
		t.Fatal("group leader started solo")
	}
	for _, id := range []string{"a", "b", "c"} {
		r.leave(id)
	}
	if r.Leader != "d" || !r.act(c, "d", a, start) || r.Phase != "combat" || r.Leader != "d" {
		t.Fatal("remaining player should be able to start as leader without a vote")
	}
	if r.act(c, "d", a, start) || r.join(c, "e", "e", a) {
		t.Fatal("solo start did not close selection")
	}
	r.Phase = "reward"
	r.Map[0].Cleared = true
	for _, id := range r.Map[0].Neighbors {
		if id != r.BossRoom && r.act(c, "d", a, command{Type: "next_room", Target: strconv.Itoa(id)}) {
			return
		}
	}
	t.Fatal("solo leader cannot move")
}

func TestLeaderElection(t *testing.T) {
	c, r, _ := fixture(t)
	r.begin(c)
	if r.Leader != "a" {
		t.Fatal("no votes should keep the existing leader", r.Leader)
	}
	winners := map[string]bool{}
	for seed := uint64(0); seed < 32; seed++ {
		_, run, _ := fixture(t)
		run.random = rand.New(rand.NewPCG(seed, seed+1))
		run.LeaderVotes = map[string]string{"a": "b", "b": "b", "c": "c", "d": "c"}
		run.begin(c)
		if run.Leader != "b" && run.Leader != "c" {
			t.Fatal("elected a player outside the tie", run.Leader)
		}
		winners[run.Leader] = true
	}
	if len(winners) != 2 {
		t.Fatal("both tied players should be eligible", winners)
	}
	_, r, _ = fixture(t)
	r.LeaderVotes = map[string]string{"a": "b", "b": "c", "c": "c"}
	r.begin(c)
	if r.Leader != "c" {
		t.Fatal("highest vote count should win", r.Leader)
	}
}

func TestExtractionWaitsForTieVotes(t *testing.T) {
	for _, accept := range []bool{false, true} {
		c, r, a := fixture(t)
		r.leave("c")
		r.leave("d")
		for _, p := range r.Players {
			p.HP, p.Max = 100000, 100000
		}
		r.begin(c)
		if !r.act(c, "a", a, command{Type: "escape"}) || r.Phase == "ended" {
			t.Fatal("leader proposal ended before the other player could vote")
		}
		choice := "continue"
		if accept {
			choice = "escape"
		}
		if !r.act(c, "b", a, command{Type: choice}) || r.End != "extracted" {
			t.Fatal("leader should decide a completed tie or unanimous vote")
		}
	}
	c, r, a := fixture(t)
	r.leave("c")
	r.leave("d")
	for _, p := range r.Players {
		p.HP, p.Max = 100000, 100000
	}
	r.begin(c)
	r.act(c, "b", a, command{Type: "escape"})
	if r.Phase == "ended" {
		t.Fatal("non-leader proposal ended early")
	}
	r.act(c, "a", a, command{Type: "continue"})
	if r.Phase == "ended" || len(r.EscapeVotes) != 0 {
		t.Fatal("leader's rejection should resolve the tie against extraction")
	}
}

func TestCombatLogUsesUsernames(t *testing.T) {
	c, r, _ := fixture(t)
	a, b := r.player("a"), r.player("b")
	a.Name, b.Name = "Lyra_42", "Rook"
	enemy := r.encounterEnemy(c, "GOBLIN", 0, 1, false)
	r.hit(c, a, enemy, false)
	if !strings.HasPrefix(r.Log[0], "Lyra_42 ") || !strings.Contains(r.Log[0], strings.ToLower(enemy.Label)) {
		t.Fatal(r.Log)
	}
	enemy.Stats["Accuracy"] = 200
	enemy.Stats["DamageMin"], enemy.Stats["DamageMax"] = 100, 100
	b.HP = 1
	r.hit(c, enemy, b, false)
	if !strings.Contains(r.Log[1], "frappe Rook ") || r.Log[2] != "Rook est tombé." {
		t.Fatal(r.Log)
	}
}

func TestEnemyNames(t *testing.T) {
	c, r, _ := fixture(t)
	for id := range c.enemies {
		name := c.enemyNames[id]
		article := "Le "
		if id == "LICH" || id == "SUCCUBUS" {
			article = "La "
		}
		for i := range 12 {
			enemy := r.encounterEnemy(c, id, i, 1, false)
			if !strings.HasPrefix(enemy.Label, article) || !strings.Contains(enemy.Label, " "+name.label+" ") || enemy.Kind != id {
				t.Fatal(id, enemy.Label)
			}
		}
	}
	boss := r.encounterEnemy(c, "SLIME", 0, 1, true)
	if boss.Label != c.dungeons[r.Dungeon].Boss.ID {
		t.Fatal("boss name changed", boss.Label)
	}
}

func TestBossWavesPersistAndRewardOnce(t *testing.T) {
	for _, dungeonID := range []string{"dungeon_01", "dungeon_02", "dungeon_03", "dungeon_04",
		"dungeon_05", "dungeon_06", "dungeon_07", "dungeon_08", "dungeon_09", "dungeon_10", "hell"} {
		t.Run(dungeonID, func(t *testing.T) {
			c, r, _ := fixture(t)
			r.Dungeon = dungeonID
			r.Map = []mapRoom{{ID: 0, Cleared: true}, {ID: 1, Difficulty: "élevée", Density: "nombreux", Treasure: "rare"}}
			r.CurrentRoom, r.BossRoom = 1, 1
			if dungeonID == "hell" {
				r.Map[1].ID, r.CurrentRoom = 4, 4
				r.Map = append(r.Map[:1], mapRoom{}, mapRoom{}, mapRoom{}, r.Map[1], mapRoom{})
			}
			for _, p := range r.Players {
				p.Max, p.HP, p.Stats["Speed"] = 100000, 100000, 1000
			}
			r.enter(c)
			p := r.Players[0]
			p.HP, p.PotionUsed, p.ReanimateUsed = 90000, true, true
			firstKind := r.Enemies[0].Kind
			var lastIDs []string
			for wave := 1; wave <= 3; wave++ {
				if r.Phase != "combat" || r.BossWave != wave || r.Map[r.CurrentRoom].Cleared || len(r.RunLoot) != 0 {
					t.Fatalf("wave %d: unexpected state %+v", wave, r)
				}
				if p.HP != 90000 || !p.PotionUsed || !p.ReanimateUsed || r.RoomFirstEnemy != firstKind {
					t.Fatal("health, abilities or first enemy changed between waves")
				}
				if wave == 3 {
					if len(r.Enemies) != 1 || r.Enemies[0].Kind != r.WaveBossType || r.Enemies[0].Boss != r.WaveBoss {
						t.Fatalf("incorrect boss: %+v", r.Enemies)
					}
					if dungeonID == "dungeon_01" && r.Enemies[0].Kind != "SLIME" {
						t.Fatal("slime king is not a slime")
					}
				}
				ids := []string{}
				for _, enemy := range r.Enemies {
					if wave < 3 && enemy.Boss != "" {
						t.Fatal("boss appeared before the third wave")
					}
					if slices.Contains(lastIDs, enemy.ID) {
						t.Fatal("enemy IDs reused between waves")
					}
					ids = append(ids, enemy.ID)
					enemy.HP = 0
				}
				lastIDs = ids
				data, err := json.Marshal(r)
				if err != nil {
					t.Fatal(err)
				}
				var restored expedition
				if err := json.Unmarshal(data, &restored); err != nil {
					t.Fatal(err)
				}
				r, p = &restored, restored.Players[0]
				r.check(c)
			}
			if r.Phase != "reward" || !r.Map[r.CurrentRoom].Cleared || len(r.RunLoot) != 2 || len(r.Loot) != 2 {
				t.Fatal("boss room did not produce exactly one reward")
			}
			expected := map[string]string{"ASSASSIN": "AssassinSeal", "WOLF": "WolfPelt", "SLIME": "SlimeBall",
				"GOBLIN": "GoblinTooth", "LICH": "LichDust", "SUCCUBUS": "SuccubusHorn"}[firstKind]
			if r.Loot[1].ID != expected {
				t.Fatal("boss room resource changed with the wave")
			}
			r.enter(c)
			if r.Phase != "reward" || len(r.RunLoot) != 2 || len(r.Loot) != 0 {
				t.Fatal("revisiting boss room produced another encounter or reward")
			}
		})
	}
}

func TestLegacyBossEncounterDoesNotRestart(t *testing.T) {
	c, r, _ := fixture(t)
	r.Map = []mapRoom{{ID: 0}, {ID: 1}}
	r.CurrentRoom, r.BossRoom, r.Room, r.Phase = 1, 1, 7, "combat"
	r.Enemies = []*fighter{r.encounterEnemy(c, "SLIME", 0, 1, true)}
	r.Enemies[0].HP = 0
	data, err := json.Marshal(r)
	if err != nil {
		t.Fatal(err)
	}
	var restored expedition
	if err = json.Unmarshal(data, &restored); err != nil {
		t.Fatal(err)
	}
	restored.check(c)
	if restored.Phase != "reward" || restored.BossWave != 0 || !restored.Map[1].Cleared {
		t.Fatal("legacy boss restarted as a new wave encounter")
	}
}

func TestSummonCanStartNextBossWave(t *testing.T) {
	c, r, _ := fixture(t)
	for _, player := range r.Players {
		player.Max, player.HP, player.Stats["Speed"] = 100000, 100000, 1000
	}
	r.Room, r.Phase, r.BossWave = 4, "combat", 1
	r.WaveBoss, r.WaveBossType = "TheSlimeKing", "SLIME"
	enemy := r.encounterEnemy(c, "SLIME", 0, 1, false)
	enemy.HP, enemy.Stats["Dodge"] = 1, 0
	summon := r.encounterEnemy(c, "GOBLIN", 1, 1, false)
	summon.Owner, summon.Left = "a", 1
	summon.Stats["Accuracy"], summon.Stats["DamageMin"], summon.Stats["DamageMax"] = 1000, 100, 100
	r.Players[0].Summon = summon
	r.Enemies, r.Order, r.Index = []*fighter{enemy}, []string{"S:a"}, 0
	r.advance(c)
	if r.Phase != "combat" || r.BossWave != 2 || r.Players[0].Summon != nil || len(r.RunLoot) != 0 ||
		!strings.HasPrefix(r.Turn, "P:") {
		t.Fatal("summon kill did not safely advance to the next wave")
	}
}

func TestMonsterStunEventSurvivesConsumption(t *testing.T) {
	c, r, _ := fixture(t)
	player := r.Players[0]
	player.HP, player.Max = 10000, 10000
	player.Stats["BaseStunResistance"] = 0
	enemy := r.encounterEnemy(c, "SLIME", 0, 1, false)
	enemy.Stats["Accuracy"], enemy.Stats["Stun"] = 200, 100
	r.hit(c, enemy, player, false)
	if !player.Stunned || player.StunEvents != 1 {
		t.Fatal("monster stun was not recorded")
	}
	r.Phase, r.Enemies, r.Order, r.Index = "combat", []*fighter{enemy}, []string{"P:a", "P:b"}, 0
	r.advance(c)
	if player.Stunned || player.StunEvents != 1 || r.Turn != "P:b" {
		t.Fatal("consuming the stun lost its event")
	}
	data, err := json.Marshal(r)
	if err != nil {
		t.Fatal(err)
	}
	var restored expedition
	if err := json.Unmarshal(data, &restored); err != nil || restored.Players[0].StunEvents != 1 {
		t.Fatal("stun event did not survive snapshot serialization", err)
	}
}

func TestGeneratedDungeonMap(t *testing.T) {
	for iteration := 0; iteration < 20; iteration++ {
		rooms := generateDungeonMap(12)
		if len(rooms) != 12 {
			t.Fatalf("got %d rooms", len(rooms))
		}
		seen := map[int]bool{0: true}
		pending := []int{0}
		for len(pending) > 0 {
			current := pending[0]
			pending = pending[1:]
			for _, next := range rooms[current].Neighbors {
				if next < 0 || next >= len(rooms) {
					t.Fatalf("invalid neighbor %d", next)
				}
				if !seen[next] {
					seen[next] = true
					pending = append(pending, next)
				}
			}
		}
		if len(seen) != len(rooms) {
			t.Fatalf("only %d rooms reachable", len(seen))
		}
		for index, room := range rooms {
			for _, neighbor := range room.Neighbors {
				if !slicesContains(rooms[neighbor].Neighbors, index) {
					t.Fatalf("edge %d-%d is not bidirectional", index, neighbor)
				}
			}
			if room.Treasure == "rare" && room.Difficulty == "faible" {
				t.Fatalf("rare treasure in easy room %d", index)
			}
			for _, other := range rooms[index+1:] {
				if room.X < other.X+other.Width && other.X < room.X+room.Width &&
					room.Y < other.Y+other.Height && other.Y < room.Y+room.Height {
					t.Fatalf("overlapping rooms %d and %d", index, other.ID)
				}
			}
		}
		boss := farthestRoom(rooms)
		seen = map[int]bool{0: true}
		pending = []int{0}
		for len(pending) > 0 {
			current := pending[0]
			pending = pending[1:]
			for _, next := range rooms[current].Neighbors {
				if next != boss && !seen[next] {
					seen[next] = true
					pending = append(pending, next)
				}
			}
		}
		if len(seen) != len(rooms)-1 {
			t.Fatal("locking the boss disconnects other rooms")
		}
	}
}

func nextUnclearedRoom(r *expedition, finite bool) int {
	queue := []int{r.CurrentRoom}
	previous := map[int]int{r.CurrentRoom: -1}
	for len(queue) > 0 {
		current := queue[0]
		queue = queue[1:]
		if !r.Map[current].Cleared && (!finite || current != r.BossRoom) {
			for previous[current] != r.CurrentRoom {
				current = previous[current]
			}
			return current
		}
		for _, next := range r.Map[current].Neighbors {
			if _, ok := previous[next]; !ok && (!finite || next != r.BossRoom) {
				previous[next] = current
				queue = append(queue, next)
			}
		}
	}
	queue = []int{r.CurrentRoom}
	previous = map[int]int{r.CurrentRoom: -1}
	for len(queue) > 0 {
		current := queue[0]
		queue = queue[1:]
		if current == r.BossRoom {
			for previous[current] != r.CurrentRoom {
				current = previous[current]
			}
			return current
		}
		for _, next := range r.Map[current].Neighbors {
			if _, ok := previous[next]; !ok {
				previous[next] = current
				queue = append(queue, next)
			}
		}
	}
	return -1
}

func TestLastRoomUnlocksBossAndStartsEncounter(t *testing.T) {
	for iteration := 0; iteration < 5; iteration++ {
		c, r, a := fixture(t)
		for _, player := range r.Players {
			player.Max, player.HP, player.Stats["Speed"] = 1000000, 1000000, 1000
			player.Stats["Accuracy"], player.Stats["DamageMin"], player.Stats["DamageMax"] = 1000, 100, 100
		}
		r.begin(c)
		sawFinalRoom, reachedBoss := false, false
		for steps := 0; steps < 100; steps++ {
			for r.Phase == "combat" {
				var enemy *fighter
				for _, candidate := range r.Enemies {
					if candidate.HP > 0 {
						enemy = candidate
						break
					}
				}
				if enemy == nil {
					t.Fatal("combat has no living enemies")
				}
				enemy.HP, enemy.Stats["Dodge"] = 1, 0
				r.Turn = "P:" + r.Leader
				if !r.act(c, r.Leader, a, command{Type: "attack", Target: enemy.ID}) {
					t.Fatal("could not finish enemy during traversal")
				}
			}
			if r.Phase != "reward" {
				t.Fatalf("unexpected phase %s", r.Phase)
			}
			if r.CurrentRoom == r.BossRoom {
				reachedBoss = true
				break
			}
			remaining := 0
			for index, room := range r.Map {
				if index != r.BossRoom && !room.Cleared {
					remaining++
				}
			}
			if remaining == 1 {
				sawFinalRoom = true
			}
			target := nextUnclearedRoom(r, true)
			if target < 0 || !r.act(c, r.Leader, a, command{Type: "next_room", Target: strconv.Itoa(target)}) {
				t.Fatalf("could not move towards last room or boss: target %d, remaining %d", target, remaining)
			}
			if target == r.BossRoom && (remaining != 0 || r.BossWave != 1) {
				t.Fatal("boss unlocked early or its first wave did not start")
			}
		}
		if !sawFinalRoom || !reachedBoss {
			t.Fatal("did not traverse the last room and boss")
		}
	}
}

func TestMapMovement(t *testing.T) {
	c, r, a := fixture(t)
	// Opening enemy turns must not kill the leader during this movement test.
	r.player(r.Leader).Max, r.player(r.Leader).HP = 100000, 100000
	r.begin(c)
	r.Phase = "reward"
	r.Map[r.CurrentRoom].Cleared = true
	first := r.CurrentRoom
	target := -1
	for _, neighbor := range r.Map[first].Neighbors {
		if neighbor != r.BossRoom {
			target = neighbor
			break
		}
	}
	if r.act(c, "b", a, command{Type: "next_room", Target: strconv.Itoa(target)}) ||
		r.act(c, r.Leader, a, command{Type: "next_room", Target: "-1"}) ||
		r.act(c, r.Leader, a, command{Type: "next_room", Target: "finish"}) {
		t.Fatal("accepted unauthorized or invalid movement")
	}
	if target < 0 {
		t.Fatal("no accessible neighbor")
	}
	if !r.act(c, r.Leader, a, command{Type: "next_room", Target: strconv.Itoa(target)}) {
		t.Fatal("adjacent movement refused")
	}
	r.Phase = "reward"
	r.Map[target].Cleared = true
	roomCount, lootCount := r.Room, len(r.RunLoot)
	if !r.act(c, r.Leader, a, command{Type: "next_room", Target: strconv.Itoa(first)}) ||
		r.Room != roomCount || len(r.RunLoot) != lootCount || len(r.Loot) != 0 {
		t.Fatal("revisiting a cleared room created a new encounter or reward")
	}
}

func TestMapPersistenceAndHellExpansion(t *testing.T) {
	c, r, _ := fixture(t)
	r.Dungeon = "hell"
	r.begin(c)
	r.CurrentRoom = len(r.Map) - 1
	r.extendMap()
	if len(r.Map) != 24 || !slicesContains(r.Map[11].Neighbors, 12) || !slicesContains(r.Map[12].Neighbors, 11) {
		t.Fatal("infinite map did not connect its next area")
	}
	for _, room := range r.Map {
		if room.ID%5 == 4 && (room.Difficulty != "élevée" || room.Treasure != "rare") {
			t.Fatal("boss room hints do not match its encounter")
		}
	}
	data, err := json.Marshal(r)
	if err != nil {
		t.Fatal(err)
	}
	var restored expedition
	if err := json.Unmarshal(data, &restored); err != nil {
		t.Fatal(err)
	}
	if restored.CurrentRoom != r.CurrentRoom || !reflect.DeepEqual(restored.Map, r.Map) {
		t.Fatal("map changed after save and restore")
	}
}

func TestRoomHintsMatchEncounter(t *testing.T) {
	for _, tc := range []struct {
		difficulty, density, treasure string
		minEnemies, maxEnemies        int
		multiplier                    float64
		gold                          int64
	}{
		{"faible", "peu nombreux", "ordinaire", 1, 2, 0.8, 30},
		{"élevée", "nombreux", "rare", 3, 4, 1.4, 60},
	} {
		c, r, _ := fixture(t)
		r.Dungeon = "hell"
		r.Map = []mapRoom{{Difficulty: tc.difficulty, Density: tc.density, Treasure: tc.treasure}, {}}
		r.enter(c)
		if len(r.Enemies) < tc.minEnemies || len(r.Enemies) > tc.maxEnemies {
			t.Fatalf("density %s: got %d enemies", tc.density, len(r.Enemies))
		}
		for _, enemy := range r.Enemies {
			base := c.enemies[enemy.Kind].fighter(true)
			scale := tc.multiplier * encounterGroupScale(4, len(r.Enemies))
			if enemy.Max != int64(math.Round(float64(base.Max)*scale)) ||
				enemy.Stats.n("DamageMin") != int64(math.Round(base.Stats["DamageMin"]*scale)) ||
				enemy.Stats.n("DamageMax") != int64(math.Round(base.Stats["DamageMax"]*scale)) {
				t.Fatalf("difficulty %s does not match enemy health", tc.difficulty)
			}
			enemy.HP = 0
		}
		r.check(c)
		if r.Phase != "reward" || r.Loot[0].Value != tc.gold {
			t.Fatalf("treasure %s does not match reward", tc.treasure)
		}
	}
}

func TestEncounterGroupScale(t *testing.T) {
	for _, tc := range []struct {
		players, enemies int
		want             float64
	}{
		{1, 1, 1}, {2, 2, 1}, {1, 2, math.Pow(0.5, 0.85)},
		{4, 3, math.Pow(4.0/3.0, 1.8)}, {1, 4, math.Pow(0.25, 0.85)},
		{1, 8, 0.3}, {4, 1, 1.8},
	} {
		if got := encounterGroupScale(tc.players, tc.enemies); math.Abs(got-tc.want) > 1e-9 {
			t.Fatalf("scale for %d players and %d enemies = %v, want %v", tc.players, tc.enemies, got, tc.want)
		}
	}
}

func TestDamageAffinities(t *testing.T) {
	c, r, _ := fixture(t)
	for _, tc := range []struct {
		name, attack, defense string
		resistance            float64
		marked                bool
		want                  int64
	}{
		{"strong", "Blunt", "Cut", 1, false, 30},
		{"weak", "Cut", "Blunt", 1, false, 15},
		{"neutral", "Standard", "Cut", 1, false, 20},
		{"resistance", "Blunt", "Cut", 0.7, false, 21},
		{"marked uses dark", "Standard", "Magical", 1, true, 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			attacker := &fighter{Damage: tc.attack, HP: 100, Max: 100, Stats: stats{
				"Accuracy": 100, "DamageMin": 20, "DamageMax": 20,
			}}
			target := &fighter{Damage: tc.defense, HP: 100, Max: 100, Stats: stats{}, Mods: stats{tc.attack: tc.resistance}}
			if !r.hit(c, attacker, target, tc.marked) {
				t.Fatal("attack missed")
			}
			damage := int64(100) - target.HP
			if tc.marked {
				if damage < 24 || damage > 29 {
					t.Fatalf("marked damage = %d, want 24..29", damage)
				}
			} else if damage != tc.want {
				t.Fatalf("damage = %d, want %d", damage, tc.want)
			}
		})
	}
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
	if r.Leader != "b" && r.Leader != "c" {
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
	r.enemyAction(c, lich)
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
	r.hit(c, rogue, r.Enemies[0], false)
	if !rogue.Momentum {
		t.Fatal("missing momentum")
	}
}

func TestVotesInterruptionsAndWipe(t *testing.T) {
	c, r, a := fixture(t)
	r.begin(c)
	r.Phase = "reward"
	for _, p := range r.Players {
		p.Dead = false
		p.HP = p.Max
	}
	r.Connected["a"] = false
	if !r.reassign(c) || r.Leader != "b" || r.act(c, "a", a, command{Type: "next_room"}) {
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
	r.check(c)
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
			for i := 0; i < 2000 && r.Phase != "ended"; i++ {
				if r.Phase == "reward" {
					if d.Count == 0 && r.Room == 6 {
						return
					}
					target := "finish"
					if d.Count == 0 || !r.Map[r.BossRoom].Cleared {
						target = strconv.Itoa(nextUnclearedRoom(r, d.Count > 0))
					}
					if !r.act(c, r.Leader, a, command{Type: "next_room", Target: target}) {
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
