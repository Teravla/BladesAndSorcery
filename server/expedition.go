package main

import (
	"fmt"
	"maps"
	"math"
	"math/rand/v2"
	"sort"
	"strconv"
	"strings"
)

type fighter struct {
	ID            string            `json:"id"`
	User          string            `json:"userId"`
	Name          string            `json:"username"`
	Label         string            `json:"name"`
	Hero          string            `json:"hero"`
	Kind          string            `json:"type"`
	HP            int64             `json:"hp"`
	Max           int64             `json:"maxHp"`
	Stats         stats             `json:"stats"`
	Mods          stats             `json:"modifiers"`
	Damage        string            `json:"damageType"`
	Ability       string            `json:"ability"`
	Gear          map[string]string `json:"equipment"`
	Kills         map[string]int    `json:"kills"`
	Dead          bool              `json:"dead"`
	DeathRoom     int64             `json:"deathRoom"`
	Ready         bool              `json:"ready"`
	Guard         string            `json:"bodyguardTarget"`
	BodyguardUsed bool              `json:"bodyguardUsed"`
	PotionUsed    bool              `json:"potionUsed"`
	ReanimateUsed bool              `json:"reanimateUsed"`
	Momentum      bool              `json:"momentum"`
	Shield        bool              `json:"shieldIntact"`
	Mark          string            `json:"markState"`
	Target        string            `json:"markedTarget"`
	TurnTaken     bool              `json:"turnTaken"`
	Stunned       bool              `json:"pendingStun"`
	StunEvents    int               `json:"stunEvents,omitempty"`
	Resist        int64             `json:"tempResistance"`
	Slow          int               `json:"slowRolls"`
	Summon        *fighter          `json:"summon"`
	Owner         string            `json:"ownerId"`
	Left          int               `json:"turnsLeft"`
	Boss          string            `json:"boss"`
}

type expedition struct {
	random          *rand.Rand
	ID              string            `json:"runId"`
	Revision        int               `json:"revision"`
	Dungeon         string            `json:"dungeon"`
	Deadline        int64             `json:"deadline"`
	Phase           string            `json:"phase"`
	End             string            `json:"endReason"`
	Room            int               `json:"room"`
	Round           int               `json:"round"`
	Players         []*fighter        `json:"players"`
	Enemies         []*fighter        `json:"enemies"`
	Corpses         []*fighter        `json:"corpses"`
	Order           []string          `json:"turnOrder"`
	Index           int               `json:"turnIndex"`
	Turn            string            `json:"currentTurn"`
	Gold            int64             `json:"gold"`
	Leader          string            `json:"leader"`
	LeaderVotes     map[string]string `json:"leaderVotes"`
	EscapeVotes     map[string]bool   `json:"escapeVotes"`
	Connected       map[string]bool   `json:"connected"`
	Log             []string          `json:"log"`
	Loot            []rewardLoot      `json:"loot"`
	RunLoot         []rewardLoot      `json:"runLoot"`
	SharedMaterials bool              `json:"sharedMaterials,omitempty"`
	Rewards         map[string]int64  `json:"rewards"`
	Map             []mapRoom         `json:"map,omitempty"`
	CurrentRoom     int               `json:"currentRoom"`
	BossRoom        int               `json:"bossRoom"`
	BossWave        int               `json:"bossWave,omitempty"`
	WaveBoss        string            `json:"waveBoss,omitempty"`
	WaveBossType    string            `json:"waveBossType,omitempty"`
	RoomFirstEnemy  string            `json:"roomFirstEnemy,omitempty"`
}

func newRun(id, d string, now int64) *expedition {
	return &expedition{ID: id, Dungeon: d, Deadline: now + 20000, Phase: "selection", Connected: map[string]bool{}, LeaderVotes: map[string]string{}, EscapeVotes: map[string]bool{}, Enemies: []*fighter{}, Log: []string{}, Loot: []rewardLoot{}, RunLoot: []rewardLoot{}, Rewards: map[string]int64{}, SharedMaterials: true}
}

func (r *expedition) randomInt(n int) int {
	if r.random != nil {
		return r.random.IntN(n)
	}
	return rand.IntN(n)
}

func (r *expedition) randomInt64(n int64) int64 {
	if r.random != nil {
		return r.random.Int64N(n)
	}
	return rand.Int64N(n)
}

