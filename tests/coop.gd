extends SceneTree

const Coop = preload("res://core/coop.gd")
const Actors = preload("res://core/actors.gd")


func _players(count: int) -> Array:
	var result := []
	for i in count:
		result.append({"id": "p%d" % i, "name": "Héros %d" % i, "kind": "Warrior",
			"personality": "Standard", "artifact": "RingOfVigor"})
	return result


func _invalid(game, id: String, command: Dictionary) -> void:
	var before: Dictionary = game.snapshot()
	var rng_state: int = game._rng.state
	assert(not game.act(id, command))
	assert(game.snapshot() == before and game._rng.state == rng_state)


func _initialize() -> void:
	quit(1)
	_validation_and_turns()
	_difficulty()
	_loot_and_victory()
	_gold_and_sales()
	_abilities_and_death()
	print("OK — coopération : validation, tours, difficulté, butin, compétences, victoire et mort")
	quit(0)


func _gold_and_sales() -> void:
	var game = Coop.new()
	assert(game.start(_players(3), {"MaxRooms": 2}))
	var enemy: Dictionary = game._state.enemies[0]
	game._state.enemies = [enemy.duplicate(true), enemy.duplicate(true)]
	game._state.enemies[0].score = 4
	game._state.enemies[1].score = 7
	game._defeat(0)
	assert(game.snapshot().gold_loot == 4 and game.snapshot().gold_shares.is_empty())
	game._state.heroes[2].hero.hp = 0
	game._defeat(0)
	game._finish_hero_turn()
	var state: Dictionary = game.snapshot()
	assert(state.gold_loot == 11 and state.gold_shares == {"p0": 4, "p1": 4, "p2": 3})
	game._state.heroes[0].inventory = ["Heartstone", "Heartstone"]
	var quote: Dictionary = game.sale_quote("p0", 0, 0)
	assert(quote.value == preload("res://core/items.gd").item("Heartstone").value)
	assert(game.sale_quote("p2", 0, 0).is_empty())
	assert(game.sale_quote("p0", 0, 1).is_empty())
	assert(game.complete_sale("p0", quote))
	assert(not game.complete_sale("p0", quote))
	assert(game.snapshot().heroes[0].inventory == ["Heartstone"])
	assert(game.act("p0", {"type": "equip", "index": 0, "slot": "Artifact2"}))
	assert(game.sale_quote("p0", 0, 1).is_empty())
	assert(game.act("p0", {"type": "next_room"}))
	assert(game.snapshot().gold_loot == 0 and game.snapshot().gold_shares.is_empty())
	assert(game.sale_quote("p0", 0, 2).is_empty())

	var escaped = Coop.new()
	assert(escaped.start(_players(2), {"MaxRooms": 2}))
	escaped._state.gold_loot = 27
	assert(escaped.act("p0", {"type": "escape"}))
	assert(escaped.snapshot().gold_loot == 0 and escaped.snapshot().gold_shares.is_empty())


func _validation_and_turns() -> void:
	var game = Coop.new()
	game._rng.seed = 123
	var options := {"MaxRooms": 2, "EnableExtraTurns": false,
		"SaveCharacterStatsAfterFightIfEnemyAttack": false, "GlobalEnemyHPModifier": 3.0}
	assert(not game.start([], options))
	var players := _players(2)
	players[1].id = players[0].id
	assert(not game.start(players, options))
	players = _players(2)
	players[1].artifact = "AncientCoin"
	assert(not game.start(players, options))
	players = _players(2)
	assert(game.start(players, options))
	var initial: Dictionary = game.snapshot()
	var rng_state: int = game._rng.state
	assert(not game.start(_players(5), options))
	assert(game.snapshot() == initial and game._rng.state == rng_state)
	assert(initial.active_id == "p0" and initial.heroes.size() == 2)
	assert(JSON.parse_string(JSON.stringify(initial)) is Dictionary)
	initial.heroes[0].hero.hp = 0
	initial.enemies.clear()
	assert(game.snapshot().heroes[0].hero.hp > 0 and not game.snapshot().enemies.is_empty())
	_invalid(game, "p1", {"type": "attack", "index": 0})
	_invalid(game, "intrus", {"type": "attack", "index": 0})
	_invalid(game, "p0", {"type": "attack", "index": -1})
	_invalid(game, "p0", {"type": "attack", "index": 0.5})
	_invalid(game, "p0", {"type": "claim", "index": 0})
	_invalid(game, "p0", {"type": "ability"})
	_invalid(game, "p0", {"type": "next_room"})
	_invalid(game, "p0", {"type": "equip", "index": 0})
	assert(game.act("p0", {"type": "attack", "index": 0.0}))
	assert(game.snapshot().active_id == "p1" and game.snapshot().turn == 1)
	_invalid(game, "p0", {"type": "attack", "index": 0})
	assert(game.act("p1", {"type": "attack", "index": 0}))
	assert(game.snapshot().active_id == "p0" and game.snapshot().turn == 2)
	assert(game.act("p0", {"type": "escape"}))
	var escaped: Dictionary = game.snapshot()
	assert(escaped.room == 2 and escaped.active_id == "p0" and escaped.turn == 3)
	assert(escaped.heroes[0].hero.hp == initial.heroes[1].hero.hp - 3)
	assert(escaped.heroes[1].hero.hp == initial.heroes[1].hero.hp - 3)
	_invalid(game, "p0", {"type": "escape"})


