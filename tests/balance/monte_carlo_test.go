package main

import (
	"encoding/json"
	"encoding/xml"
	"fmt"
	"maps"
	"math"
	"math/rand/v2"
	"os"
	"reflect"
	"sort"
	"strconv"
	"strings"
	"testing"
)

type balanceConfig struct {
	Samples    int               `json:"samples"`
	Seed       uint64            `json:"seed"`
	MaxActions int               `json:"maxActions"`
	Party      int               `json:"party"`
	Enemies    int               `json:"enemies"`
	Room       int               `json:"room"`
	Difficulty string            `json:"difficulty"`
	Boss       bool              `json:"boss"`
	Hero       string            `json:"hero,omitempty"`
	Team       []string          `json:"team,omitempty"`
	Enemy      string            `json:"enemy,omitempty"`
	Dungeon    string            `json:"dungeon,omitempty"`
	Gear       map[string]string `json:"gear"`
	Items      string            `json:"items"`
	TargetMin  float64           `json:"targetMin"`
	TargetMax  float64           `json:"targetMax"`
}

type balanceResult struct {
	Hero           string         `json:"hero"`
	Enemy          string         `json:"enemy"`
	Equipment      string         `json:"equipment"`
	ItemCounts     map[string]int `json:"itemCounts,omitempty"`
	Wins           int            `json:"wins"`
	Losses         int            `json:"losses"`
	Timeouts       int            `json:"timeouts"`
	WinRate        float64        `json:"winRateCompleted"`
	ConfidenceLow  float64        `json:"confidenceLow95"`
	ConfidenceHigh float64        `json:"confidenceHigh95"`
	MeanRounds     float64        `json:"meanRounds"`
	MeanActions    float64        `json:"meanPlayerActions"`
	MeanSurvivors  float64        `json:"meanSurvivorsOnWin"`
	Assessment     string         `json:"assessment"`
}

type balanceReport struct {
	Config  balanceConfig   `json:"config"`
	Results []balanceResult `json:"results"`
}

type balanceItemVariant struct {
	Name string
	Gear map[string]string
}