func (r *expedition) randomShuffle(length int, swap func(int, int)) {
	if r.random != nil {
		r.random.Shuffle(length, swap)
	} else {
		rand.Shuffle(length, swap)
	}
}

func (r *expedition) log(s string, args ...any) {
	r.Log = append(r.Log, fmt.Sprintf(s, args...))
	if len(r.Log) > 60 {
		r.Log = r.Log[1:]
	}
}

func (r *expedition) player(id string) *fighter {
	for _, p := range r.Players {
		if p.User == id {
			return p
		}
	}
	return nil
}

func (r *expedition) enemy(id string) *fighter {
	for _, p := range r.Enemies {
		if p.ID == id && p.HP > 0 {
			return p
		}
	}
	return nil
}

func (r *expedition) join(c *catalog, uid, name string, a *account) bool {
	if r.Phase != "selection" || len(r.Players) >= 4 || uid == "" || r.player(uid) != nil || !c.dungeons[r.Dungeon].Unlock.met(a) {
		return false
	}
	p := &fighter{User: uid, Name: name}
	if !c.selectHero(p, a.SelectedHero, a) {
		return false
	}
	r.Players = append(r.Players, p)
	r.Connected[uid] = true
	if r.Leader == "" {
		r.Leader = uid
	}
	return true
}

func (r *expedition) leave(uid string) {
	for i, p := range r.Players {
		if p.User == uid {
			r.Players = append(r.Players[:i], r.Players[i+1:]...)
			break
		}
	}
	delete(r.Connected, uid)
	for k, v := range r.LeaderVotes {
		if k == uid || v == uid {
			delete(r.LeaderVotes, k)
		}
	}
	if len(r.Players) > 0 && r.Leader == uid {
		r.Leader = r.Players[0].User
	}
}

func (r *expedition) begin(c *catalog) {
	counts := map[string]int{}
	best := 0
	for _, v := range r.LeaderVotes {
		counts[v]++
		best = max(best, counts[v])
	}
	if best > 0 {
		candidates := []string{}
		for _, player := range r.Players {
			if counts[player.User] == best {
				candidates = append(candidates, player.User)
			}
		}
		if len(candidates) == 1 {
			r.Leader = candidates[0]
		} else if len(candidates) > 1 {
			r.Leader = candidates[r.randomInt(len(candidates))]
		}
	}
	count := c.dungeons[r.Dungeon].Count
	if count == 0 {
		count = 12
	}
	r.Map = generateDungeonMap(count)
	if c.dungeons[r.Dungeon].Count == 0 {
		markInfiniteBossRooms(r.Map)
	}
	r.CurrentRoom = 0
	r.BossRoom = farthestRoom(r.Map)
	if c.dungeons[r.Dungeon].Count > 0 {
		r.Map[r.BossRoom].Difficulty = "élevée"
		r.Map[r.BossRoom].Treasure = "rare"
	}
	r.enter(c)
}

func (r *expedition) allReady() bool {
	if len(r.Players) == 0 {
		return false
	}
	for _, player := range r.Players {
		if !player.Ready {
			return false
		}
	}
	return true
}

func (r *expedition) enter(c *catalog) {
	r.BossWave, r.WaveBoss, r.WaveBossType, r.RoomFirstEnemy = 0, "", "", ""
	if len(r.Map) > 0 && r.Map[r.CurrentRoom].Cleared {
		r.Phase = "reward"
		r.EscapeVotes = map[string]bool{}
		r.Loot = []rewardLoot{}
		r.Enemies = []*fighter{}
		r.Corpses = nil
		r.log("Salle déjà sécurisée.")
		return
	}
	r.Room++
	r.Phase = "combat"
	r.EscapeVotes = map[string]bool{}
	r.Loot = []rewardLoot{}
	r.Enemies = nil
	r.Corpses = nil
	for _, p := range r.Players {
		p.PotionUsed = false
		p.ReanimateUsed = false
		p.Summon = nil
		p.Stunned = false
		p.Resist = 0
		p.Slow = 0
		p.Guard = ""
	}
	d := c.dungeons[r.Dungeon]
	boss := d.Count == r.Room || d.Count == 0 && r.Room%5 == 0
	if len(r.Map) > 0 {
		boss = d.Count > 0 && r.CurrentRoom == r.BossRoom || d.Count == 0 && r.CurrentRoom%5 == 4
		if d.Count == 0 && r.CurrentRoom == len(r.Map)-1 {
			r.extendMap()
		}
	}
	if boss {
		bossModel := d.Boss
		if bossModel.Cyclic {
			bossModel = c.bosses[r.randomInt(len(c.bosses))]
		}
		r.BossWave, r.WaveBoss, r.WaveBossType = 1, bossModel.ID, bossModel.Enemy
	}
	r.spawnWave(c)
	r.RoomFirstEnemy = r.Enemies[0].Kind
	if len(r.Map) > 0 {
		r.log("Salle %d", r.CurrentRoom+1)
	} else {
		r.log("Salle %d", r.Room)
	}
	if boss {
		r.log("Vague 1 / 3")
	}
	r.round()
	r.advance(c)
}