func _difficulty() -> void:
	var normal := 0
	var bosses := 0
	for seed_value in 40:
		var solo = Coop.new()
		var party = Coop.new()
		solo._rng.seed = seed_value
		party._rng.seed = seed_value
		assert(solo.start(_players(1), {}))
		assert(party.start(_players(4), {}))
		var one: Array = solo.snapshot().enemies
		var four: Array = party.snapshot().enemies
		if one[0].tier == "Boss":
			bosses += 1
			assert(four.size() == 1 and four[0].tier == "Boss")
			assert(four[0].max_hp == one[0].max_hp * 4)
			assert(four[0].damage_min == one[0].damage_min * 4)
			assert(four[0].damage_max == one[0].damage_max * 4)
		else:
			normal += 1
			assert(four.size() == one.size() * 4)
	assert(normal > 0 and bosses > 0)


func _loot_and_victory() -> void:
	var game = Coop.new()
	game._rng.seed = 456
	assert(game.start(_players(2), {"MaxRooms": 2, "GlobalHeroAccuracyModifier": 1.0,
		"GlobalHeroDamageMultiplier": 3.0, "GlobalEnemyHPModifier": 0.1,
		"EnableRoomScaling": false, "SaveCharacterStatsAfterFightIfEnemyAttack": false}))
	var actions := 0
	for room in range(1, 3):
		while game.snapshot().phase == "fight" and actions < 100:
			var state: Dictionary = game.snapshot()
			assert(state.room == room)
			assert(game.act(state.active_id, {"type": "attack", "index": 0}))
			actions += 1
		assert(game.snapshot().phase == "cleared")
		if room == 1:
			assert(not game.snapshot().loot.is_empty())
			# Deux cases identiques restent adressables indépendamment, sans décalage.
			game._state.loot = ["Heartstone", "Heartstone"]
			assert(game.act("p0", {"type": "claim", "index": 0}))
			_invalid(game, "p1", {"type": "claim", "index": 0})
			assert(game.act("p1", {"type": "claim", "index": 1}))
			assert(game.snapshot().loot == [null, null])
			assert(game.act("p0", {"type": "equip", "index": 0, "slot": "Artifact2"}))
			assert(game.snapshot().heroes[0].equipment.Artifact2 == "Heartstone")
			assert(game.snapshot().heroes[1].inventory == ["Heartstone"])
			_invalid(game, "p1", {"type": "equip", "index": 0, "slot": "SideWeapon"})
		assert(game.act("p1", {"type": "next_room"}))
	assert(game.snapshot().phase == "victory" and game.snapshot().active_id == "")
	_invalid(game, "p0", {"type": "next_room"})
	_invalid(game, "p1", {"type": "attack", "index": 0})


func _abilities_and_death() -> void:
	var players := _players(2)
	players[0].kind = "Alchemist"
	players[1].kind = "Necromancer"
	var game = Coop.new()
	game._rng.seed = 42
	assert(game.start(players, {"EnableExtraTurns": false,
		"SaveCharacterStatsAfterFightIfEnemyAttack": false}))
	_invalid(game, "p0", {"type": "ability"})
	game._state.heroes[0].hero.hp = 10
	var maximum: int = game.snapshot().heroes[0].hero.max_hp + 10
	assert(game.act("p0", {"type": "ability"}))
	assert(game.snapshot().heroes[0].hero.hp == 10 + ceili(maximum * 0.25))
	_invalid(game, "p1", {"type": "ability"})
	var defeated := Actors.enemy("Wolf", "Standard", 1, {}, game._rng)
	defeated.hp = 1
	game._state.enemies.push_front(defeated)
	game._state.heroes[1].hero.accuracy = 10.0
	game._state.heroes[1].hero.damage_min = 100
	game._state.heroes[1].hero.damage_max = 100
	assert(game.act("p1", {"type": "attack", "index": 0}))
	assert(game.snapshot().corpse.hp == 0)
	assert(game.act("p0", {"type": "attack", "index": 0}))
	assert(game.act("p1", {"type": "ability"}))
	assert(game.snapshot().heroes[1].ally.turns_left == 2)
	_invalid(game, "p0", {"type": "ability"})

	var death = Coop.new()
	death._rng.seed = 42
	assert(death.start(_players(2), {"MaxRooms": 2, "EnableExtraTurns": false}))
	death._state.heroes[0].hero.hp = 3
	death._state.heroes[1].hero.hp = 3
	assert(death.act("p0", {"type": "escape"}))
	assert(death.snapshot().phase == "dead" and death.snapshot().room == 1)
	_invalid(death, "p0", {"type": "escape"})

	var battle = Coop.new()
	battle._rng.seed = 42
	assert(battle.start(_players(2), {"EnableExtraTurns": false}))
	battle._state.heroes[0].hero.hp = 1
	battle._state.heroes[1].hero.hp = 1
	battle._state.enemies.resize(1)
	var enemy: Dictionary = battle._state.enemies[0]
	enemy.hp = 10000
	enemy.max_hp = 10000
	enemy.accuracy = 100.0
	enemy.damage_min = 1000
	enemy.damage_max = 1000
	enemy.stun = 0.0
	for attempt in 100:
		if battle.snapshot().phase == "dead":
			break
		assert(battle.act(battle.snapshot().active_id, {"type": "attack", "index": 0}))
	assert(battle.snapshot().phase == "dead")
	assert(battle.snapshot().heroes.all(func(entry): return entry.hero.hp == 0))
