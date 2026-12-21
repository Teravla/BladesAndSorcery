extends SceneTree

const Expedition = preload("res://core/expedition_v3.gd")
const Rewards = preload("res://core/expedition_rewards.gd")


func _initialize() -> void:
	quit(1)
	assert(is_equal_approx(Expedition._group_scale(1, 1), 1.0))
	assert(is_equal_approx(Expedition._group_scale(1, 2), pow(0.5, 0.85)))
	assert(is_equal_approx(Expedition._group_scale(4, 3), pow(4.0 / 3.0, 1.8)))
	assert(is_equal_approx(Expedition._group_scale(1, 8), 0.3))
	assert(is_equal_approx(Expedition._group_scale(4, 1), 1.8))
	var equipped := Expedition.new()
	assert(equipped.start([{"userId": "a"}], "dungeon_01", 123))
	var base: Dictionary = equipped.snapshot().players[0]
	assert(not equipped.set_equipment("a", {"Armor": "MilitiaSword"}))
	assert(not equipped.set_equipment("a", {"Weapon": "Unknown"}))
	assert(equipped.set_equipment("a", {"Armor": "BronzeArmor", "Weapon": "ApprenticeStaff"}))
	assert(equipped.choose_hero("a", "ADVENTURER"))
	var hero: Dictionary = equipped.snapshot().players[0]
	assert(hero.stats.CritChance == base.stats.CritChance + 3)
	assert(hero.stats.Soak == base.stats.Soak + 3)
	assert(is_equal_approx(hero.modifiers.Blunt, base.modifiers.Blunt - 0.25))
	assert(hero.damageType == "Magical")
	assert(equipped.set_equipment("a", {}))
	assert(equipped.snapshot().players[0].stats == base.stats)
	assert(not equipped.set_equipment("a", {"Artifact1": "AshBomb", "Artifact2": "AshBomb"}))
	assert(equipped.set_equipment("a", {"Apparel": "ApprenticeRobe", "Artifact1": "AshBomb",
		"Artifact2": "CharmOfFocus", "Artifact3": "OakLeafTalisman"}))
	var outfitted: Dictionary = equipped.snapshot().players[0]
	assert(outfitted.stats.RegenChance == base.stats.RegenChance + 15)
	assert(outfitted.stats.RegenValue == base.stats.RegenValue + 6)
	assert(outfitted.stats.Dodge == base.stats.Dodge + 5)
	assert(equipped.choose_hero("a", "WARRIOR"))
	var warrior_stats: Dictionary = equipped.snapshot().players[0].stats
	assert(equipped.set_equipment("a", {"Apparel": "ApprenticeRobe", "Artifact1": "AshBomb",
		"Artifact2": "CharmOfFocus"}))
	assert(equipped.snapshot().players[0].stats == warrior_stats)
	assert(equipped.set_equipment("a", {}))
	assert(equipped.choose_hero("a", "MAGE"))
	var mage: Dictionary = equipped.snapshot().players[0]
	assert(equipped.set_equipment("a", {"Weapon": "ApprenticeStaff"}))
	assert(equipped.snapshot().players[0].stats == mage.stats)
	assert(equipped.choose_hero("a", "ADVENTURER"))
	assert(equipped.set_equipment("a", {"Weapon": "SoulReaverScythe"}))
	var attacker: Dictionary = equipped.snapshot().players[0]
	attacker.hp = 50
	attacker.stats.Accuracy = 150
	var hit := equipped._attack(attacker, base, "Standard", 21, 21, false)
	assert(hit.damage == 20 and attacker.hp == 54)
	attacker.stats.LifeDrain = 0
	base.stats.Soak = 0
	base.stats.Dodge = 0
	for matchup in [
		{"attack": "Blunt", "defense": "Cut", "resistance": 1.0, "damage": 30},
		{"attack": "Cut", "defense": "Blunt", "resistance": 1.0, "damage": 15},
		{"attack": "Standard", "defense": "Cut", "resistance": 1.0, "damage": 20},
		{"attack": "Blunt", "defense": "Cut", "resistance": 0.7, "damage": 21},
	]:
		base.hp = base.maxHp
		base.damageType = matchup.defense
		base.modifiers[matchup.attack] = matchup.resistance
		var result := equipped._attack(attacker, base, matchup.attack, 20, 20, false)
		assert(result.damage == matchup.damage)
	equipped.finish_selection()
	assert(not equipped.set_equipment("a", {"Armor": "BronzeArmor"}))
	var reward_state := {"phase": "ended", "endReason": "team_wipe", "room": 3,
		"players": [{"userId": "a", "dead": false}, {"userId": "b", "dead": true, "deathRoom": 2},
			{"userId": "c", "dead": false}, {"userId": "d", "dead": false}],
		"runLoot": [{"type": "Treasure", "room": 1, "value": 10},
			{"type": "Treasure", "room": 2, "value": 30},
			{"type": "Treasure", "room": 3, "value": 1},
			{"type": "Resource", "room": 1, "value": 1000}], "gold": 9999}
	assert(Rewards.calculate(reward_state, "a").amount == 10)
	assert(Rewards.calculate(reward_state, "b").amount == 7)
	assert(Rewards.calculate(reward_state, "missing").has("error"))
	var rounding := {"phase": "ended", "endReason": "extracted", "room": 1,
		"players": [{"userId": "a", "dead": true, "deathRoom": 1}, {"userId": "b", "dead": false}],
		"runLoot": [{"type": "Treasure", "room": 1, "value": 3}]}
	assert(Rewards.calculate(rounding, "a").amount == 1)
	assert(Rewards.calculate(rounding, "b").amount == 1)
	rounding.players.pop_back()
	rounding.players[0].dead = false
	assert(Rewards.calculate(rounding, "a").amount == 3)
	reward_state.runLoot[0].value = -1
	assert(Rewards.calculate(reward_state, "a").has("error"))
	var participants := []
	for index in range(4):
		participants.append({
			"userId": "player-%d" % index,
			"username": "Joueur %d" % index,
		})
	var first := Expedition.new()
	assert(first.start(participants, "dungeon_01", 123456))
	assert(first.snapshot().phase == "selection")
	for index in range(4):
		assert(first.choose_hero("player-%d" % index, "ADVENTURER"))
		assert(first.set_ready("player-%d" % index, true))
	var state: Dictionary = first.snapshot()
	assert(state.phase == "combat")
	assert(state.room == 1 and state.enemies.size() >= 1)
	assert(state.enemies.all(func(enemy): return enemy.type in ["SLIME", "GOBLIN"]))
	assert(state.enemies.all(func(enemy): return enemy.name != enemy.type.capitalize()))
	assert(state.currentTurn.begins_with("P:"))

	var resumed := Expedition.new()
	assert(resumed.restore(state))
	var actor: String = state.currentTurn.trim_prefix("P:")
	var target: String = state.enemies[0].id
	assert(first.apply_action(actor, {"type": "attack", "target": target}))
	assert(resumed.apply_action(actor, {"type": "attack", "target": target}))
	var after_first: Dictionary = first.snapshot()
	var after_resume: Dictionary = resumed.snapshot()
	assert(after_first.rngState == after_resume.rngState)
	assert(after_first.currentTurn == after_resume.currentTurn)
	assert(after_first.log == after_resume.log)
	var attack_line: String = after_first.log[state.log.size()]
	assert(attack_line.begins_with(first._player(actor).username + " "))
	assert(state.enemies[0].name in attack_line)
	assert(after_first.enemies[0].hp == after_resume.enemies[0].hp)

	var defaults := Expedition.new()
	assert(defaults.start(participants, "dungeon_01", 8))
	defaults.finish_selection()
	for player in defaults.snapshot().players:
		assert(player.hero == "ADVENTURER")
	var actor_player: Dictionary = defaults._player(defaults.snapshot().currentTurn.trim_prefix("P:"))
	var enemy: Dictionary = defaults._state.enemies[0]
	actor_player.stats.Accuracy = 1000
	actor_player.stats.DamageMin = 100
	actor_player.stats.DamageMax = 100
	enemy.stats.Dodge = 0
	enemy.stats.Soak = 0
	enemy.hp = 1
	assert(defaults.apply_action(actor_player.userId, {"type": "attack", "target": enemy.id}))
	assert(defaults._player(actor_player.userId).kills.get(enemy.type, 0) == 1)
	var final_room: Dictionary = defaults.snapshot()
	final_room.phase = "reward"
	final_room.room = 8
	assert(defaults.restore(final_room))
	assert(defaults.next_room(final_room.leader))
	assert(defaults.snapshot().phase == "ended" and defaults.snapshot().endReason == "victory")

	var complete := Expedition.new()
	assert(complete.start(participants, "dungeon_01", 42))
	complete.finish_selection()
	for player in complete._state.players:
		player.stats.Accuracy = 1000
		player.stats.DamageMin = 1000
		player.stats.DamageMax = 1000
		player.stats.MaxHP = 10000
		player.hp = 10000
		player.maxHp = 10000
	var defeated := 0
	for _step in 100:
		var current: Dictionary = complete.snapshot()
		if current.phase == "ended":
			break
		if current.phase == "reward":
			defeated += current.enemies.size()
			assert(complete.next_room(current.leader))
		else:
			assert(current.phase == "combat")
			assert(current.enemies.all(func(unit): return unit.type in ["SLIME", "GOBLIN"]))
			var living: Array = current.enemies.filter(func(unit): return unit.hp > 0)
			assert(not living.is_empty())
			assert(complete.apply_action(current.currentTurn.trim_prefix("P:"),
				{"type": "attack", "target": living[0].id}))
	var completed: Dictionary = complete.snapshot()
	assert(completed.phase == "ended" and completed.endReason == "victory" and completed.room == 8)
	var credited := 0
	for player in completed.players:
		for count in player.kills.values():
			credited += int(count)
	assert(credited == defeated and credited > 0)
	var solo := Expedition.new()
	assert(solo.start([participants[0]], "dungeon_01", 123))
	assert(solo.snapshot().leader == "player-0")
	assert(solo.snapshot().players[0].hero == "ADVENTURER")
	assert(solo.set_ready("player-0", true))
	assert(solo.snapshot().phase == "selection")
	assert(solo.add_player(participants[1]))
	assert(not solo.apply_action("player-0", {"type": "start_solo"}))
	assert(solo.snapshot().players.size() == 2)
	assert(solo.remove_player("player-1"))
	assert(solo.snapshot().players.size() == 1)
	var solo_saved := solo.snapshot()
	assert(solo.apply_action("player-0", {"type": "start_solo"}))
	assert(solo.snapshot().phase == "combat" and solo.snapshot().leader == "player-0")
	assert(not solo.apply_action("player-0", {"type": "start_solo"}))
	var solo_resumed := Expedition.new()
	assert(solo_resumed.restore(solo_saved))
	solo_resumed.finish_selection()
	assert(solo_resumed.snapshot().phase == "combat")
	var solo_state: Dictionary = solo_resumed.snapshot()
	assert(solo_state.currentTurn == "P:player-0")
	assert(solo_resumed.apply_action("player-0", {"type": "attack", "target": solo_state.enemies[0].id}))
	solo_state = solo_resumed.snapshot()
	assert(solo_state.phase == "combat" and solo_state.currentTurn == "P:player-0")
	assert(solo_state.round <= 2 and solo_state.players[0].hp > 0)
	print("OK — moteur : groupes de un à quatre et Aventurier par défaut")
	quit(0)
