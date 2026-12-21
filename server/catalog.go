package main

import (
	"encoding/xml"
	"fmt"
	"maps"
	"math"
	"os"
	"slices"
	"strconv"
	"strings"
)

type attrID struct {
	ID string `xml:"id,attr"`
}

type ref struct {
	ID  string `xml:"ref,attr"`
	Qty int    `xml:"quantity,attr"`
}

type value struct {
	XMLName xml.Name
	Number  float64 `xml:",chardata"`
}

type modifier struct {
	Kind  string  `xml:"damageType,attr"`
	Value float64 `xml:"value,attr"`
}

type price struct {
	Gold      int64 `xml:"amount,attr"`
	Materials []ref `xml:"Material"`
}

type model struct {
	attrID
	Profile  string `xml:"equipmentProfile,attr"`
	Vendor   string `xml:"vendor,attr"`
	Kind     string `xml:"type,attr"`
	Value    int64  `xml:"value,attr"`
	Damage   string `xml:"damageType,attr"`
	Default  bool   `xml:"unlockedByDefault,attr"`
	Ability  attrID `xml:"Ability"`
	Starting []ref  `xml:"StartingEquipment>Item"`
	Stats    struct {
		Values []value `xml:",any"`
	} `xml:"Stats"`
	Effects struct {
		Values []value `xml:",any"`
	} `xml:"Effects"`
	Mods  []modifier `xml:"Modifiers>Modifier"`
	Price *price     `xml:"Cost"`
}

type condition struct {
	XMLName  xml.Name
	Kind     string      `xml:"type,attr"`
	Target   string      `xml:"target,attr"`
	Minimum  int         `xml:"minimum,attr"`
	Children []condition `xml:",any"`
}

type dungeon struct {
	attrID
	Transport string `xml:"transportId,attr"`
	Rooms     string `xml:"rooms,attr"`
	Count     int
	Pool      []ref       `xml:"Enemies>Enemy"`
	Boss      dungeonBoss `xml:"Boss"`
	Unlock    condition   `xml:"UnlockConditions"`
}

type dungeonBoss struct {
	ID     string `xml:"id,attr"`
	Enemy  string `xml:"enemy,attr"`
	Cyclic bool   `xml:"cyclic,attr"`
}

type tier struct {
	ID     string  `xml:"id,attr"`
	HP     float64 `xml:"hp,attr"`
	Damage float64 `xml:"damage,attr"`
	Score  float64 `xml:"score,attr"`
}

type enemyLabel struct {
	attrID
	Label string `xml:"label,attr"`
}

type enemyName struct {
	label              string
	prefixes, suffixes []string
}

type catalog struct {
	enemyNames             map[string]enemyName
	order                  []string
	boss                   tier
	bosses                 []dungeonBoss
	heroes, enemies, items map[string]model
	dungeons               map[string]dungeon
	affinities             map[string]map[string]float64
}