func balanceItemVariants(c *catalog, config balanceConfig) []balanceItemVariant {
	ids := make([]string, 0, len(c.items))
	for id := range c.items {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	variants := []balanceItemVariant{}
	for _, id := range ids {
		item := c.items[id]
		slot := item.Kind
		switch item.Kind {
		case "Weapon", "Armor", "Apparel":
		case "Artifact":
			slot = "Artifact1"
			if config.Gear[slot] != "" && config.Gear["Artifact2"] == "" {
				slot = "Artifact2"
			}
		default:
			continue
		}
		if config.Gear[slot] == id {
			continue
		}
		duplicate := false
		for currentSlot, equipped := range config.Gear {
			if currentSlot != slot && equipped == id {
				duplicate = true
				break
			}
		}
		if duplicate {
			continue
		}
		gear := maps.Clone(config.Gear)
		if gear == nil {
			gear = map[string]string{}
		}
		gear[slot] = id
		variants = append(variants, balanceItemVariant{Name: slot + ":" + id, Gear: gear})
	}
	return variants
}

func balanceConfigFromEnv() (balanceConfig, error) {
	config := balanceConfig{Samples: 1000, Seed: 42, MaxActions: 200, Party: 1, Enemies: 1,
		Room: 1, Difficulty: "moyenne", Gear: map[string]string{}, Items: "random", TargetMin: 0.35, TargetMax: 0.85}
	integers := []struct {
		name string
		dest *int
		min  int
		max  int
	}{
		{"BALANCE_SAMPLES", &config.Samples, 1, 1000000},
		{"BALANCE_MAX_ACTIONS", &config.MaxActions, 1, 10000},
		{"BALANCE_PARTY", &config.Party, 1, 4},
		{"BALANCE_ENEMIES", &config.Enemies, 1, 4},
		{"BALANCE_ROOM", &config.Room, 1, 1000},
	}
	for _, entry := range integers {
		if value := os.Getenv(entry.name); value != "" {
			parsed, err := strconv.Atoi(value)
			if err != nil || parsed < entry.min || parsed > entry.max {
				return config, fmt.Errorf("%s must be between %d and %d", entry.name, entry.min, entry.max)
			}
			*entry.dest = parsed
		}
	}
	if value := os.Getenv("BALANCE_SEED"); value != "" {
		seed, err := strconv.ParseUint(value, 10, 64)
		if err != nil {
			return config, fmt.Errorf("invalid BALANCE_SEED: %w", err)
		}
		config.Seed = seed
	}
	for _, entry := range []struct {
		name string
		dest *float64
	}{{"BALANCE_TARGET_MIN", &config.TargetMin}, {"BALANCE_TARGET_MAX", &config.TargetMax}} {
		if value := os.Getenv(entry.name); value != "" {
			parsed, err := strconv.ParseFloat(value, 64)
			if err != nil || math.IsNaN(parsed) || math.IsInf(parsed, 0) || parsed < 0 || parsed > 1 {
				return config, fmt.Errorf("%s must be between 0 and 1", entry.name)
			}
			*entry.dest = parsed
		}
	}
	if config.TargetMin > config.TargetMax {
		return config, fmt.Errorf("BALANCE_TARGET_MIN must not exceed BALANCE_TARGET_MAX")
	}
	if value := os.Getenv("BALANCE_DIFFICULTY"); value != "" {
		config.Difficulty = value
	}
	if config.Difficulty != "faible" && config.Difficulty != "moyenne" && config.Difficulty != "elevee" {
		return config, fmt.Errorf("BALANCE_DIFFICULTY must be faible, moyenne or elevee")
	}
	if value := os.Getenv("BALANCE_BOSS"); value != "" {
		boss, err := strconv.ParseBool(value)
		if err != nil {
			return config, fmt.Errorf("invalid BALANCE_BOSS: %w", err)
		}
		config.Boss = boss
	}
	config.Hero = os.Getenv("BALANCE_HERO")
	config.Enemy = os.Getenv("BALANCE_ENEMY")
	config.Dungeon = os.Getenv("BALANCE_DUNGEON")
	if value := os.Getenv("BALANCE_ITEMS"); value != "" {
		config.Items = value
	}
	if config.Items != "none" && config.Items != "random" && config.Items != "all" {
		return config, fmt.Errorf("BALANCE_ITEMS must be none, random or all")
	}
	if value := os.Getenv("BALANCE_TEAM"); value != "" {
		if config.Hero != "" || os.Getenv("BALANCE_PARTY") != "" {
			return config, fmt.Errorf("BALANCE_TEAM cannot be combined with BALANCE_HERO or BALANCE_PARTY")
		}
		for _, id := range strings.Split(value, ",") {
			id = strings.TrimSpace(id)
			if id == "" {
				return config, fmt.Errorf("BALANCE_TEAM contains an empty hero")
			}
			config.Team = append(config.Team, id)
		}
		if len(config.Team) > 4 {
			return config, fmt.Errorf("BALANCE_TEAM must contain one to four heroes")
		}
		config.Party = len(config.Team)
	}
	if value := os.Getenv("BALANCE_GEAR"); value != "" {
		if err := json.Unmarshal([]byte(value), &config.Gear); err != nil || config.Gear == nil {
			return config, fmt.Errorf("BALANCE_GEAR must be a JSON object of equipment slots and item IDs")
		}
	}
	return config, nil
}

func validateBalanceConfig(c *catalog, config balanceConfig) error {
	if config.Hero != "" && c.heroes[config.Hero].ID == "" {
		return fmt.Errorf("unknown hero %q", config.Hero)
	}
	for _, hero := range config.Team {
		if c.heroes[hero].ID == "" {
			return fmt.Errorf("unknown hero %q", hero)
		}
	}
	if config.Enemy != "" && c.enemies[config.Enemy].ID == "" {
		return fmt.Errorf("unknown enemy %q", config.Enemy)
	}
	if config.Dungeon != "" {
		if _, ok := c.dungeons[config.Dungeon]; !ok {
			return fmt.Errorf("unknown dungeon %q", config.Dungeon)
		}
		if config.Enemy != "" {
			return fmt.Errorf("BALANCE_ENEMY and BALANCE_DUNGEON cannot be combined")
		}
	}
	slots := map[string]string{"Weapon": "Weapon", "Armor": "Armor", "Apparel": "Apparel",
		"Artifact1": "Artifact", "Artifact2": "Artifact", "Artifact3": "Artifact"}
	seen := map[string]bool{}
	for slot, id := range config.Gear {
		kind, valid := slots[slot]
		if !valid || id == "" || c.items[id].Kind != kind || seen[id] {
			return fmt.Errorf("invalid or duplicate equipment %s=%s", slot, id)
		}
		seen[id] = true
	}
	for id, hero := range c.heroes {
		selected := config.Hero == "" || config.Hero == id
		if len(config.Team) > 0 {
			selected = false
			for _, teamHero := range config.Team {
				selected = selected || teamHero == id
			}
		}
		if selected && hero.artifactLimit() < 3 && config.Gear["Artifact3"] != "" {
			return fmt.Errorf("hero %s cannot use Artifact3", id)
		}
	}
	return nil
}

type balanceEncounter struct {
	win       bool
	timeout   bool
	rounds    int
	actions   int
	survivors int
}

func simulateBalance(c *catalog, config balanceConfig, heroID, enemyID string, random *rand.Rand) (balanceEncounter, error) {
	run := newRun("simulation", "dungeon_01", 0)
	if config.Dungeon != "" {
		run.Dungeon = config.Dungeon
	}
	run.random = random
	run.Phase = "combat"
	run.Room = config.Room
	account := newAccount()
	for index := 0; index < config.Party; index++ {
		playerHero := heroID
		if len(config.Team) > 0 {
			playerHero = config.Team[index]
		}
		account.Heroes[playerHero] = true
		account.Loadouts[playerHero] = config.Gear
		user := fmt.Sprintf("sim-%d", index)
		player := &fighter{User: user, Name: user}
		if !c.selectHero(player, playerHero, account) {
			return balanceEncounter{}, fmt.Errorf("cannot create hero %s", playerHero)
		}
		run.Players = append(run.Players, player)
		run.Connected[user] = true
	}
	difficulty := config.Difficulty
	if difficulty == "elevee" {
		difficulty = "élevée"
	}
	scale := encounterScale(config.Room, difficulty) * encounterGroupScale(config.Party, config.Enemies)
	for index := 0; index < config.Enemies; index++ {
		enemyType := enemyID
		if config.Dungeon != "" {
			pool := c.dungeons[config.Dungeon].Pool
			enemyType = pool[run.randomInt(len(pool))].ID
		}
		run.Enemies = append(run.Enemies,
			run.encounterEnemy(c, enemyType, index, scale, config.Boss && index == config.Enemies-1))
	}
	run.round()
	run.advance(c)
	result := balanceEncounter{}
	for run.Phase == "combat" && result.actions < config.MaxActions {
		player := run.entity(run.Turn)
		if player == nil || player.Dead {
			return result, fmt.Errorf("invalid current turn %q", run.Turn)
		}
		if player.Ability == "bodyguard" && !player.BodyguardUsed {
			var guarded *fighter
			for _, ally := range run.Players {
				if ally != player && !ally.Dead && (guarded == nil || ally.HP*guarded.Max < guarded.HP*ally.Max) {
					guarded = ally
				}
			}
			if guarded != nil {
				run.act(c, player.User, account, command{Type: "bodyguard", Target: guarded.User})
			}
		}
		action := command{Type: "attack"}
		if player.Ability == "healing_potion" && !player.PotionUsed {
			var target *fighter
			for _, ally := range run.Players {
				if !ally.Dead && ally.Max-ally.HP >= (ally.Max+3)/4 &&
					(target == nil || ally.HP*target.Max < target.HP*ally.Max) {
					target = ally
				}
			}
			if target != nil {
				action = command{Type: "potion", Target: target.User}
			}
		}
		if action.Type == "attack" && player.Ability == "reanimate" && !player.ReanimateUsed &&
			player.Summon == nil && len(run.Corpses) > 0 {
			action = command{Type: "reanimate"}
		}
		if action.Type == "attack" {
			for _, enemy := range run.Enemies {
				if enemy.HP > 0 {
					action.Target = enemy.ID
					break
				}
			}
		}
		if !run.act(c, player.User, account, action) {
			return result, fmt.Errorf("simulation action %s rejected", action.Type)
		}
		result.actions++
	}
	result.rounds = run.Round
	result.win = run.Phase == "reward"
	result.timeout = run.Phase == "combat"
	for _, player := range run.Players {
		if !player.Dead && player.HP > 0 {
			result.survivors++
		}
	}
	return result, nil
}

func wilson95(wins, total int) (float64, float64) {
	if total == 0 {
		return 0, 1
	}
	const z = 1.959963984540054
	n := float64(total)
	p := float64(wins) / n
	denominator := 1 + z*z/n
	center := (p + z*z/(2*n)) / denominator
	margin := z * math.Sqrt((p*(1-p)+z*z/(4*n))/n) / denominator
	return max(0, center-margin), min(1, center+margin)
}

func evaluateBalance(c *catalog, config balanceConfig, heroID, enemyID string) (balanceResult, error) {
	return evaluateBalanceItems(c, config, heroID, enemyID, nil)
}

func evaluateBalanceItems(c *catalog, config balanceConfig, heroID, enemyID string, variants []balanceItemVariant) (balanceResult, error) {
	result := balanceResult{Hero: heroID, Enemy: enemyID, Equipment: "base"}
	random := rand.New(rand.NewPCG(config.Seed, 1))
	itemRandom := rand.New(rand.NewPCG(config.Seed, 2))
	if len(variants) > 0 {
		result.Equipment = "objet aléatoire"
		result.ItemCounts = map[string]int{}
	}
	for index := 0; index < config.Samples; index++ {
		encounterConfig := config
		if len(variants) > 0 {
			variant := variants[itemRandom.IntN(len(variants))]
			encounterConfig.Gear = variant.Gear
			result.ItemCounts[variant.Name]++
		}
		encounter, err := simulateBalance(c, encounterConfig, heroID, enemyID, random)
		if err != nil {
			return result, err
		}
		result.MeanRounds += float64(encounter.rounds)
		result.MeanActions += float64(encounter.actions)
		switch {
		case encounter.win:
			result.Wins++
			result.MeanSurvivors += float64(encounter.survivors)
		case encounter.timeout:
			result.Timeouts++
		default:
			result.Losses++
		}
	}
	result.MeanRounds /= float64(config.Samples)
	result.MeanActions /= float64(config.Samples)
	if result.Wins > 0 {
		result.MeanSurvivors /= float64(result.Wins)
	}
	completed := result.Wins + result.Losses
	if completed > 0 {
		result.WinRate = float64(result.Wins) / float64(completed)
	}
	result.ConfidenceLow, result.ConfidenceHigh = wilson95(result.Wins, completed)
	result.Assessment = "dans la cible ou incertain"
	if result.Timeouts > 0 {
		result.Assessment = "inconclusif : combats interrompus"
	} else if result.ConfidenceHigh < config.TargetMin {
		result.Assessment = "sous la cible"
	} else if result.ConfidenceLow > config.TargetMax {
		result.Assessment = "au-dessus de la cible"
	}
	return result, nil
}

func TestMonteCarloReport(t *testing.T) {
	if os.Getenv("BALANCE_RUN") != "1" {
		t.Skip("set BALANCE_RUN=1 to run the balance simulations")
	}
	config, err := balanceConfigFromEnv()
	if err != nil {
		t.Fatal(err)
	}
	catalog, err := loadCatalog("../models")
	if err != nil {
		t.Fatal(err)
	}
	if err := validateBalanceConfig(catalog, config); err != nil {
		t.Fatal(err)
	}
	heroes, enemies := make([]string, 0, len(catalog.heroes)), make([]string, 0, len(catalog.enemies))
	if len(config.Team) > 0 {
		heroes = append(heroes, strings.Join(config.Team, "+"))
	} else {
		for id := range catalog.heroes {
			if config.Hero == "" || config.Hero == id {
				heroes = append(heroes, id)
			}
		}
	}
	if config.Dungeon != "" {
		enemies = append(enemies, config.Dungeon)
	} else {
		for id := range catalog.enemies {
			if config.Enemy == "" || config.Enemy == id {
				enemies = append(enemies, id)
			}
		}
	}
	sort.Strings(heroes)
	sort.Strings(enemies)
	variants := balanceItemVariants(catalog, config)
	report := balanceReport{Config: config, Results: make([]balanceResult, 0, len(heroes)*len(enemies))}
	fmt.Printf("Monte-Carlo : %d combats par combinaison, graine %d, groupe %d, ennemis %d, salle %d (%s), boss %t\n",
		config.Samples, config.Seed, config.Party, config.Enemies, config.Room, config.Difficulty, config.Boss)
	fmt.Printf("Cible indicative : %.0f-%.0f%% ; IC de Wilson à 95%% sur les combats terminés.\n", config.TargetMin*100, config.TargetMax*100)
	fmt.Printf("%-12s %-10s %-35s %9s %17s %7s %7s %s\n", "Héros", "Ennemi", "Équipement", "Victoires", "IC 95%", "Manches", "Limites", "Diagnostic")
	printResult := func(result balanceResult) {
		report.Results = append(report.Results, result)
		fmt.Printf("%-12s %-10s %-35s %8.1f%% %7.1f-%6.1f%% %7.1f %7d %s\n",
			result.Hero, result.Enemy, result.Equipment, 100*result.WinRate,
			100*result.ConfidenceLow, 100*result.ConfidenceHigh, result.MeanRounds, result.Timeouts, result.Assessment)
	}
	for _, hero := range heroes {
		for _, enemy := range enemies {
			result, err := evaluateBalance(catalog, config, hero, enemy)
			if err != nil {
				t.Fatal(err)
			}
			printResult(result)
			if config.Items == "random" && len(variants) > 0 {
				result, err = evaluateBalanceItems(catalog, config, hero, enemy, variants)
				if err != nil {
					t.Fatal(err)
				}
				printResult(result)
			} else if config.Items == "all" {
				for _, variant := range variants {
					variantConfig := config
					variantConfig.Gear = variant.Gear
					result, err = evaluateBalance(catalog, variantConfig, hero, enemy)
					if err != nil {
						t.Fatal(err)
					}
					result.Equipment = variant.Name
					printResult(result)
				}
			}
		}
	}
	if path := os.Getenv("BALANCE_OUTPUT"); path != "" {
		data, err := json.MarshalIndent(report, "", "  ")
		if err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, append(data, '\n'), 0o600); err != nil {
			t.Fatal(err)
		}
		fmt.Printf("Rapport JSON : %s\n", path)
	}
}

