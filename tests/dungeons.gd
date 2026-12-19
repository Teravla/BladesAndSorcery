extends SceneTree

const Dungeons = preload("res://core/dungeons.gd")
const Progress = preload("res://core/dungeon_progress.gd")


func _initialize() -> void:
	quit(1)
	var catalog := Dungeons.load_catalog()
	assert(catalog.size() == 11)
	assert(catalog.D01.name == "The Forgotten Sewers" and catalog.D01.rooms == 8)
	assert(catalog.D01.environment == "Abandoned sewers")
	assert(catalog.D01.mechanic.attributes.description == "Some rooms periodically deal Toxic damage.")
	assert(catalog.D01.boss.attributes.name == "The Slime King")
	assert(catalog.D01.enemies == ["SLIME", "GOBLIN"])
	assert(catalog.D10.rooms == 26 and catalog.H01.rooms == "infinite")
	assert(catalog.H01.boss.attributes.cyclic)
	for dungeon in catalog.values():
		var rendered := Dungeons.describe_conditions(dungeon)
		assert(not "{" in rendered and not "}" in rendered)
	assert(Dungeons.is_unlocked(catalog.D01, {}))
	assert(not Dungeons.is_unlocked(catalog.D02, {}))
	assert("Complete D01" in Dungeons.describe_conditions(catalog.D02))
	var updated_dungeon: Dictionary = catalog.D02.duplicate(true)
	updated_dungeon.conditions.children[1].attributes.minimum = 21
	assert("21 Slimes" in Dungeons.describe_conditions(updated_dungeon))
	var missing_text: Dictionary = catalog.D02.texts.duplicate()
	missing_text.erase("condition_2")
	assert(not Dungeons._valid_conditions(catalog.D02.conditions, missing_text))

	var data := {"completed": {"D02": true}, "kills": {"WOLF": 49}, "resources": {"Leather": 19}}
	assert(not Dungeons.is_unlocked(catalog.D03, data))
	data.kills.WOLF = 50
	assert(Dungeons.is_unlocked(catalog.D03, data))
	data.kills.WOLF = 0
	data.resources.Leather = 20
	assert(Dungeons.is_unlocked(catalog.D03, data))
	data.completed.clear()
	assert(not Dungeons.is_unlocked(catalog.D03, data))
	assert(" OR " in Dungeons.describe_conditions(catalog.D03))
	var endgame := {
		"completed": {}, "kills": {}, "unlockedHeroes": 4,
		"equipmentLevels": {"weapon": 3, "armor": 3}, "treasureGold": 10000,
		"flawlessExpeditions": 5, "flawlessBosses": {"TheHollowKing": 1},
	}
	for id in Dungeons.IDS.slice(0, 10):
		endgame.completed[id] = true
	for enemy in Dungeons.ENEMIES:
		endgame.kills[enemy] = 100
	assert(Dungeons.is_unlocked(catalog.H01, endgame))
	endgame.kills.LICH = 99
	assert(not Dungeons.is_unlocked(catalog.H01, endgame))
	endgame.kills.LICH = 100
	endgame.equipmentLevels.armor = 2
	assert(not Dungeons.is_unlocked(catalog.H01, endgame))

	var directory := "res://.godot/dungeon-progress-tests"
	var account := "test-%d" % Time.get_ticks_usec()
	var progress := Progress.new()
	assert(progress.load_account(directory, account).is_empty())
	var players := []
	for index in range(4):
		players.append({"userId": "p%d" % index, "dead": false, "kills": {}})
	players[0].kills = {"SLIME": 19}
	var state := {"phase": "combat", "players": players}
	assert(progress.record("match-1", "D01", state, "p0").is_empty())
	assert(progress.summary().kills.SLIME == 19)
	var reloaded := Progress.new()
	assert(reloaded.load_account(directory, account).is_empty())
	assert(reloaded.summary().kills.SLIME == 19)
	players[0].kills.SLIME = 20
	assert(reloaded.record("match-1", "D01", state, "p0").is_empty())
	assert(reloaded.record("match-1", "D01", state, "p0").is_empty())
	assert(reloaded.summary().kills.SLIME == 20)
	assert(not Dungeons.is_unlocked(catalog.D02, reloaded.summary()))
	state.phase = "ended"
	state.endReason = "victory"
	assert(reloaded.record("match-1", "D01", state, "p0").is_empty())
	assert(reloaded.record("match-1", "D01", state, "p0").is_empty())
	assert(Dungeons.is_unlocked(catalog.D02, reloaded.summary()))
	assert(reloaded.summary().flawlessExpeditions == 1)
	var persisted := Progress.new()
	assert(persisted.load_account(directory, account).is_empty())
	assert(persisted.summary() == reloaded.summary())
	var other := Progress.new()
	assert(other.load_account(directory, account + "-other").is_empty())
	assert(not Dungeons.is_unlocked(catalog.D02, other.summary()))
	players[0].dead = true
	assert(persisted.record("match-2", "D02", state, "p0").is_empty())
	assert(not persisted.summary().completed.has("D02"))
	assert(persisted.summary().flawlessExpeditions == 1)
	players[0].dead = false
	state.endReason = "extracted"
	assert(persisted.record("match-3", "D01", state, "p0").is_empty())
	assert(persisted.summary().flawlessExpeditions == 2)
	state.players = [players[0]]
	state.endReason = "victory"
	var kills_before: int = persisted.summary().kills.SLIME
	assert(persisted.record("solo-match", "D03", state, "p0").is_empty())
	assert(persisted.summary().completed.has("D03"))
	assert(persisted.summary().flawlessExpeditions == 2)
	assert(persisted.record("solo-match-2", "D03", state, "p0").is_empty())
	assert(persisted.summary().kills.SLIME == kills_before + 40)
	assert(persisted.record("solo-match-2", "D03", state, "p0", 35).is_empty())
	assert(persisted.record("solo-match-2", "D03", state, "p0", 35).is_empty())
	assert(persisted.summary().treasureGold == 35)
	assert(not persisted.record("solo-match-2", "D03", state, "p0", 36).is_empty())
	var reward_reload := Progress.new()
	assert(reward_reload.load_account(directory, account).is_empty())
	assert(reward_reload.summary().treasureGold == 35)
	assert(DirAccess.remove_absolute(ProjectSettings.globalize_path(persisted.path)) == OK)
	var invalid_path := directory.path_join(account + "-invalid.json")
	var invalid_file := FileAccess.open(invalid_path, FileAccess.WRITE)
	assert(invalid_file != null)
	invalid_file.store_string("invalid json")
	invalid_file.close()
	var invalid := Progress.new()
	assert(not invalid.load_account(directory, account + "-invalid").is_empty())
	assert(not invalid.record("match", "D01", state, "p0").is_empty())
	assert(FileAccess.get_file_as_string(invalid_path) == "invalid json")
	assert(DirAccess.remove_absolute(ProjectSettings.globalize_path(invalid_path)) == OK)
	print("OK — catalogue, conditions et progression locale des donjons")
	quit(0)