func loadCatalog(root string) (*catalog, error) {
	c := &catalog{heroes: map[string]model{}, enemies: map[string]model{}, items: map[string]model{}, dungeons: map[string]dungeon{}}
	read := func(name string, v any) error {
		data, err := os.ReadFile(root + "/" + name + ".xml")
		if err != nil {
			return err
		}
		return xml.Unmarshal(data, v)
	}
	var damageTypes struct {
		Entries []struct {
			ID      string `xml:"id,attr"`
			Effects []struct {
				Target     string  `xml:"against,attr"`
				Multiplier float64 `xml:"multiplier,attr"`
			} `xml:"Effectiveness"`
		} `xml:"DamageType"`
	}
	if err := read("damage_types", &damageTypes); err != nil {
		return nil, err
	}
	c.affinities = map[string]map[string]float64{}
	for _, entry := range damageTypes.Entries {
		if entry.ID == "" || c.affinities[entry.ID] != nil {
			return nil, fmt.Errorf("invalid damage type %q", entry.ID)
		}
		c.affinities[entry.ID] = map[string]float64{}
		for _, effect := range entry.Effects {
			if effect.Target == "" || effect.Multiplier < 0.01 || effect.Multiplier > 10 || math.IsNaN(effect.Multiplier) || math.IsInf(effect.Multiplier, 0) || math.Abs(effect.Multiplier*100-math.Round(effect.Multiplier*100)) > 1e-8 || c.affinities[entry.ID][effect.Target] != 0 {
				return nil, fmt.Errorf("invalid damage affinity %s against %s", entry.ID, effect.Target)
			}
			c.affinities[entry.ID][effect.Target] = effect.Multiplier
		}
	}
	if len(c.affinities) == 0 {
		return nil, fmt.Errorf("missing damage types")
	}
	for _, targets := range c.affinities {
		for target := range targets {
			if c.affinities[target] == nil {
				return nil, fmt.Errorf("unknown damage type %s", target)
			}
		}
	}
	var tiers struct {
		Entries []tier `xml:"Tier"`
	}
	if err := read("tier", &tiers); err != nil {
		return nil, err
	}
	for _, t := range tiers.Entries {
		if t.ID == "Boss" {
			c.boss = t
		}
	}
	if c.boss.HP <= 0 || c.boss.Damage <= 0 {
		return nil, fmt.Errorf("missing Boss tier")
	}
	for _, file := range []string{"entities/heroes", "entities/ennemies", "items/weapon", "items/armor", "items/apparel", "items/resource", "items/artifact"} {
		var doc struct {
			Heroes  []model `xml:"Hero"`
			Enemies []model `xml:"Enemy"`
			Items   []model `xml:"Item"`
		}
		if err := read(file, &doc); err != nil {
			return nil, err
		}
		for _, m := range doc.Heroes {
			c.heroes[m.ID] = m
			if !m.Default {
				c.order = append(c.order, m.ID)
			}
		}
		for _, m := range doc.Enemies {
			c.enemies[m.ID] = m
		}
		for _, m := range doc.Items {
			c.items[m.ID] = m
		}
	}
	var names struct {
		Male           []enemyLabel `xml:"EnemiesByGender>Male>Enemy"`
		Female         []enemyLabel `xml:"EnemiesByGender>Female>Enemy"`
		MalePrefixes   []string     `xml:"Common>Prefixes>Male>Word"`
		FemalePrefixes []string     `xml:"Common>Prefixes>Female>Word"`
		MaleSuffixes   []string     `xml:"Common>Suffixes>Male>Word"`
		FemaleSuffixes []string     `xml:"Common>Suffixes>Female>Word"`
	}
	if err := read("enemy_names", &names); err != nil {
		return nil, err
	}
	c.enemyNames = make(map[string]enemyName)
	addNames := func(entries []enemyLabel, prefixes, suffixes []string) error {
		for _, entry := range entries {
			id := strings.ToUpper(entry.ID)
			if c.enemies[id].ID == "" || c.enemyNames[id].label != "" || entry.Label == "" || len(prefixes) == 0 || len(suffixes) == 0 {
				return fmt.Errorf("invalid enemy name for %q", id)
			}
			c.enemyNames[id] = enemyName{entry.Label, prefixes, suffixes}
		}
		return nil
	}
	if err := addNames(names.Male, names.MalePrefixes, names.MaleSuffixes); err != nil {
		return nil, err
	}
	if err := addNames(names.Female, names.FemalePrefixes, names.FemaleSuffixes); err != nil {
		return nil, err
	}
	if len(c.enemyNames) != len(c.enemies) {
		return nil, fmt.Errorf("missing enemy names")
	}
	var doc struct {
		Entries []dungeon `xml:"Dungeon"`
	}
	if err := read("dungeons", &doc); err != nil {
		return nil, err
	}
	for _, d := range doc.Entries {
		d.Count, _ = strconv.Atoi(d.Rooms)
		if len(d.Pool) == 0 || d.Transport == "" || d.Count <= 0 && d.Rooms != "infinite" {
			return nil, fmt.Errorf("invalid dungeon %s", d.ID)
		}
		for _, e := range d.Pool {
			if c.enemies[e.ID].ID == "" {
				return nil, fmt.Errorf("unknown enemy %s", e.ID)
			}
		}
		if d.Boss.ID == "" || d.Boss.Cyclic != (d.Count == 0) ||
			(!d.Boss.Cyclic && c.enemies[d.Boss.Enemy].ID == "") ||
			(d.Boss.Cyclic && d.Boss.Enemy != "") {
			return nil, fmt.Errorf("invalid boss for dungeon %s", d.ID)
		}
		if !d.Boss.Cyclic {
			c.bosses = append(c.bosses, d.Boss)
		}
		c.dungeons[d.Transport] = d
	}
	if !c.heroes["ADVENTURER"].Default || len(c.dungeons) == 0 || len(c.bosses) == 0 {
		return nil, fmt.Errorf("incomplete V3 catalog")
	}
	return c, nil
}

