extends SceneTree

const Coop = preload("res://core/coop.gd")
const Actors = preload("res://core/actors.gd")
# Quatre objets et quatre survivants à la fin de la première salle.
const SHARED_LOOT_SEED := 37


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


func _ready_living(game) -> void:
	for member in game.snapshot().heroes:
		if member.hero.hp > 0 and member.id not in game.snapshot().ready_votes:
			assert(game.act(member.id, {"type": "ready"}))


func _initialize() -> void:
	quit(1)
	_nakama_replay()
	_common_replay()
	_validation_and_turns()
	_departures()
	_difficulty()
	_loot_and_victory()
	_gold_and_sales()
	_common_bag_and_gold()
	_abilities_and_death()
	_revival()
	_readiness()
	print("OK — coopération : validation, tours, difficulté, butin, compétences, victoire et mort")
	quit(0)


func _nakama_replay() -> void:
	var Run = preload("res://network/nakama_run.gd")
	var players := []
	var profile := {"wallet": 0, "games": 0, "wins": 0, "best_floor": 0, "earned": {}}
	for i in 4:
		var hero := {"name": "Guerrier", "kind": "Warrior", "personality": "Standard", "artifact": "RingOfVigor"}
		assert(Run.valid_hero(hero, profile))
		players.append({"name": "p%d" % i, "hero": hero, "uid": str(i).repeat(36)})
	var talent := {"vigor": 2, "guard": 2, "stagger": 1, "focus": 1, "active": 1}
	var talent_profile := {"earned": {}, "skill_records": {"Warrior": 35}, "skill_trees": {"Warrior": talent}}
	var skilled: Array = players.duplicate(true)
	skilled[0].hero.skills = talent.duplicate()
	assert(Run.valid_hero(skilled[0].hero, talent_profile))
	assert(not Run.valid_hero(skilled[0].hero, {"earned": {}}))
	var skill_run = Run.new()
	assert(skill_run.start("skills", skilled, SHARED_LOOT_SEED))
	assert(skill_run.state.heroes[0].hero.hp > skill_run.state.heroes[1].hero.hp)
	assert(skill_run.apply(skill_run.encode(skilled[0].uid, {"type": "skill", "index": 0})))
	assert(skill_run.state.heroes[0].special_used)
	var replay = Run.new()
	assert(replay.restore(JSON.parse_string(JSON.stringify(skill_run.data))))
	assert(replay.state == skill_run.state and replay.digest == JSON.stringify(skill_run.state).sha256_text())
	var credit_profile := {"wallet": 0, "games": 0, "wins": 0, "best_floor": 0, "earned": {}}
	while skill_run.state.phase == "fight":
		var active: int = int(skill_run.state.active_id.trim_prefix("p"))
		assert(skill_run.apply(skill_run.encode(skilled[active].uid, {"type": "attack", "index": 0}), credit_profile, "p0"))
	assert(credit_profile.skill_records.Warrior == 1)
	var old_record: Dictionary = credit_profile.duplicate(true)
	assert(replay.restore(JSON.parse_string(JSON.stringify(skill_run.data))))
	assert(credit_profile == old_record)
	var locked: Dictionary = players[0].hero.duplicate()
	locked.kind = "Rogue"
	assert(not Run.valid_hero(locked, profile))
	var selected := {"kind": "Necromancer", "personality": "Impulsive", "artifact": "OakLeafTalisman"}
	var new_profile := {"earned": {}, "starters": selected}
	var selected_hero := {"name": "Départ", "kind": "Necromancer", "personality": "Impulsive", "artifact": "OakLeafTalisman"}
	assert(Run.valid_hero(selected_hero, new_profile))
	selected_hero.kind = "Warrior"
	assert(not Run.valid_hero(selected_hero, new_profile))
	new_profile.earned.kind_Necromancer = 2
	assert(Run.valid_hero(selected_hero, new_profile))
	selected_hero.kind = "Rogue"
	assert(not Run.valid_hero(selected_hero, new_profile))
	var game = Run.new()
	assert(game.start("test", players, 4294967295))
	assert(not game.apply([0, 0, 0.1, "", -1]))
	assert(not game.apply([1, 0, 0, "", -1]))
	assert(not game.apply([0, 300, 0, "", -1]))
	assert(game.encode("intrus", {"type": "attack"}).is_empty())
	while not game.finished():
		assert(game.state.escape_cost == (3 if game.state.room < 10 else (8 if game.state.room < 20 else 13)))
		var before: int = game.state.heroes[0].hero.hp
		for i in 4:
			assert(game.state.heroes[0].hero.hp == before)
			assert(game.apply(game.encode(players[i].uid, {"type": "escape" if i == 0 else "agree"}), profile, "p0"))
	assert(game.finished() and profile.games == 1 and game.state.room == 21)
	assert(not game.apply([0, 2, -1, "", -1], profile, "p0"))
	var loaded = Run.new()
	var saved: Dictionary = JSON.parse_string(JSON.stringify(game.data))
	assert(loaded.restore(saved))
	assert(loaded.digest == game.digest and loaded.state == game.state)
	assert(profile.games == 1 and profile.wallet == 0)
	saved.moves[0][0] = 9
	assert(not Run.new().restore(saved))
	# Les déplacements d’équipement doivent survivre à la relecture du journal.
	var gear = Run.new()
	assert(gear.start("test", players, SHARED_LOOT_SEED))
	while gear.state.phase == "fight":
		var active: int = int(gear.state.active_id.trim_prefix("p"))
		assert(gear.apply(gear.encode(players[active].uid, {"type": "attack", "index": 0})))
	assert(gear.state.phase == "cleared")
	assert(gear.state.loot.is_empty())
	var rev: int = gear.state.heroes[0].inventory_revision
	assert(gear.apply(gear.encode(players[0].uid, {"type": "swap", "slot": "Artifact1", "target": "Artifact2", "revision": rev})))
	assert(gear.apply(gear.encode(players[0].uid, {"type": "unequip_shared", "slot": "Artifact2", "revision": gear.state.shared_revision})))
	assert(gear.apply(gear.encode(players[0].uid, {"type": "depart", "index": 2})))
	assert(loaded.restore(JSON.parse_string(JSON.stringify(gear.data))))
	assert(loaded.state == gear.state and "RingOfVigor" in loaded.state.shared and loaded.members()[0].name == "p2")
	# Ancien coffre à trois objets pour quatre joueurs, avec un choix en cours.
	var prior = Run.new()
	assert(prior.start("test", players, 78))
	prior.engine.classic_economy = true
	prior.engine.manual_loot = true
	while prior.state.phase == "fight":
		var active: int = int(prior.state.active_id.trim_prefix("p"))
		assert(prior.apply(prior.encode(players[active].uid, {"type": "attack", "index": 0})))
	assert(prior.state.loot.size() == 3)
	assert(prior.apply(prior.encode(players[0].uid, {"type": "pick", "index": 1})))
	prior.data.erase("manual_loot_moves")
	prior.data.erase("common_moves")
	assert(loaded.restore(prior.data))
	assert(loaded.state.shared == prior.state.loot and loaded.state.loot.is_empty() and loaded.state.picks.is_empty())
	var migrated = Run.new()
	assert(migrated.restore(loaded.data) and migrated.state == loaded.state)
	# Fuite jusqu’à la mort du mage, puis résurrection et reconnexion.
	var mixed: Array = players.duplicate(true)
	mixed[3].hero.kind = "Sorcerer"
	var rescue = Run.new()
	assert(rescue.start("test", mixed, 4))
	while rescue.state.heroes[3].hero.hp > 0:
		for i in 4:
			assert(rescue.apply(rescue.encode(mixed[i].uid, {"type": "escape" if i == 0 else "agree"})))
	assert(rescue.apply(rescue.encode(mixed[0].uid, {"type": "revive", "index": 3})))
	assert(loaded.restore(JSON.parse_string(JSON.stringify(rescue.data))))
	assert(loaded.state == rescue.state and loaded.state.heroes[3].revived)
	var old := {"code": "old", "party": players, "seed": 42, "moves": [[1, 2, -1, "", -1]]}
	assert(loaded.restore(old) and loaded.state.room == 2)
	assert(loaded.apply(loaded.encode(players[0].uid, {"type": "escape"})) and loaded.state.room == 2)


