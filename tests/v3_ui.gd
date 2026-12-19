extends SceneTree

const Battle = preload("res://ui/v3_battle.gd")


func _initialize() -> void:
	quit(1)
	var battle := Battle.new()
	var rows := battle._hero_stat_rows({
		"hp": 42, "maxHp": 50, "damageType": "Cut",
		"stats": {
			"RegenValue": 2, "RegenChance": 25, "DamageMin": 4, "DamageMax": 8,
			"Accuracy": 90, "Speed": 6, "Soak": 1, "Dodge": 15, "Stun": 10,
			"CritChance": 5, "BaseStunResistance": 20,
		},
		"modifiers": {
			"Standard": 1.0, "Magical": 1.0, "Blunt": 1.0, "Cut": 0.7,
			"Toxic": 1.0, "Dark": 1.0, "Light": 1.0,
		},
	})
	assert(rows.size() == 17)
	assert(rows[0].value == "42 / 50")
	assert(rows.any(func(row): return row.label == "Rés. tranchants" and row.value == "-30 %"))
	var before := {"phase": "combat", "room": 1, "enemies": [{"hp": 20}],
		"players": [{"hp": 50}]}
	var after := {"phase": "combat", "room": 1, "enemies": [{"hp": 15}],
		"players": [{"hp": 45}]}
	assert(battle._has_state_damage(before, after))
	var sequence := battle._state_damage_sequence(before, after)
	assert(sequence.size() == 2 and sequence[0].enemy and not sequence[1].enemy)
	assert(not battle._has_state_damage(before, {"phase": "selection", "room": 1}))
	battle.free()
	var scene := load("res://ui/v3_battle.tscn")
	assert(scene is PackedScene)
	var node := (scene as PackedScene).instantiate()
	assert(node is Control)
	node.free()
	print("OK — scène V3 chargée")
	quit(0)