func (c *catalog) affinity(attack, defense string) float64 {
	if multiplier := c.affinities[attack][defense]; multiplier > 0 {
		return multiplier
	}
	return 1
}

type stats map[string]float64

func (s stats) n(key string) int64 { return int64(math.Round(s[key])) }

func chanceStat(k string) bool {
	switch k {
	case "Accuracy", "RegenChance", "Dodge", "Stun", "CritChance", "BaseStunResistance":
		return true
	}
	return false
}

func (m model) fighter(enemy bool) *fighter {
	f := &fighter{Stats: stats{}, Mods: stats{}, Damage: m.Damage, Ability: m.Ability.ID}
	for _, v := range m.Stats.Values {
		k := v.XMLName.Local
		x := v.Number
		if enemy && chanceStat(k) {
			x = math.Round(x * 100)
		}
		f.Stats[k] = x
	}
	for _, v := range m.Mods {
		f.Mods[v.Kind] = v.Value
	}
	f.Max = f.Stats.n("MaxHP")
	f.HP = f.Max
	return f
}

func (f *fighter) applyItem(item model, sign float64) {
	if item.Kind == "Weapon" {
		f.Damage = item.Damage
	}
	for _, v := range item.Effects.Values {
		k, x := v.XMLName.Local, v.Number
		if k == "Speed" {
			f.Stats[k] *= math.Pow(1+x, sign)
			continue
		}
		if chanceStat(k) {
			x = math.Round(x * 100)
		}
		f.Stats[k] += x * sign
	}
	for _, v := range item.Mods {
		base := f.Mods[v.Kind]
		if base == 0 {
			base = 1
		}
		f.Mods[v.Kind] = max(.01, base+v.Value*sign)
	}
}

func (c *catalog) selectHero(p *fighter, id string, a *account) bool {
	m, ok := c.heroes[id]
	if !ok || !m.Default && !a.Heroes[id] {
		return false
	}
	f := m.fighter(false)
	f.User = p.User
	f.Name = p.Name
	f.Hero = id
	f.Kills = map[string]int{}
	f.Gear = maps.Clone(a.Loadouts[id])
	if f.Gear == nil {
		f.Gear = map[string]string{}
	}
	if w := f.Gear["Weapon"]; w != "" {
		for _, r := range m.Starting {
			if i := c.items[r.ID]; i.Kind == "Weapon" {
				f.applyItem(i, -1)
			}
		}
		f.applyItem(c.items[w], 1)
	}
	// The third artifact is optional for Flexible and absent on dual wielders.
	if m.artifactLimit() == 2 {
		delete(f.Gear, "Artifact3")
	}
	for _, slot := range []string{"Armor", "Apparel", "Artifact1", "Artifact2", "Artifact3"} {
		if id := f.Gear[slot]; id != "" {
			f.applyItem(c.items[id], 1)
		}
	}
	// Some outfits raise the minimum more than the maximum.
	f.Stats["DamageMax"] = max(f.Stats["DamageMin"], f.Stats["DamageMax"])
	f.Max = f.Stats.n("MaxHP")
	f.HP = f.Max
	*p = *f
	return true
}

type account struct {
	Wallet        int64                        `json:"wallet"`
	Best          int                          `json:"best_floor"`
	Games         int                          `json:"games"`
	Wins          int                          `json:"wins"`
	Inventory     map[string]int               `json:"merchant_inventory"`
	LegacyGear    map[string]string            `json:"equipment,omitempty"`
	Loadouts      map[string]map[string]string `json:"equipmentByHero"`
	SelectedHero  string                       `json:"selectedHero"`
	migratedGear  bool
	migratedKills bool
	Completed     map[string]bool `json:"completed"`
	Kills         map[string]int  `json:"kills"`
	Resources     map[string]int  `json:"resources"`
	Crafted       map[string]int  `json:"crafted"`
	Levels        map[string]int  `json:"equipmentLevels"`
	Bosses        map[string]int  `json:"flawlessBosses"`
	BossKills     int             `json:"bossKills"`
	Heroes        map[string]bool `json:"heroes"`
	Artifacts     int             `json:"distinctArtifacts"`
	AcquiredGear  map[string]bool `json:"acquiredGear,omitempty"`
	Flawless      int             `json:"flawlessExpeditions"`
	Treasure      int64           `json:"treasureGold"`
}