func (r *expedition) spawnWave(c *catalog) {
	d := c.dungeons[r.Dungeon]
	count := min(3, 1+r.Room/3)
	if d.Count == 0 {
		count = 2 + (r.Room-1)/5
	}
	difficulty := ""
	if len(r.Map) > 0 {
		room := r.Map[r.CurrentRoom]
		difficulty = room.Difficulty
		count = 1 + r.randomInt(2)
		if room.Density == "nombreux" {
			count = 3 + r.randomInt(2)
		}
	}
	if r.BossWave == 3 {
		count = 1
	}
	alive := 0
	for _, player := range r.Players {
		if !player.Dead && player.HP > 0 {
			alive++
		}
	}
	scale := encounterScale(r.Room, difficulty) * encounterGroupScale(alive, count)
	r.Enemies = nil
	for i := range count {
		id := d.Pool[r.randomInt(len(d.Pool))].ID
		boss := r.BossWave == 3
		if boss {
			id = r.WaveBossType
		}
		enemy := r.encounterEnemy(c, id, i, scale, boss)
		if r.BossWave > 0 {
			enemy.ID += fmt.Sprintf("_w%d", r.BossWave)
		}
		if boss {
			enemy.Boss, enemy.Label = r.WaveBoss, r.WaveBoss
		}
		r.Enemies = append(r.Enemies, enemy)
	}
}

func encounterScale(room int, difficulty string) float64 {
	scale := 1 + float64(room-1)*.08
	switch difficulty {
	case "faible":
		scale *= 0.8
	case "élevée":
		scale *= 1.4
	}
	return scale
}

func encounterGroupScale(players, enemies int) float64 {
	ratio := float64(max(1, players)) / float64(max(1, enemies))
	exponent := 0.85
	if ratio > 1 {
		exponent = 1.8
	}
	return min(1.8, max(0.3, math.Pow(ratio, exponent)))
}

func (r *expedition) encounterEnemy(c *catalog, id string, index int, scale float64, boss bool) *fighter {
	enemy := c.enemies[id].fighter(true)
	enemy.Kind = id
	enemy.ID = fmt.Sprintf("%s_%d_%d", id, r.Room, index)
	enemy.Shield = id == "GOBLIN"
	enemy.Mark = "ready"
	hp, damage := scale, scale
	if boss {
		enemy.Boss = c.dungeons[r.Dungeon].Boss.ID
		enemy.Label = enemy.Boss
		hp *= c.boss.HP
		damage *= c.boss.Damage
		enemy.Stats["Score"] = math.Round(enemy.Stats["Score"] * c.boss.Score)
	} else {
		name := c.enemyNames[id]
		// Keep cosmetic choices independent of seeded combat simulations.
		prefix := name.prefixes[rand.IntN(len(name.prefixes))]
		suffix := name.suffixes[rand.IntN(len(name.suffixes))]
		enemy.Label = prefix + " " + name.label + " " + suffix
	}
	enemy.Stats["MaxHP"] = math.Round(enemy.Stats["MaxHP"] * hp)
	enemy.Max = enemy.Stats.n("MaxHP")
	enemy.HP = enemy.Max
	for _, key := range []string{"DamageMin", "DamageMax"} {
		enemy.Stats[key] = math.Round(enemy.Stats[key] * damage)
	}
	return enemy
}

