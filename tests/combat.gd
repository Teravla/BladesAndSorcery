extends SceneTree

const Adventure = preload("res://core/adventure.gd")
const Actors = preload("res://core/actors.gd")
const Store = preload("res://core/store.gd")


func _initialize() -> void:
	quit(1)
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
			assert(scaled.max_hp == base.max_hp + 10 and scaled.soak == base.soak + 10)
			assert(scaled.personality == base.personality and scaled.name == base.name)
			assert(is_equal_approx(scaled.stun, base.stun + 0.1))
			game.rng.seed = 12345
			var classic := Actors.enemy(kind, tier, 200, {"DangerLimit": 200}, game.rng)
			assert(classic.max_hp == base.max_hp + 200 and classic.soak == base.soak + 200)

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
	game.escape()
	assert(game.state.room == 2 and game.state.hero.hp == hp - 3)
	assert(game.state.loot.is_empty() and game.state.inventory.is_empty())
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
	for room in range(1, 4):
		assert(game.state.phase == "fight" and game.state.room == room)
		assert(game.state.background in Adventure.ROOMS and not game.state.description.is_empty())
		if room == 3:
			game.escape()
			assert(game.state.phase == "fight" and game.state.room == 3)
		kills += game.state.enemies.size()
		while game.state.phase == "fight" and game.state.turn < 30:
			var size: int = game.state.enemies.size()
			game.attack(0)
			assert(Adventure.is_valid(game.state))
			assert(game.events.all(func(e): return e.index >= 0 and e.index < size))
		assert(game.state.phase == "cleared" and game.state.kills == kills)
		loot += game.state.loot.size()
		var score: int = game.state.score
		game.attack(0)
		assert(game.state.inventory.size() == loot and game.state.score == score and score > 0)
		game.next_room()
	assert(game.state.phase == "victory" and Adventure.is_valid(game.state))
	assert(loot > 0)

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
	print("OK — personnages, initiative, combat, fuite, butin, reprise et victoire en 200 salles")
	quit(0)
