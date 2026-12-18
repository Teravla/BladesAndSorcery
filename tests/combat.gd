extends SceneTree

const Adventure = preload("res://core/adventure.gd")
const Actors = preload("res://core/actors.gd")
const Store = preload("res://core/store.gd")
const Skills = preload("res://core/skills.gd")


func _initialize() -> void:
	quit(1)
	assert(Actors.ENEMIES.Lich.max_hp == 150)
	assert(Actors.ENEMIES.Lich.damage_min == 15 and Actors.ENEMIES.Lich.damage_max == 25)
	var game := Adventure.new()
	game.rng.seed = 12345
	var warrior := game.preview("Warrior", "Standard", "RingOfVigor", {})
	assert(warrior.hp == 125 and warrior.max_hp == 125 and warrior.damage_type == "Blunt")
	assert(warrior.damage_min == 14 and warrior.damage_max == 19)
	assert(warrior.modifiers.Cut == 1.0 and warrior.modifiers.Magical == 1.3)
	var brave := game.preview("Warrior", "Brave", "RingOfVigor", {})
	assert(brave.hp == 130 and brave.damage_min == 15 and brave.damage_max == 22)
	assert(is_equal_approx(brave.accuracy, 0.95) and brave.regen_value == 9)
	var cautious := game.preview("Rogue", "Cautious", "", {})
	assert(cautious.max_hp == 96 and cautious.regen_value == 8)
	var mage := game.preview("Sorcerer", "Impulsive", "", {"GlobalHeroHPModifier": 2.0})
	assert(mage.max_hp == 150 and mage.damage_type == "Magical")
	assert(is_equal_approx(mage.life_drain, 0.05))

	for kind in Actors.ENEMIES:
		for tier in Actors.TIERS:
			game.rng.seed = 12345
			var base := Actors.enemy(kind, tier, 1, {"EnableRoomScaling": false}, game.rng)
			game.rng.seed = 12345
			var scaled := Actors.enemy(kind, tier, 200, {}, game.rng)
			assert(scaled.max_hp == base.max_hp + 200 and scaled.soak == base.soak + 10)
			assert(scaled.personality == base.personality and scaled.name == base.name)
			assert(is_equal_approx(scaled.stun, base.stun + 0.1))
			var previous := base.max_hp as int
			for room in range(1, 201):
				game.rng.seed = 12345
				var next := Actors.enemy(kind, tier, room, {}, game.rng)
				assert(next.max_hp > previous)
				previous = next.max_hp
			game.rng.seed = 12345
			assert(Actors.enemy(kind, tier, 200, {"DangerLimit": 10}, game.rng).max_hp == base.max_hp + 10)

	# Les nouvelles parties progressent sans rupture et respectent le plafond.
	for kind in Actors.ENEMIES:
		for tier in Actors.TIERS:
			var previous := {}
			for room in range(1, 201):
				game.rng.seed = 12345
				var current := Actors.enemy(kind, tier, room, {}, game.rng, true)
				if not previous.is_empty():
					for key in ["max_hp", "damage_min", "damage_max", "soak", "regen_value"]:
						assert(current[key] >= previous[key])
				previous = current
			game.rng.seed = 12345
			var capped := Actors.enemy(kind, tier, 200, {"DangerLimit": 10}, game.rng, true)
			game.rng.seed = 12345
			var at_cap := Actors.enemy(kind, tier, 10, {"DangerLimit": 10}, game.rng, true)
			assert(capped == at_cap)
	for room in [1, 30, 100, 200]:
		var weak := 0
		var strong := 0
		for i in 10000:
			var tier := Actors.tier_for_room((i + 0.5) / 10000.0, room, {})
			weak += int(tier == "Weak")
			strong += int(tier == "Strong")
		assert(weak == roundi(maxf(0.0, 0.3 - room * 0.003) * 10000))
		assert(strong == roundi(minf(0.8, 0.2 + room * 0.0045) * 10000))
	assert(Actors.tier_for_room(0.1, 200, {"EnableRoomScaling": false}) == "Weak")

	# Un adversaire tué en une frappe ne peut ni se régénérer ni riposter.
	for target in 3:
		game.start("Lune", "Warrior", "Standard", "RingOfVigor", {
			"GlobalHeroTurnChance": 1.0, "EnableExtraTurns": false,
			"GlobalHeroAccuracyModifier": 1.0, "GlobalHeroDamageMultiplier": 10.0,
		})
		game.state.enemies = []
		for i in 3:
			var enemy := Actors.enemy("Wolf", "Standard", 1, {}, game.rng)
			enemy.initiative = 100.0 if i == 1 else 0.1
			enemy.regen_chance = 1.0
			enemy.stun = 0.0
			game.state.enemies.append(enemy)
		game.rng.seed = 42
		game.attack(target)
		assert(game.events[0].dead and game.events.size() == 3)
		for event in game.events.slice(1):
			assert(not event.hero and event.index != target)
		assert(game.state.enemies.size() == 2)

	game.state.enemies.resize(1)
	game.rng.seed = 42
	game.attack(0)
	assert(game.events.size() == 1 and game.events[0].dead)
	assert(game.state.enemies.is_empty() and game.state.phase == "cleared")

	# Sauvegarde en plein combat et reprise sans relancer l'initiative.
	var options := Store.GAMEPLAY.duplicate(true)
	options.GlobalHeroTurnChance = 1.0
	options.AllowedEnemyTypes = ["Wolf"]
	options.MaxRooms = 3
	game.start("  Lune ", "Rogue", "Standard", "RingOfVigor", options)
	assert(game.state.hero.name == "Lune" and game.state.hero.hp == 100)
	assert(game.events.is_empty() and game.state.enemies.all(func(e): return e.kind == "Wolf"))
	assert(Adventure.is_valid(game.state))
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(game.state))
	var copy := Adventure.new()
	assert(copy.restore(snapshot, options))
	assert(copy.state.room is int and copy.state.hero.hp is int)
	assert(copy.state.rng_state == game.state.rng_state and copy.events.is_empty())
	game.attack(-1)
	game.attack(game.state.enemies.size())
	game.next_room()
	assert(game.state.turn == 0 and game.state.room == 1)
	game.attack(0)
	copy.attack(0)
	assert(game.events == copy.events and game.state.rng_state == copy.state.rng_state)
	assert(game.state.hero.hp == copy.state.hero.hp and game.state.log == copy.state.log)
	assert(game.state.turn == 1 and game.events[0].hero and game.events[0].index == 0)
	assert(snapshot.turn == 0)
	snapshot.hero.modifiers.erase("Cut")
	assert(not copy.restore(snapshot, options))
	assert(not Adventure.is_valid({}) and copy.state.turn == 1)

	# Frappe à dégâts fixes. Le critique précède l'absorption, le vol de vie
	# ne porte que sur les PV réellement perdus et l'étourdissement saute la riposte.
	var duel := {
		"EnableExtraTurns": false, "GlobalHeroTurnChance": 1.0, "GlobalHeroCritValue": 2.0,
		"AllowedEnemyTypes": ["Wolf"],
	}
	game.start("Iris", "Warrior", "Standard", "", duel)
	game.state.equipment.clear()
	game.state.hero.merge({
		"hp": 50, "regen_value": 3, "regen_chance": 1.0, "crit_chance": 1.0, "accuracy": 1.5,
		"stun": 1.0, "life_drain": 0.25, "damage_min": 8, "damage_max": 8,
	}, true)
	game.state.enemies.resize(1)
	var wolf: Dictionary = game.state.enemies[0]
	wolf.merge({
		"hp": 100, "max_hp": 100, "soak": 3, "accuracy": 1.5, "crit_chance": 0.0,
		"damage_min": 12, "damage_max": 12, "stun": 0.0, "regen_chance": 0.0,
	}, true)
	wolf.modifiers.Blunt = 1.5
	game.rng.seed = 42
	game.attack(0)
	assert(game.events.size() == 1 and game.events[0].critical and game.events[0].stunned)
	assert(game.events[0].damage == 21 and wolf.hp == 79)
	assert(game.events[0].healed == 9 and game.state.hero.hp == 59)
	game.state.hero.regen_chance = 0.0
	duel.SaveCharacterStatsAfterFightIfHeroAttack = false
	duel.SaveCharacterStatsAfterFightIfEnemyAttack = false
	game.attack(0)
	assert(game.events.size() == 2 and game.state.hero.hp == 59 and wolf.hp == 79)
	duel.SaveCharacterStatsAfterFightIfEnemyAttack = true
	game.state.hero.hp = 1
	game.rng.seed = 42
	game.attack(0)
	assert(game.state.phase == "dead" and game.events[-1].dead and game.events[-1].damage == 1)
	assert(Adventure.is_valid(game.state))

	# Une fuite coûte trois PV, abandonne le butin et peut tuer.
	game.start("Lune", "Sorcerer", "Curious", "CharmOfFocus", options)
	var hp: int = game.state.hero.hp
	game.state.loot.append("AncientCoin")
	game.state.gold_loot = 20
	game.escape()
	assert(game.state.room == 2 and game.state.hero.hp == hp - 3)
	assert(game.state.loot.is_empty() and game.state.inventory.is_empty())
	assert(game.state.gold_loot == 0 and game.state.gold_earned == 0)
	game.state.hero.hp = 3
	game.escape()
	assert(game.state.hero.hp == 0 and game.state.phase == "dead" and game.state.room == 2)
	assert(Adventure.is_valid(game.state))
	game.attack(0)
	game.escape()
	game.next_room()
	assert(game.state.phase == "dead" and game.state.room == 2 and game.events.is_empty())

	# Les tours supplémentaires ne peuvent pas empêcher le retour du choix.
	options.GlobalEnemyExtraAttackChance = 1.0
	options.GlobalHeroExtraAttackChance = -1.0
	options.GlobalHeroHPModifier = 3.0
	options.GlobalEnemyHPModifier = 3.0
	options.GlobalEnemyDamageMultiplier = 0.1
	options.GlobalHeroDamageMultiplier = 0.1
	game.start("Tara", "Warrior", "Standard", "HeavyRing", options)
	game.state.hero.stun = 0.0
	for enemy in game.state.enemies:
		enemy.stun = 0.0
	var count: int = game.state.enemies.size()
	game.attack(0)
	assert(game.events.size() == 1 + count * (Adventure.MAX_CHAIN + 1))
	options.EnableEnemyChainAttacks = false
	game.attack(0)
	assert(game.events.size() == 1 + count * 2)
	options.EnableExtraTurns = false
	game.attack(0)
	assert(game.events.size() == 1 + count)

	# Campagne courte, score et butin acquis une seule fois.
	options = {
		"MaxRooms": 3, "GlobalHeroTurnChance": 1.0, "GlobalHeroAccuracyModifier": 1.0,
		"GlobalHeroDamageMultiplier": 3.0, "GlobalEnemyHPModifier": 0.1,
		"GlobalHeroHPModifier": 3.0, "EnableRoomScaling": false,
	}
	game.rng.seed = 956
	game.start("Tara", "Warrior", "Brave", "RingOfVigor", options)
	var kills := 0
	var loot := 0
	var gold := 0
	for room in range(1, 4):
		assert(game.state.phase == "fight" and game.state.room == room)
		assert(game.state.background in Adventure.ROOMS and not game.state.description.is_empty())
		if room == 3:
			game.escape()
			assert(game.state.phase == "fight" and game.state.room == 3)
		kills += game.state.enemies.size()
		for enemy in game.state.enemies:
			gold += enemy.score
		while game.state.phase == "fight" and game.state.turn < 30:
			var size: int = game.state.enemies.size()
			game.attack(0)
			assert(Adventure.is_valid(game.state))
			assert(game.events.all(func(e): return e.index >= 0 and e.index < size))
		assert(game.state.phase == "cleared" and game.state.kills == kills)
		assert(game.state.gold_earned == gold and game.state.gold_loot == 0)
		loot += game.state.loot.size()
		var score: int = game.state.score
		game.attack(0)
		assert(game.state.inventory.size() == loot and game.state.score == score and score > 0)
		game.next_room()
	assert(game.state.phase == "victory" and Adventure.is_valid(game.state))
	assert(loot > 0)
	for mode in ["creative", "tutorial"]:
		game.start("Sans or", "Warrior", "Standard", "RingOfVigor", options, mode == "creative", mode != "tutorial")
		while game.state.phase == "fight":
			game.attack(0)
		assert(game.state.phase == "cleared" and game.state.gold_earned == 0 and game.state.gold_loot == 0)

	# Parcourir les 200 salles de la configuration d'origine. Le héros est
	# invulnérable pour vérifier la fin du donjon indépendamment du butin.
	var seen := {}
	game.rng.seed = 754123
	game.start("Iris", "Warrior", "Brave", "RingOfVigor", {
		"SaveCharacterStatsAfterFightIfEnemyAttack": false,
		"GlobalHeroCritChanceModifier": 1.0, "GlobalHeroAccuracyModifier": 1.0,
		"GlobalHeroDamageMultiplier": 3.0, "GlobalEnemyHPModifier": 0.1,
	})
	for room in range(1, 201):
		assert(game.state.room == room and game.state.phase == "fight")
		seen[game.state.background] = true
		for enemy in game.state.enemies:
			seen[enemy.kind] = true
			seen[enemy.tier] = true
			if enemy.tier == "Boss":
				assert(game.state.enemies.size() == 1)
		while game.state.phase == "fight" and game.state.turn < 1000:
			game.attack(0)
		assert(game.state.phase == "cleared")
		game.next_room()
	assert(game.state.phase == "victory" and game.state.turn < 1000)
	assert(seen.has_all(Actors.ENEMIES.keys() + Actors.TIERS.keys() + Adventure.ROOMS.keys()))
	assert(game.state.log.size() == 40 and Adventure.is_valid(game.state))
	_test_classes()
	print("OK — personnages, initiative, combat, fuite, butin, reprise et victoire en 200 salles")
	quit(0)