func newAccount() *account {
	return &account{Inventory: map[string]int{}, Loadouts: map[string]map[string]string{}, SelectedHero: "ADVENTURER", Completed: map[string]bool{}, Kills: map[string]int{}, Resources: map[string]int{}, Crafted: map[string]int{}, Levels: map[string]int{}, Bosses: map[string]int{}, Heroes: map[string]bool{"ADVENTURER": true}}
}

func (q condition) met(a *account) bool {
	t := q.Target
	var n int
	switch q.XMLName.Local {
	case "Any":
		for _, v := range q.Children {
			if v.met(a) {
				return true
			}
		}
		return false
	case "All", "UnlockConditions":
		for _, v := range q.Children {
			if !v.met(a) {
				return false
			}
		}
		return true
	case "Condition":
		switch q.Kind {
		case "enemyKills":
			n = a.Kills[t]
		case "dungeonCompleted":
			if a.Completed[t] {
				n = 1
			}
		case "completedDungeons":
			n = len(a.Completed)
		case "resourceCollected":
			n = a.Resources[t]
		case "crafted":
			n = a.Crafted[t]
		case "treasureGold":
			return a.Treasure >= int64(q.Minimum)
		case "flawlessExpeditions":
			n = a.Flawless
		case "unlockedHeroes":
			n = len(a.Heroes)
		case "distinctArtifacts":
			n = a.Artifacts
		case "bossDefeatedAllAlive":
			n = a.Bosses[t]
		case "bossKills":
			n = a.BossKills
		case "equipmentLevel":
			n = a.Levels[t]
			if t == "any" {
				n = max(a.Levels["weapon"], a.Levels["armor"], a.Levels["apparel"], a.Levels["artifact"])
			}
		default:
			return false
		}
	default:
		return false
	}
	return n >= q.Minimum
}

func (m model) vendor() string {
	switch m.Vendor {
	case "merchant":
		return "Merchant"
	case "blacksmith":
		return "Blacksmith"
	case "cagliostro_black_market":
		return "BlackMarket"
	}
	switch m.Kind {
	case "Weapon", "Armor":
		return "Blacksmith"
	case "Artifact", "Apparel":
		return "BlackMarket"
	case "Resource":
		switch m.ID {
		case "IronIngot", "ObsidianShard", "MithrilIngot", "DragonScale", "SteelIngot", "BronzeIngot":
			return "Blacksmith"
		case "SlimeBall", "Cloth", "SilkThread", "WolfPelt", "GoblinTooth", "WolfFang", "Leather", "Timber":
			return "Merchant"
		default:
			return "BlackMarket"
		}
	}
	return ""
}

func (m model) artifactLimit() int {
	if m.Profile == "FLEXIBLE" || m.Profile == "SINGLE_WEAPON" {
		return 3
	}
	return 2
}

// Give each already unlocked hero an independent copy of the old shared outfit.
func (c *catalog) migrateGear(a *account) {
	if a.LegacyGear == nil {
		return
	}
	for hero, unlocked := range a.Heroes {
		if !unlocked || a.Loadouts[hero] != nil {
			continue
		}
		slots := maps.Clone(a.LegacyGear)
		if c.heroes[hero].artifactLimit() == 2 {
			delete(slots, "Artifact3")
		}
		a.Loadouts[hero] = slots
	}
	a.LegacyGear = nil
	a.migratedGear = true
}

func setArtifact(gear map[string]string, limit int, id string, wear bool) bool {
	slots := []string{"Artifact1", "Artifact2", "Artifact3"}[:limit]
	empty := ""
	for i, slot := range slots {
		if gear[slot] == id {
			if wear {
				return true
			}
			delete(gear, slot)
			for j := i + 1; j < len(slots); j++ {
				if gear[slots[j]] != "" {
					gear[slot] = gear[slots[j]]
					delete(gear, slots[j])
					slot = slots[j]
				}
			}
			return true
		}
		if empty == "" && gear[slot] == "" {
			empty = slot
		}
	}
	if wear && empty != "" {
		gear[empty] = id
		return true
	}
	return false
}