func TestMonteCarloDeterminism(t *testing.T) {
	first := &expedition{random: rand.New(rand.NewPCG(42, 17))}
	second := &expedition{random: rand.New(rand.NewPCG(42, 17))}
	for index := 0; index < 100; index++ {
		if first.randomInt64(100) != second.randomInt64(100) {
			t.Fatal("seeded sequences differ")
		}
	}
}

func TestMonteCarloSimulation(t *testing.T) {
	catalog, err := loadCatalog("../models")
	if err != nil {
		t.Fatal(err)
	}
	config := balanceConfig{Samples: 40, Seed: 42, MaxActions: 200, Party: 1, Enemies: 1,
		Room: 1, Difficulty: "moyenne", Gear: map[string]string{}, TargetMin: 0.35, TargetMax: 0.85}
	first, err := evaluateBalance(catalog, config, "ADVENTURER", "SLIME")
	if err != nil {
		t.Fatal(err)
	}
	second, err := evaluateBalance(catalog, config, "ADVENTURER", "SLIME")
	if err != nil || !reflect.DeepEqual(first, second) {
		t.Fatalf("simulation is not reproducible: %v", err)
	}
	if first.Wins+first.Losses+first.Timeouts != config.Samples || first.MeanRounds <= 0 {
		t.Fatalf("invalid results: %+v", first)
	}
	if first.ConfidenceLow > first.WinRate || first.ConfidenceHigh < first.WinRate {
		t.Fatalf("invalid confidence interval: %+v", first)
	}
	config.Samples = 5
	config.MaxActions = 1
	limited, err := evaluateBalance(catalog, config, "ADVENTURER", "LICH")
	if err != nil || limited.Timeouts != config.Samples || !strings.Contains(limited.Assessment, "inconclusif") {
		t.Fatalf("unfinished fights must be inconclusive: %+v, %v", limited, err)
	}
	config.MaxActions = 200
	config.Team = []string{"WARRIOR", "ALCHEMIST", "NECROMANCER"}
	config.Party = len(config.Team)
	config.Dungeon = "dungeon_04"
	config.Enemies = 3
	config.Boss = true
	if err := validateBalanceConfig(catalog, config); err != nil {
		t.Fatal(err)
	}
	group, err := evaluateBalance(catalog, config, strings.Join(config.Team, "+"), config.Dungeon)
	if err != nil || group.Wins+group.Losses+group.Timeouts != config.Samples {
		t.Fatalf("invalid team simulation: %+v, %v", group, err)
	}
	config.Gear = map[string]string{"Armor": "MilitiaSword"}
	if err := validateBalanceConfig(catalog, config); err == nil || !strings.Contains(err.Error(), "equipment") {
		t.Fatal("invalid equipment accepted")
	}
}