func _gold_and_sales() -> void:
	var game = Coop.new()
	game.classic_economy = true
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
	game._state.loot.clear()
	game.prepare_loot()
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
	assert(game.act("p0", {"type": "equip", "index": 0, "slot": "Artifact2", "revision": game._state.heroes[0].inventory_revision}))
	assert(game.act("p0", {"type": "swap", "slot": "Artifact2", "target": "Artifact1", "revision": 2}))
	assert(game.snapshot().heroes[0].equipment.Artifact1 == "Heartstone")
	assert(game.act("p0", {"type": "unequip", "slot": "Artifact1", "revision": 3}))
	assert(game.snapshot().heroes[0].inventory == ["Heartstone"])
	_invalid(game, "p0", {"type": "unequip", "slot": "Artifact1", "revision": 3})
	assert(game.sale_quote("p0", 0, 1).is_empty())
	_ready_living(game)
	assert(game.act("p0", {"type": "next_room"}))
	assert(game.snapshot().gold_loot == 0 and game.snapshot().gold_shares.is_empty())
	assert(game.sale_quote("p0", 0, 2).is_empty())

	var escaped = Coop.new()
	assert(escaped.start(_players(2), {"MaxRooms": 2}))
	escaped._state.gold_loot = 27
	assert(escaped.act("p0", {"type": "escape"}))
	assert(escaped.act("p1", {"type": "agree"}))
	assert(escaped.snapshot().gold_loot == 0 and escaped.snapshot().gold_shares.is_empty())