func purchaseQuantity(quantity int) int {
	if quantity == 0 {
		return 1
	}
	return quantity
}

const maxInventoryCount = 9007199254740991

func (c *catalog) shop(a *account, m model, cmd command) bool {
	id, k := m.ID, m.Kind
	gear := k == "Weapon" || k == "Armor" || k == "Apparel" || k == "Artifact"
	if cmd.Type == "shop_hero" || cmd.Type == "equip" || cmd.Type == "unequip" {
		hero := cmd.Hero
		if hero == "" && cmd.Type != "shop_hero" {
			hero = a.SelectedHero
		}
		model, ok := c.heroes[hero]
		if !ok || !a.Heroes[hero] {
			return false
		}
		if cmd.Type == "shop_hero" {
			a.SelectedHero = hero
			return true
		}
		if !gear || a.Inventory[id] < 1 {
			return false
		}
		slots := a.Loadouts[hero]
		if slots == nil {
			slots = map[string]string{}
		}
		if cmd.Slot != "" {
			if cmd.Type != "equip" {
				return false
			}
			if k == "Artifact" {
				allowed := []string{"Artifact1", "Artifact2", "Artifact3"}[:model.artifactLimit()]
				if !slices.Contains(allowed, cmd.Slot) {
					return false
				}
				for _, slot := range allowed {
					if slot != cmd.Slot && slots[slot] == id {
						delete(slots, slot)
					}
				}
			} else if cmd.Slot != k {
				return false
			}
			slots[cmd.Slot] = id
		} else if k == "Artifact" {
			if !setArtifact(slots, model.artifactLimit(), id, cmd.Type == "equip") {
				return false
			}
		} else if cmd.Type == "equip" {
			slots[k] = id
		} else if slots[k] == id {
			delete(slots, k)
		} else {
			return false
		}
		a.Loadouts[hero] = slots
		return true
	}
	if cmd.Type == "sell" {
		if !gear || m.vendor() == "" || cmd.Vendor == "" || cmd.Vendor == "Profile" ||
			!slices.Contains([]string{"Blacksmith", "BlackMarket", "Merchant"}, cmd.Vendor) ||
			a.Inventory[id] != 1 || m.Value < 0 || a.Wallet > math.MaxInt64-m.Value {
			return false
		}
		if a.AcquiredGear == nil {
			a.AcquiredGear = map[string]bool{}
			for owned, count := range a.Inventory {
				if count > 0 {
					a.AcquiredGear[owned] = true
				}
			}
		}
		for _, slots := range a.Loadouts {
			for slot, equipped := range slots {
				if equipped == id {
					delete(slots, slot)
				}
			}
		}
		delete(a.Inventory, id)
		a.Wallet += m.Value
		return true
	}
	p := m.Price
	qty := purchaseQuantity(cmd.Quantity)
	if cmd.Type != "buy" || p == nil || m.vendor() == "" || cmd.Vendor != m.vendor() ||
		(qty != 1 && qty != 5 && qty != 10) || k != "Resource" && qty != 1 ||
		p.Gold < 0 || p.Gold > math.MaxInt64/int64(qty) || p.Gold*int64(qty) > a.Wallet ||
		k != "Resource" && a.Inventory[id] > 0 ||
		a.Inventory[id] < 0 || a.Inventory[id] > maxInventoryCount-qty ||
		k == "Resource" && (a.Resources[id] < 0 || a.Resources[id] > maxInventoryCount-qty) {
		return false
	}
	for _, r := range p.Materials {
		if r.Qty <= 0 || r.Qty > math.MaxInt/qty || a.Inventory[r.ID] < r.Qty*qty {
			return false
		}
	}
	for _, r := range p.Materials {
		a.Inventory[r.ID] -= r.Qty * qty
	}
	a.Wallet -= p.Gold * int64(qty)
	a.Inventory[id] += qty
	if k == "Resource" {
		a.Resources[id] += qty
	}
	previouslyAcquired := a.AcquiredGear[id]
	if a.AcquiredGear != nil && gear {
		a.AcquiredGear[id] = true
	}
	if k == "Artifact" && !previouslyAcquired {
		a.Artifacts++
	}
	if gear && len(p.Materials) > 0 && !previouslyAcquired {
		key := strings.ToLower(k)
		a.Crafted[key]++
		a.Levels[key] = a.Crafted[key]
	}
	return true
}