func TestMonteCarloItemVariants(t *testing.T) {
	catalog, err := loadCatalog("../models")
	if err != nil {
		t.Fatal(err)
	}
	config := balanceConfig{Hero: "WARRIOR", Gear: map[string]string{"Armor": "BronzeArmor"}}
	variants := balanceItemVariants(catalog, config)
	if len(variants) == 0 {
		t.Fatal("no equipment variants")
	}
	foundWeapon, foundArtifact := false, false
	for _, variant := range variants {
		candidate := config
		candidate.Gear = variant.Gear
		if err := validateBalanceConfig(catalog, candidate); err != nil {
			t.Fatalf("invalid variant %s: %v", variant.Name, err)
		}
		if variant.Gear["Weapon"] == "MilitiaSword" && variant.Gear["Armor"] == "BronzeArmor" {
			foundWeapon = true
		}
		if variant.Gear["Artifact1"] != "" && variant.Gear["Armor"] == "BronzeArmor" {
			foundArtifact = true
		}
	}
	if !foundWeapon || !foundArtifact {
		t.Fatal("weapon or artifact variants missing")
	}
	if len(config.Gear) != 1 || config.Gear["Armor"] != "BronzeArmor" {
		t.Fatal("base equipment was modified")
	}
	config.Samples, config.Seed, config.MaxActions = 100, 42, 200
	config.Party, config.Enemies, config.Room, config.Difficulty = 1, 1, 1, "moyenne"
	config.TargetMin, config.TargetMax = 0.35, 0.85
	first, err := evaluateBalanceItems(catalog, config, "WARRIOR", "GOBLIN", variants)
	if err != nil {
		t.Fatal(err)
	}
	second, err := evaluateBalanceItems(catalog, config, "WARRIOR", "GOBLIN", variants)
	if err != nil || !reflect.DeepEqual(first, second) {
		t.Fatalf("item sampling is not reproducible: %v", err)
	}
	count := 0
	for _, amount := range first.ItemCounts {
		count += amount
	}
	if count != config.Samples || len(first.ItemCounts) < 2 {
		t.Fatalf("invalid sampled item counts: %+v", first.ItemCounts)
	}
	config.Samples = 1
	for heroID := range catalog.heroes {
		config.Hero = heroID
		for _, variant := range variants {
			candidate := config
			candidate.Gear = variant.Gear
			if err := validateBalanceConfig(catalog, candidate); err != nil {
				t.Fatalf("invalid equipment %s for %s: %v", variant.Name, heroID, err)
			}
			result, err := evaluateBalance(catalog, candidate, heroID, "GOBLIN")
			if err != nil || result.Wins+result.Losses+result.Timeouts != 1 {
				t.Fatalf("equipment %s for %s: %+v, %v", variant.Name, heroID, result, err)
			}
		}
	}
}