func _common_replay() -> void:
	var Run = preload("res://network/nakama_run.gd")
	var players := []
	for i in 4:
		players.append({"name": "p%d" % i, "uid": str(i).repeat(36),
			"hero": {"name": "Guerrier", "kind": "Warrior", "personality": "Standard", "artifact": "RingOfVigor"}})
	var a = Run.new()
	var b = Run.new()
	assert(a.start("test", players, SHARED_LOOT_SEED) and b.start("test", players, SHARED_LOOT_SEED))
	var profiles := [{"wallet": 999999999, "games": 0, "wins": 0, "best_floor": 0, "earned": {}},
		{"wallet": 0, "games": 0, "wins": 0, "best_floor": 0, "earned": {}}]
	while a.state.phase == "fight":
		var active: int = int(a.state.active_id.trim_prefix("p"))
		var move: Array = a.encode(players[active].uid, {"type": "attack", "index": 0})
		assert(a.apply(move, profiles[0], "p0") and b.apply(move, profiles[1], "p1"))
		assert(a.digest == b.digest)
	assert(a.state.loot.is_empty() and not a.state.shared.is_empty())
	assert(profiles[0].wallet == 999999999 and profiles[1].wallet == 0)
	var sale: Array = a.encode(players[0].uid, {"type": "sell", "index": 0,
		"revision": a.state.shared_revision, "game": "test"})
	assert(a.apply(sale, profiles[0], "p0") and b.apply(sale, profiles[1], "p1"))
	assert(a.state.common_gold > 0 and profiles[0].wallet == 999999999)
	var loaded = Run.new()
	assert(loaded.restore(JSON.parse_string(JSON.stringify(a.data))))
	assert(loaded.digest == a.digest and loaded.state == a.state)
	while not a.finished():
		if a.state.phase == "cleared":
			for i in players.size():
				if a.state.heroes[i].hero.hp > 0 and players[i].name not in a.state.ready_votes:
					var ready: Array = a.encode(players[i].uid, {"type": "ready"})
					assert(a.apply(ready, profiles[0], "p0") and b.apply(ready, profiles[1], "p1"))
			var next: Array = a.encode(players[0].uid, {"type": "next_room"})
			assert(a.apply(next, profiles[0], "p0") and b.apply(next, profiles[1], "p1"))
		else:
			for i in 4:
				var vote: Array = a.encode(players[i].uid, {"type": "escape" if i == 0 else "agree"})
				assert(a.apply(vote, profiles[0], "p0") and b.apply(vote, profiles[1], "p1"))
		assert(a.digest == b.digest)
	assert(profiles[0].wallet == 999999999 + a.state.gold_shares.p0 and profiles[1].wallet == a.state.gold_shares.p1)
	assert(profiles[0].wallet - 999999999 + profiles[1].wallet + a.state.gold_shares.p2 + a.state.gold_shares.p3 == a.state.common_gold)
	assert(loaded.restore(JSON.parse_string(JSON.stringify(a.data))) and loaded.digest == a.digest)

	# Une ancienne partie rejoue ses votes puis transfère les sacs individuels.
	var old = Run.new()
	assert(old.start("test", players, SHARED_LOOT_SEED))
	old.engine.classic_economy = true
	while old.state.phase == "fight":
		var active: int = int(old.state.active_id.trim_prefix("p"))
		assert(old.apply(old.encode(players[active].uid, {"type": "attack", "index": 0})))
	assert(old.state.loot.size() >= 4)
	for i in old.state.loot.size():
		assert(old.apply(old.encode(players[i % 4].uid, {"type": "pick", "index": i})))
	for player in players:
		assert(old.apply(old.encode(player.uid, {"type": "confirm_loot", "revision": old.state.loot_revision})))
	var items: Array = []
	for member in old.state.heroes:
		items.append_array(member.inventory)
	old.data.erase("common_moves")
	assert(loaded.restore(JSON.parse_string(JSON.stringify(old.data))))
	assert(loaded.state.shared == items and loaded.state.loot.is_empty() and loaded.state.common_gold == 0)
	assert(loaded.state.heroes.all(func(member): return member.inventory.is_empty()))
	var again = Run.new()
	assert(again.restore(JSON.parse_string(JSON.stringify(loaded.data))) and again.state == loaded.state)
	var prefix: Dictionary = loaded.data.duplicate(true)
	prefix.moves = []
	var catching_up = Run.new()
	assert(catching_up.restore(prefix))
	var waiting_profile := {"wallet": 0, "games": 0, "wins": 0, "best_floor": 0, "earned": {}}
	for move in loaded.data.moves:
		assert(catching_up.apply(move, waiting_profile, "p0"))
	# Les anciennes parties passaient de salle sans confirmation.
	var old_ready = Run.new()
	assert(old_ready.start("old-ready", players, SHARED_LOOT_SEED))
	while old_ready.state.phase == "fight":
		var active: int = int(old_ready.state.active_id.trim_prefix("p"))
		assert(old_ready.apply(old_ready.encode(players[active].uid, {"type": "attack", "index": 0})))
	old_ready.engine.require_ready = false
	assert(old_ready.apply(old_ready.encode(players[0].uid, {"type": "next_room"})))
	old_ready.data.erase("ready_moves")
	var migrated_ready = Run.new()
	assert(migrated_ready.restore(JSON.parse_string(JSON.stringify(old_ready.data))))
	assert(migrated_ready.state == old_ready.state and migrated_ready.engine.require_ready)
	# La génération et les actions historiques utilisent l’ancienne courbe.
	var old_difficulty = Run.new()
	# Ce scénario doit survivre à deux salles pour rejouer le changement de courbe.
	assert(old_difficulty.start("old-difficulty", players, 280, false))
	var initial_old: Dictionary = old_difficulty.data.duplicate(true)
	initial_old.erase("initial_gradual")
	initial_old.erase("difficulty_moves")
	var migrated_difficulty = Run.new()
	assert(migrated_difficulty.restore(initial_old))
	assert(migrated_difficulty.state == old_difficulty.state and migrated_difficulty.engine.gradual_difficulty)
	assert(Run.new().restore(JSON.parse_string(JSON.stringify(migrated_difficulty.data))))
	while old_difficulty.state.phase == "fight":
		var active: int = int(old_difficulty.state.active_id.trim_prefix("p"))
		assert(old_difficulty.apply(old_difficulty.encode(players[active].uid, {"type": "attack", "index": 0})))
	old_difficulty.engine.require_ready = false
	assert(old_difficulty.apply(old_difficulty.encode(players[0].uid, {"type": "next_room"})))
	old_difficulty.data.erase("ready_moves")
	old_difficulty.data.erase("initial_gradual")
	old_difficulty.data.erase("difficulty_moves")
	assert(migrated_difficulty.restore(JSON.parse_string(JSON.stringify(old_difficulty.data))))
	assert(migrated_difficulty.state == old_difficulty.state and migrated_difficulty.engine.gradual_difficulty)
	var second_restore = Run.new()
	assert(second_restore.restore(JSON.parse_string(JSON.stringify(migrated_difficulty.data))))
	assert(second_restore.state == migrated_difficulty.state)
	while migrated_difficulty.state.phase == "fight":
		var active: int = int(migrated_difficulty.state.active_id.trim_prefix("p"))
		assert(migrated_difficulty.apply(migrated_difficulty.encode(players[active].uid, {"type": "attack", "index": 0})))
	for i in players.size():
		if migrated_difficulty.state.heroes[i].hero.hp > 0:
			assert(migrated_difficulty.apply(migrated_difficulty.encode(players[i].uid, {"type": "ready"})))
	assert(migrated_difficulty.apply(migrated_difficulty.encode(players[0].uid, {"type": "next_room"})))
	assert(second_restore.restore(JSON.parse_string(JSON.stringify(migrated_difficulty.data))))
	assert(second_restore.state == migrated_difficulty.state)
	assert(second_restore.digest == JSON.stringify(migrated_difficulty.state).sha256_text())
	var old_variants = Run.new()
	assert(old_variants.start("old-variants", players, SHARED_LOOT_SEED, true, false))
	while old_variants.state.phase == "fight":
		var active: int = int(old_variants.state.active_id.trim_prefix("p"))
		assert(old_variants.apply(old_variants.encode(players[active].uid, {"type": "attack", "index": 0})))
	old_variants.data.erase("variant_moves")
	old_variants.data.erase("initial_variants")
	var migrated_variants = Run.new()
	assert(migrated_variants.restore(JSON.parse_string(JSON.stringify(old_variants.data))))
	assert(migrated_variants.state == old_variants.state and migrated_variants.engine.weapon_variants)
	assert(Run.new().restore(JSON.parse_string(JSON.stringify(migrated_variants.data))))
	assert(catching_up.state == loaded.state and catching_up.digest == loaded.digest)
	assert(waiting_profile.wallet == int(old.state.gold_shares.p0))