func (r *expedition) round() {
	r.Round++
	r.Index = 0
	r.Order = nil
	scores := map[string]float64{}
	add := func(token string, f *fighter) {
		if f == nil || f.HP <= 0 {
			return
		}
		f.TurnTaken = false
		f.BodyguardUsed = false
		speed := f.Stats["Speed"]
		if f.Slow > 0 {
			speed = max(0, speed-2)
			f.Slow--
		}
		roll := r.randomInt(6) + 1
		if f.Momentum {
			roll = max(roll, r.randomInt(6)+1)
			f.Momentum = false
		}
		scores[token] = speed + float64(roll)
		r.Order = append(r.Order, token)
	}
	for _, p := range r.Players {
		add("P:"+p.User, p)
		add("S:"+p.User, p.Summon)
	}
	for _, e := range r.Enemies {
		add("E:"+e.ID, e)
	}
	r.randomShuffle(len(r.Order), func(i, j int) { r.Order[i], r.Order[j] = r.Order[j], r.Order[i] })
	sort.SliceStable(r.Order, func(i, j int) bool { return scores[r.Order[i]] > scores[r.Order[j]] })
}

func (r *expedition) entity(token string) *fighter {
	if len(token) < 3 {
		return nil
	}
	if token[0] == 'E' {
		return r.enemy(token[2:])
	}
	p := r.player(token[2:])
	if p != nil && token[0] == 'S' {
		return p.Summon
	}
	return p
}

func (r *expedition) chance(n int64) bool {
	ok, _ := rollSucceeds(r.randomInt64(100), n)
	return ok
}

func (f *fighter) title() string {
	if f.User != "" {
		if f.Name == "" {
			return "Joueur"
		}
		return f.Name
	}
	return f.Label
}

func (r *expedition) hit(c *catalog, a, b *fighter, marked bool) bool {
	x, y := a.Stats, b.Stats
	target := b.title()
	if b.Kind != "" && b.Boss == "" {
		target = strings.ToLower(target)
	}
	if !r.chance(hitChance(x.n("Accuracy"), y.n("Dodge"))) {
		r.log("%s manque %s.", a.title(), target)
		return false
	}
	lo, hi, kind := x.n("DamageMin"), x.n("DamageMax"), a.Damage
	if marked {
		lo, hi, kind = 16, 19, "Dark"
	}
	raw := lo + r.randomInt64(hi-lo+1)
	crit := x.n("CritChance")
	if a.Ability == "ambush" && !b.TurnTaken {
		crit += 15
	}
	critical := !marked && r.chance(crit)
	if critical && a.Ability == "momentum" {
		a.Momentum = true
	}
	if a.Ability == "pack_hunt" {
		for _, e := range r.Enemies {
			if e != a && e.HP > 0 && e.Kind == "WOLF" {
				raw += 2
				break
			}
		}
	}
	soak, pen, bonus := y.n("Soak"), int64(0), int64(100)
	if b.Shield && kind != "Blunt" {
		soak += 3
	}
	b.Shield = false
	if a.Ability == "arcane_penetration" {
		pen = 1
	}
	if a.Ability == "deadeye" && y.n("Dodge") >= 30 {
		bonus = 110
	}
	mult := b.Mods[kind]
	if mult == 0 {
		mult = 1
	}
	typePercent := max(int64(1), int64(math.Round(mult*c.affinity(kind, b.Damage)*100)))
	result, err := calculateDamage(raw, critical, 170, typePercent, bonus, soak, pen)
	if err != nil {
		return false
	}
	removed := min(b.HP, result.damage)
	b.HP -= removed
	heal := int64(math.Round(float64(removed) * x["LifeDrain"]))
	if removed > 0 && a.Ability == "life_drain" {
		heal += 3
	}
	a.HP = min(a.Max, a.HP+heal)
	if removed > 0 && a.Ability == "sticky_residue" && r.chance(50) {
		b.Slow = 2
	}
	suffix := ""
	if critical {
		suffix = " (critique)"
	}
	r.log("%s frappe %s et inflige %d dégâts%s.", a.title(), target, removed, suffix)
	if b.HP > 0 {
		stun, _ := stunChance(x.n("Stun"), y.n("BaseStunResistance"), b.Resist)
		if r.chance(stun) {
			b.Stunned = true
			if a.Kind != "" && a.Owner == "" && b.User != "" {
				b.StunEvents++
				r.log("%s est étourdi !", b.title())
			}
		}
		return true
	}
	if b.User != "" {
		b.Dead = true
		b.Summon = nil
		delete(r.EscapeVotes, b.User)
		b.DeathRoom = int64(r.Room)
		r.log("%s est tombé.", b.title())
	} else if b.Owner == "" {
		owner := a
		if a.Owner != "" {
			owner = r.player(a.Owner)
		}
		owner.Kills[b.Kind]++
		if b.Boss == "" {
			r.Corpses = append(r.Corpses, b)
		}
		r.Gold += b.Stats.n("Score")
	}
	return false
}