func TestMonteCarloModelAttackMeans(t *testing.T) {
	catalog, err := loadCatalog("../models")
	if err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile("../models/entities/ennemies.xml")
	if err != nil {
		t.Fatal(err)
	}
	var document struct {
		Attackers []struct {
			ID      string `xml:"id,attr"`
			Targets []struct {
				ID   string  `xml:"enemy,attr"`
				Mean float64 `xml:"mean,attr"`
			} `xml:"Against"`
		} `xml:"MatchupChecks>AttackMeans>Attacker"`
	}
	if err := xml.Unmarshal(data, &document); err != nil {
		t.Fatal(err)
	}
	if len(document.Attackers) != len(catalog.heroes) {
		t.Fatal("missing hero matchup references")
	}
	for _, attacker := range document.Attackers {
		heroID := strings.ToUpper(attacker.ID)
		if catalog.heroes[heroID].ID == "" || len(attacker.Targets) != len(catalog.enemies) {
			t.Fatalf("invalid matchup references for %s", attacker.ID)
		}
		hero := catalog.heroes[heroID].fighter(false)
		for _, target := range attacker.Targets {
			if catalog.enemies[target.ID].ID == "" {
				t.Fatalf("unknown enemy %s", target.ID)
			}
			enemy := catalog.enemies[target.ID].fighter(true)
			hit := hitChance(hero.Stats.n("Accuracy"), enemy.Stats.n("Dodge"))
			crit := hero.Stats.n("CritChance")
			bonus, penetration := int64(100), int64(0)
			if hero.Ability == "deadeye" && enemy.Stats.n("Dodge") >= 30 {
				bonus = 110
			}
			if hero.Ability == "arcane_penetration" {
				penetration = 1
			}
			modifier := enemy.Mods[hero.Damage]
			if modifier == 0 {
				modifier = 1
			}
			percent := max(int64(1), int64(math.Round(modifier*catalog.affinity(hero.Damage, enemy.Damage)*100)))
			weightedDamage := int64(0)
			minimum, maximum := hero.Stats.n("DamageMin"), hero.Stats.n("DamageMax")
			for damage := minimum; damage <= maximum; damage++ {
				normal, normalErr := calculateDamage(damage, false, 170, percent, bonus, enemy.Stats.n("Soak"), penetration)
				critical, criticalErr := calculateDamage(damage, true, 170, percent, bonus, enemy.Stats.n("Soak"), penetration)
				if normalErr != nil || criticalErr != nil {
					t.Fatalf("invalid damage for %s against %s", heroID, target.ID)
				}
				weightedDamage += (100-crit)*normal.damage + crit*critical.damage
			}
			denominator := (maximum - minimum + 1) * 10000
			cents := (weightedDamage*hit*100 + denominator/2) / denominator
			if cents != int64(math.Round(target.Mean*100)) {
				t.Errorf("%s against %s: model %.2f, calculated %.2f", heroID, target.ID, target.Mean, float64(cents)/100)
			}
		}
	}
}