func _common_bag_and_gold() -> void:
	var game := Coop.new()
	assert(game.start(_players(3), {"MaxRooms": 2}, 12))
	game._state.enemies.clear()
	game._state.loot = ["Heartstone", "Heartstone", "AncientCoin"]
	game._state.gold_loot = 11
	game._finish_hero_turn()
	var state: Dictionary = game.snapshot()
	assert(state.loot.is_empty() and state.shared == ["Heartstone", "Heartstone", "AncientCoin"])
	assert(state.recent_loot == state.shared)
	assert(state.common_gold == 11 and state.gold_shares.is_empty())
	assert(state.heroes.all(func(member): return member.inventory.is_empty()))
	var revision: int = state.shared_revision
	var sale: Dictionary = game.sale_quote("p1", 0, revision)
	assert(not sale.is_empty() and game.complete_sale("p1", sale))
	assert(not game.complete_sale("p0", sale))
	var value: int = preload("res://core/items.gd").item("Heartstone").value
	assert(game.snapshot().common_gold == 11 + value)
	var equip := {"type": "equip_shared", "index": 0, "slot": "Artifact2", "revision": revision + 1}
	assert(game.act("p0", equip))
	_invalid(game, "p1", equip)
	assert(game.act("p0", {"type": "unequip_shared", "slot": "Artifact2", "revision": revision + 2}))
	assert(game.snapshot().shared.count("Heartstone") == 1)
	assert(game.act("p0", {"type": "depart", "index": 2}))
	assert(game.snapshot().host == "p2")
	game._state.max_rooms = game._state.room
	assert(game.act("p2", {"type": "next_room"}))
	state = game.snapshot()
	var share: int = (11 + value) / 2
	assert(state.gold_shares == {"p1": share, "p2": share + (11 + value) % 2})

	var escaped := Coop.new()
	assert(escaped.start(_players(2), {"MaxRooms": 2}, 4))
	escaped._state.common_gold = 9
	escaped._state.gold_loot = 99
	escaped._state.heroes[0].hero.hp = 1
	escaped._state.heroes[1].hero.hp = 1
	assert(escaped.act("p0", {"type": "escape"}))
	assert(escaped.act("p1", {"type": "agree"}))
	assert(escaped.snapshot().gold_shares == {"p0": 5, "p1": 4})
	assert(escaped.snapshot().gold_loot == 0)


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
	_invalid(game, "p1", {"type": "escape"})
	assert(game.act("p0", {"type": "escape"}))
	_invalid(game, "p0", {"type": "agree"})
	_invalid(game, "p0", {"type": "attack", "index": 0})
	assert(game.act("p1", {"type": "cancel_escape"}))
	assert(game.snapshot().room == 1 and game.snapshot().turn == 2)
	assert(game.act("p0", {"type": "escape"}))
	assert(game.act("p1", {"type": "agree"}))
	var escaped: Dictionary = game.snapshot()
	assert(escaped.room == 2 and escaped.active_id == "p0" and escaped.turn == 3)
	assert(escaped.heroes[0].hero.hp == initial.heroes[1].hero.hp - 3)
	assert(escaped.heroes[1].hero.hp == initial.heroes[1].hero.hp - 3)
	_invalid(game, "p0", {"type": "escape"})


