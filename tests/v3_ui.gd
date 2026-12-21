extends SceneTree

const Battle = preload("res://ui/v3_battle.gd")
const DungeonMap = preload("res://ui/dungeon_map.gd")
const Kit = preload("res://ui/kit.gd")


class MapApp:
	var overlay := Control.new()
	var nakama := {"uid": "leader"}
	func modal(_back: Callable) -> Control:
		return overlay
	func close_modal() -> void:
		pass


class MapClient:
	var target := ""
	func next_room(room: String) -> void:
		target = room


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
	var map := DungeonMap.new()
	map.size = Vector2(400, 300)
	map.rooms = [{"id": 0, "x": 0, "y": 0, "width": 5, "height": 4, "neighbors": [1]},
		{"id": 1, "x": 10, "y": 5, "width": 4, "height": 5, "neighbors": [0]}]
	var layout: Dictionary = map._layout()
	var selected := [-1]
	map.room_selected.connect(func(room_id): selected[0] = room_id)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = map._room_rect(map.rooms[1], layout).get_center()
	map._gui_input(click)
	assert(selected[0] == 1 and map.selected_room == 1)
	map.compact = true
	map._gui_input(click)
	assert(selected[0] == -1)
	map.free()
	var map_battle := Battle.new()
	var map_app := MapApp.new()
	var map_client := MapClient.new()
	map_battle.app = map_app
	map_battle.client = map_client
	map_battle.u = Kit.new()
	map_battle.u.configure({})
	map_battle.state = {"phase": "reward", "leader": "leader", "dungeon": "dungeon_01",
		"currentRoom": 0, "bossRoom": 2, "map": [
			{"id": 0, "x": 0, "y": 0, "width": 5, "height": 4, "neighbors": [1, 2], "cleared": true},
			{"id": 1, "x": 10, "y": 0, "width": 5, "height": 4, "neighbors": [0], "cleared": false,
				"difficulty": "faible", "density": "peu nombreux", "treasure": "ordinaire"},
			{"id": 2, "x": 20, "y": 0, "width": 5, "height": 4, "neighbors": [0], "cleared": false,
				"difficulty": "élevée", "density": "nombreux", "treasure": "rare"},
		]}
	map_battle._show_map()
	var panel := map_app.overlay.get_node("DungeonMapPanel")
	var expanded: Control
	var move: Button
	for child in panel.get_children():
		if child is DungeonMap:
			expanded = child
		elif child is Button and child.text == "Aller dans cette salle":
			move = child
	assert(expanded != null and move != null and move.disabled)
	expanded.room_selected.emit(2)
	assert(move.disabled)
	expanded.set("selected_room", 1)
	expanded.room_selected.emit(1)
	assert(not move.disabled)
	map_battle.state.leader = "other"
	expanded.room_selected.emit(1)
	assert(move.disabled)
	map_battle.state.leader = "leader"
	expanded.room_selected.emit(1)
	move.pressed.emit()
	assert(map_client.target == "1")
	map_app.overlay.free()
	map_battle.free()
	var scene := load("res://ui/v3_battle.tscn")
	assert(scene is PackedScene)
	var node := (scene as PackedScene).instantiate()
	assert(node is Control)
	node.free()
	print("OK — scène V3 chargée")
	quit(0)