func (r *expedition) enemyAction(c *catalog, e *fighter) {
	var target *fighter
	marked := e.Mark == "charged"
	if marked {
		target = r.entity(e.Target)
		e.Mark = "spent"
		e.Target = ""
		if target == nil || target.HP <= 0 {
			return
		}
	} else {
		var choices []*fighter
		for _, p := range r.Players {
			if !p.Dead {
				choices = append(choices, p)
			}
			if p.Summon != nil && p.Summon.HP > 0 {
				choices = append(choices, p.Summon)
			}
		}
		if len(choices) == 0 {
			return
		}
		target = choices[r.randomInt(len(choices))]
	}
	if target.User != "" {
		for _, p := range r.Players {
			if !p.Dead && p.Guard == target.User {
				target = p
				p.Guard = ""
				break
			}
		}
	}
	if r.hit(c, e, target, marked) && e.Kind == "LICH" && e.Mark == "ready" {
		e.Mark = "charged"
		e.Target = "P:" + target.User
		if target.Owner != "" {
			e.Target = "S:" + target.Owner
		}
		r.log("La liche marque sa cible.")
	}
}

func (r *expedition) check(c *catalog) {
	alive := false
	for _, p := range r.Players {
		if !p.Dead {
			alive = true
		}
	}
	if !alive {
		r.finish("team_wipe")
		return
	}
	for _, e := range r.Enemies {
		if e.HP > 0 {
			return
		}
	}
	if r.BossWave > 0 && r.BossWave < 3 {
		r.BossWave++
		r.spawnWave(c)
		r.log("Vague %d / 3", r.BossWave)
		r.round()
		return
	}
	r.Phase = "reward"
	r.Turn = ""
	if len(r.Map) > 0 {
		r.Map[r.CurrentRoom].Cleared = true
	}
	n := int64(r.Room)
	// Only treasure pays gold.
	firstEnemy := r.RoomFirstEnemy
	if firstEnemy == "" {
		firstEnemy = r.Enemies[0].Kind
	}
	material := map[string]string{"ASSASSIN": "AssassinSeal", "WOLF": "WolfPelt", "SLIME": "SlimeBall", "GOBLIN": "GoblinTooth", "LICH": "LichDust", "SUCCUBUS": "SuccubusHorn"}[firstEnemy]
	treasure := 25 + 5*n
	if len(r.Map) > 0 && r.Map[r.CurrentRoom].Treasure == "rare" {
		treasure *= 2
	}
	r.Loot = []rewardLoot{
		{Type: "Treasure", ID: fmt.Sprintf("treasure_%d", n), Room: n, Value: treasure},
		{Type: "Resource", ID: material, Room: n, Value: 10 + 2*n},
	}
	for _, p := range r.Players {
		p.Summon = nil
	}
	r.RunLoot = append(r.RunLoot, r.Loot...)
	r.Gold += r.Loot[0].Value
	r.log("Salle sécurisée.")
}

func (r *expedition) advance(c *catalog) {
	r.Turn = ""
	for r.Phase == "combat" {
		if r.Index >= len(r.Order) {
			r.round()
		}
		t := r.Order[r.Index]
		r.Index++
		f := r.entity(t)
		if f == nil || f.HP <= 0 {
			continue
		}
		f.TurnTaken = true
		f.Guard = ""
		if r.chance(f.Stats.n("RegenChance")) {
			f.HP = min(f.Max, f.HP+f.Stats.n("RegenValue"))
		}
		if f.Stunned {
			f.Stunned = false
			f.Resist = 50
			if f.Mark == "charged" {
				f.Mark = "spent"
				f.Target = ""
			}
		} else {
			switch t[0] {
			case 'P':
				r.Turn = t
				return
			case 'E':
				r.enemyAction(c, f)
			case 'S':
				for _, e := range r.Enemies {
					if e.HP > 0 {
						r.hit(c, f, e, false)
						break
					}
				}
			}
			f.Resist = 0
			r.check(c)
		}
		if t[0] == 'S' {
			f.Left--
			if f.Left == 0 {
				r.player(f.Owner).Summon = nil
			}
		}
	}
}

func (r *expedition) finish(reason string) { r.Phase = "ended"; r.End = reason; r.Turn = "" }