func _departures() -> void:
	var game := Coop.new()
	game.classic_economy = true
	assert(game.start(_players(4), {}, 42))
	_invalid(game, "p1", {"type": "depart", "index": 2})
	_invalid(game, "p0", {"type": "depart"})
	assert(game.act("p0", {"type": "escape"}))
	assert(game.act("p0", {"type": "depart", "index": 3}))
	assert(game.snapshot().host == "p3" and game.snapshot().active_id == "p1")
	assert(game.snapshot().escape_votes.is_empty() and game.snapshot().shared.size() == 3)
	_invalid(game, "p0", {"type": "attack", "index": 0})
	game._state.enemies.clear()
	game._state.loot = ["Heartstone", "RingOfVigor", "Heartstone"]
	game._finish_hero_turn()
	for i in 3:
		assert(game.act("p%d" % (i + 1), {"type": "pick", "index": i}))
	assert(game.act("p3", {"type": "confirm_loot", "revision": game.snapshot().loot_revision}))
	assert(game.act("p2", {"type": "depart"}))
	assert(game.snapshot().loot_votes.is_empty() and game.snapshot().loot_plan.is_empty())
	_invalid(game, "p1", {"type": "depart"})
	assert(game.act("p1", {"type": "pick", "index": 1}))
	for id in ["p1", "p3"]:
		assert(game.act(id, {"type": "confirm_loot", "revision": game.snapshot().loot_revision}))
	_invalid(game, "p1", {"type": "next_room"})
	_ready_living(game)
	assert(game.act("p3", {"type": "next_room"}))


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
	game.classic_economy = true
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
			game.prepare_loot()
			_invalid(game, "p0", {"type": "next_room"})
			assert(game.act("p0", {"type": "pick", "index": 0}))
			assert(game.act("p1", {"type": "pick", "index": 0}))
			assert(game.snapshot().loot_plan.is_empty())
			assert(game.act("p1", {"type": "pick", "index": 1}))
			assert(game.snapshot().loot_plan == ["p0", "p1"])
			var vote := {"type": "confirm_loot", "revision": game.snapshot().loot_revision}
			assert(game.act("p0", vote))
			_invalid(game, "p0", vote)
			assert(game.act("p0", {"type": "pick", "index": 1}))
			_invalid(game, "p1", vote)
			assert(game.snapshot().loot_votes.is_empty())
			vote.revision = game.snapshot().loot_revision
			assert(game.act("p0", vote))
			assert(game.snapshot().heroes[0].inventory.is_empty())
			assert(game.act("p1", vote))
			assert(game.snapshot().heroes[1].inventory == ["Heartstone"])
			assert(game.act("p0", {"type": "deposit", "index": 0, "revision": 1}))
			var take := {"type": "equip_shared", "index": 0, "slot": "Artifact2", "revision": 1}
			assert(game.act("p1", take))
			assert(game.snapshot().heroes[1].equipment.Artifact2 == "Heartstone")
			assert(game.act("p1", {"type": "unequip_shared", "slot": "Artifact2", "revision": 2}))
			_invalid(game, "p0", take)
			assert(game.act("p0", {"type": "withdraw", "index": 0, "revision": 3}))
			assert(game.snapshot().shared.is_empty())
		else:
			var previous: Array = game.snapshot().shared
			var revision: int = game.snapshot().shared_revision
			var score: int = game.snapshot().score
			game._state.loot = ["AncientCoin"]
			game.prepare_loot()
			assert(game.snapshot().shared == previous + ["AncientCoin"])
			assert(game.snapshot().score == score + preload("res://core/items.gd").item("AncientCoin").value)
			assert(game.snapshot().shared_revision == revision + 1 and game.snapshot().loot.is_empty())
			assert(game.snapshot().picks.is_empty() and game.snapshot().loot_votes.is_empty())
			_invalid(game, "p0", {"type": "pick", "index": 0})
			_invalid(game, "p1", {"type": "confirm_loot", "revision": game.snapshot().loot_revision})
		_invalid(game, "p1", {"type": "next_room"})
		_ready_living(game)
		assert(game.act("p0", {"type": "next_room"}))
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
	assert(death.act("p1", {"type": "agree"}))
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