func _skill_trees() -> void:
	for example in [[4, 0], [5, 1], [49, 9], [50, 10], [59, 10], [60, 11],
			[149, 19], [150, 20], [164, 20], [165, 21], [200, 23]]:
		assert(Skills.points(example[0]) == example[1])
	assert(not Skills.valid_tree("Warrior", {"stagger": 1}, 100))
	assert(not Skills.valid_tree("Warrior", {"vigor": 6}, 100))
	assert(not Skills.valid_tree("Warrior", {"vigor": 1}, 4))
	assert(not Skills.valid_profile({"skill_records": {"Warrior": 20}, "skill_trees": {"Warrior": {"guard": 5}}}))
	for kind in Skills.TREES:
		var nodes: Array = Skills.TREES[kind]
		var tree := {nodes[0].id: 2, nodes[1].id: 2, nodes[2].id: 1, nodes[3].id: 1}
		assert(not Skills.can_learn(kind, tree, 30, "active"))
		assert(Skills.can_learn(kind, tree, 35, "active"))
		tree["active"] = 1
		assert(Skills.valid_tree(kind, tree, 35))
		var game := Adventure.new()
		var options := {"GlobalHeroTurnChance": 10.0, "EnableExtraTurns": false,
			"SaveCharacterStatsAfterFightIfEnemyAttack": false, "MaxRooms": 3}
		game.rng.seed = 123
		game.start("Test", kind, "Standard", "RingOfVigor", options, false, true, tree)
		assert(game.state.skills == tree and Adventure.is_valid(game.state))
		var baseline := Adventure.new()
		baseline.rng.seed = 123
		baseline.start("Test", kind, "Standard", "RingOfVigor", options)
		if kind == "Warrior":
			assert(game.stats().max_hp == baseline.stats().max_hp + 12)
			assert(game.stats().soak == baseline.stats().soak + 2)
		game.state.enemies.resize(1)
		game.state.enemies[0].hp = 10000
		game.state.enemies[0].max_hp = 10000
		game.state.enemies[0].dodge = 0.0
		game.state.enemies[0].soak = 0
		game.state.hero.accuracy = 100.0
		game.state.hero.hp = 1 if kind == "Alchemist" else game.state.hero.hp
		if kind != "Alchemist":
			assert(not game.use_skill(-1) and not game.state.special_used)
		game.rng.seed = 42
		assert(game.use_skill(0))
		if kind == "Alchemist":
			assert(game.state.hero.hp > 1)
		elif kind == "Rogue":
			assert(game.events[0].hit and game.events[0].critical)
		elif kind == "Warrior":
			assert(game.events[0].hit and game.events[0].stunned)
		assert(game.state.special_used and not game.use_skill(0))
		var snapshot := game.state.duplicate(true)
		var restored := Adventure.new()
		assert(restored.restore(snapshot, options) and restored.state.special_used)
		game.state.phase = "cleared"
		game.next_room()
		assert(not game.state.special_used)