func (r *expedition) vote(uid string, yes bool) {
	r.EscapeVotes[uid] = yes
	eligible, voted, agree := 0, 0, 0
	for _, p := range r.Players {
		if p.Dead || !r.Connected[p.User] {
			continue
		}
		eligible++
		if v, ok := r.EscapeVotes[p.User]; ok {
			voted++
			if v {
				agree++
			}
		}
	}
	if agree*2 > eligible || voted == eligible && agree*2 == eligible && r.EscapeVotes[r.Leader] {
		r.finish("extracted")
	} else if voted == eligible {
		r.EscapeVotes = map[string]bool{}
		r.log("Extraction refusée.")
	}
}

func (r *expedition) act(c *catalog, uid string, a *account, cmd command) bool {
	p := r.player(uid)
	if p == nil || !r.Connected[uid] || r.Phase == "ended" {
		return false
	}
	target := r.player(cmd.Target)
	if r.Phase == "selection" {
		switch cmd.Type {
		case "start_solo":
			if len(r.Players) != 1 {
				return false
			}
			r.Leader = uid
			r.begin(c)
		case "leader":
			if target == nil {
				return false
			}
			r.LeaderVotes[uid] = cmd.Target
		case "select":
			return c.selectHero(p, cmd.Hero, a)
		case "ready", "unready":
			p.Ready = cmd.Type == "ready"
			if p.Ready && r.allReady() {
				r.begin(c)
			}
		default:
			return false
		}
		return true
	}
	if p.Dead {
		return false
	}
	switch cmd.Type {
	case "escape", "continue":
		r.vote(uid, cmd.Type == "escape")
		return true
	case "next_room":
		if r.Phase != "reward" || r.Leader != uid {
			return false
		}
		if len(r.Map) > 0 {
			if cmd.Target == "finish" && c.dungeons[r.Dungeon].Count > 0 && r.Map[r.BossRoom].Cleared {
				r.finish("victory")
				return true
			}
			target, err := strconv.Atoi(cmd.Target)
			if err != nil || target < 0 || target >= len(r.Map) || !slicesContains(r.Map[r.CurrentRoom].Neighbors, target) {
				return false
			}
			if target == r.BossRoom && c.dungeons[r.Dungeon].Count > 0 {
				for index, room := range r.Map {
					if index != r.BossRoom && !room.Cleared {
						return false
					}
				}
			}
			r.CurrentRoom = target
			r.enter(c)
			return true
		}
		if r.Room == c.dungeons[r.Dungeon].Count {
			r.finish("victory")
		} else {
			r.enter(c)
		}
		return true
	}
	if r.Phase != "combat" || r.Turn != "P:"+uid {
		return false
	}
	switch cmd.Type {
	case "attack":
		e := r.enemy(cmd.Target)
		if e == nil {
			return false
		}
		r.hit(c, p, e, false)
		r.check(c)
	case "bodyguard":
		if p.Ability != "bodyguard" || p.BodyguardUsed || target == nil || target == p || target.Dead {
			return false
		}
		p.Guard = cmd.Target
		p.BodyguardUsed = true
		return true
	case "potion":
		if p.Ability != "healing_potion" || p.PotionUsed || target == nil || target.Dead {
			return false
		}
		heal, err := potionHealing(target.Max, target.HP, 25)
		if err != nil || heal <= 0 {
			return false
		}
		target.HP += heal
		p.PotionUsed = true
		r.log("%s récupère %d PV.", target.title(), heal)
	case "reanimate":
		last := len(r.Corpses) - 1
		if p.Ability != "reanimate" || p.ReanimateUsed || p.Summon != nil || last < 0 {
			return false
		}
		s := *r.Corpses[last]
		r.Corpses = r.Corpses[:last]
		s.Stats = maps.Clone(s.Stats)
		s.Ability = ""
		s.Mark = ""
		s.Target = ""
		s.Shield = false
		s.Slow = 0
		for _, k := range []string{"MaxHP", "DamageMin", "DamageMax"} {
			s.Stats[k] = math.Round(s.Stats[k] / 2)
		}
		s.Max = s.Stats.n("MaxHP")
		s.HP = s.Max
		s.Owner = uid
		s.Left = 3
		s.Stunned = false
		s.Resist = 0
		p.Summon = &s
		p.ReanimateUsed = true
	default:
		return false
	}
	p.Resist = 0
	r.advance(c)
	return true
}