func _revival() -> void:
	var game := Coop.new()
	assert(game.start(_players(4), {}, 42))
	var rescue := {"type": "revive", "index": 3}
	_invalid(game, "p0", rescue)
	game._state.heroes[3].hero.hp = 0
	game._state.heroes[2].hero.hp = 0
	game._new_round(false)
	_invalid(game, "p3", rescue)
	_invalid(game, "p1", rescue)
	_invalid(game, "p0", {"type": "revive", "index": 3.5})
	assert(game.act("p0", rescue))
	var state := game.snapshot()
	assert(state.heroes[3].revived and state.heroes[3].hero.hp == 65)
	assert(state.turn == 1 and state.active_id == "p1" and game._pending == ["p1"])
	game._state.heroes[3].hero.hp = 0
	_invalid(game, "p1", rescue)
	game._state.enemies.clear()
	game._state.loot = ["RingOfVigor", "Heartstone", "AncientCoin"]
	game._finish_hero_turn()
	assert(game.snapshot().shared.size() == 3 and game.snapshot().loot.is_empty())
	_invalid(game, "p3", {"type": "revive", "index": 2})
	assert(game.act("p0", {"type": "revive", "index": 2}))
	assert(game.snapshot().turn == 1 and game.snapshot().heroes[2].revived)
	_ready_living(game)
	assert(game.act("p0", {"type": "next_room"}))
	_invalid(game, "p0", rescue)
	assert(game.snapshot().heroes[3].hero.hp == 0)
	print("OK — résurrection unique par héros, reprise et collecte automatique")


func _readiness() -> void:
	var game := Coop.new()
	assert(game.start(_players(3), {"MaxRooms": 3}, 41))
	_invalid(game, "p0", {"type": "ready"})
	game._state.phase = "cleared"
	game._state.loot.clear()
	game._state.heroes[2].hero.hp = 0
	_invalid(game, "p2", {"type": "ready"})
	_invalid(game, "p0", {"type": "next_room"})
	assert(game.act("p0", {"type": "ready"}))
	_invalid(game, "p0", {"type": "ready"})
	assert(game.act("p1", {"type": "ready"}))
	assert(game.act("p1", {"type": "unready"}))
	_invalid(game, "p0", {"type": "next_room"})
	assert(game.act("p1", {"type": "ready"}))
	assert(game.act("p0", {"type": "revive", "index": 2}))
	_invalid(game, "p0", {"type": "next_room"})
	assert(game.act("p2", {"type": "ready"}))
	_invalid(game, "p1", {"type": "next_room"})
	assert(game.act("p0", {"type": "next_room"}))
	assert(game.snapshot().room == 2 and game.snapshot().ready_votes.is_empty())