func _test_classes() -> void:
	var options := {
		"GlobalHeroTurnChance": 1.0, "GlobalHeroAccuracyModifier": 1.0,
		"EnableExtraTurns": false, "SaveCharacterStatsAfterFightIfEnemyAttack": false,
		"AllowedEnemyTypes": ["Wolf"],
	}
	var game := Adventure.new()
	game.start("Alchimiste", "Alchemist", "Standard", "RingOfVigor", options)
	game.state.hero.hp = 10
	var healed := ceili(game.stats().max_hp * 0.25)
	assert(game.use_potion() and game.state.hero.hp == 10 + healed)
	assert(game.state.turn == 1 and game.state.potion_used and game.events[0].potion)
	assert(not game.use_potion() and game.state.turn == 1)
	var copy := Adventure.new()
	assert(copy.restore(JSON.parse_string(JSON.stringify(game.state, "", true, true)), options))
	assert(copy.state.potion_used and not copy.use_potion())
	game.escape()
	assert(not game.state.potion_used and game.state.room == 2)

	game.start("Archer", "Archer", "Standard", "RingOfVigor", options)
	var archer := Actors.hero("Archer", "Archer", "Standard", {})
	archer.damage_min = 10
	archer.damage_max = 10
	archer.accuracy = 2.0
	archer.crit_chance = 0.0
	archer.regen_chance = 0.0
	var target := Actors.enemy("Wolf", "Standard", 1, {}, game.rng)
	target.soak = 0
	target.dodge = 0.0
	target.modifiers.Standard = 1.0
	game.rng.seed = 42
	game.events.clear()
	game._strike(archer, target, true, 0)
	assert(game.events[0].hit and game.events[0].damage == 12)

	game.start("Nécromancien", "Necromancer", "Standard", "RingOfVigor", options)
	game.state.hero.damage_min = 300
	game.state.hero.damage_max = 300
	var first := Actors.enemy("Wolf", "Standard", 1, {}, game.rng)
	first.hp = 1
	first.initiative = 0.0
	var second := Actors.enemy("Goblin", "Standard", 1, {}, game.rng)
	second.max_hp = 2000
	second.hp = 2000
	second.soak = 999
	second.stun = 0.0
	second.initiative = 0.0
	game.state.enemies = [first, second]
	game.rng.seed = 42
	game.attack(0)
	assert(game.state.corpse.hp == 0 and game.state.enemies.size() == 1)
	game.state.hero.damage_min = 0
	game.state.hero.damage_max = 0
	assert(game.reanimate() and game.state.ally.turns_left == 2)
	assert(game.events.any(func(event): return event.get("ally", false)))
	assert(not game.reanimate())
	assert(Adventure.is_valid(game.state))
	copy = Adventure.new()
	assert(copy.restore(JSON.parse_string(JSON.stringify(game.state, "", true, true)), options))
	game.attack(0)
	copy.attack(0)
	var events: Array = game.events.duplicate(true)
	var copied_events: Array = copy.events.duplicate(true)
	events[1].erase("ally_actor")
	copied_events[1].erase("ally_actor")
	assert(events == copied_events and game.state.rng_state == copy.state.rng_state)
	assert(game.state.ally.turns_left == 1)
	copy.state.ally.stunned = true
	copy.attack(0)
	assert(copy.state.ally.is_empty())
	assert(not copy.events.any(func(event): return event.get("ally", false)))
	game.attack(0)
	assert(game.state.ally.is_empty() and not game.events.is_empty())

	game.state.ally = first.duplicate(true)
	game.state.ally.hp = 1
	game.state.ally.turns_left = 3
	second.damage_min = 999
	second.damage_max = 999
	second.accuracy = 2.0
	second.regen_chance = 0.0
	options.SaveCharacterStatsAfterFightIfEnemyAttack = true
	var seed_value := 0
	for seed_candidate in 100:
		game.rng.seed = seed_candidate
		var chooses_ally := game.rng.randf() < 0.5
		game.rng.randf()
		if chooses_ally and game.rng.randf() < 0.95:
			seed_value = seed_candidate
			break
	game.rng.seed = seed_value
	game.events.clear()
	var hero := game.stats()
	game._enemy_turns(hero, game.state.enemies.duplicate(), false)
	assert(game.events[0].get("target_ally", false) and game.events[0].dead)
	assert(game.state.ally.is_empty() and hero.hp == game.state.hero.hp)