func TestMonteCarloConfig(t *testing.T) {
	for _, name := range []string{"BALANCE_SAMPLES", "BALANCE_SEED", "BALANCE_MAX_ACTIONS", "BALANCE_PARTY",
		"BALANCE_ENEMIES", "BALANCE_ROOM", "BALANCE_DIFFICULTY", "BALANCE_BOSS", "BALANCE_HERO", "BALANCE_ENEMY",
		"BALANCE_DUNGEON", "BALANCE_TEAM", "BALANCE_GEAR", "BALANCE_ITEMS", "BALANCE_TARGET_MIN", "BALANCE_TARGET_MAX"} {
		t.Setenv(name, "")
	}
	for _, entry := range []struct{ name, value string }{
		{"BALANCE_SAMPLES", "0"}, {"BALANCE_PARTY", "5"}, {"BALANCE_SEED", "-1"},
		{"BALANCE_TARGET_MIN", "NaN"}, {"BALANCE_GEAR", "[]"}, {"BALANCE_DIFFICULTY", "invalid"}, {"BALANCE_ITEMS", "invalid"},
	} {
		t.Run(entry.name, func(t *testing.T) {
			t.Setenv(entry.name, entry.value)
			if _, err := balanceConfigFromEnv(); err == nil {
				t.Fatalf("%s=%s should be rejected", entry.name, entry.value)
			}
		})
	}
	low, high := wilson95(0, 0)
	if low != 0 || high != 1 {
		t.Fatal("empty confidence interval should be inconclusive")
	}
	low, high = wilson95(100, 100)
	if low < 0.96 || low > 0.97 || high < 0.999 {
		t.Fatalf("unexpected Wilson interval: %f..%f", low, high)
	}
}
