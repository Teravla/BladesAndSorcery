extends SceneTree

const Battle = preload("res://ui/v3_battle.gd")
const DungeonMap = preload("res://ui/dungeon_map.gd")
const Kit = preload("res://ui/kit.gd")
const Fighter = preload("res://ui/fighter.gd")
const Store = preload("res://core/store.gd")


class MapApp:
	var overlay := Control.new()
	var nakama := {"uid": "leader"}
	func modal(_back: Callable) -> Control:
		return overlay
	func close_modal() -> void:
		pass


class MapClient:
	var target := ""
	var escape_vote: Variant = null
	func next_room(room: String) -> void:
		target = room
	func escape(agree: bool) -> void:
		escape_vote = agree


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
	before.enemies[0].id = "wave-1"
	after.enemies[0].id = "wave-2"
	after.players[0].hp = before.players[0].hp
	assert(not battle._has_state_damage(before, after))
	battle.free()
	var map := DungeonMap.new()
	map.size = Vector2(400, 300)
	map.rooms = [{"id": 0, "x": 0, "y": 0, "width": 5, "height": 4, "neighbors": [1]},
		{"id": 1, "x": 10, "y": 5, "width": 4, "height": 5, "neighbors": [0]}]
	var layout: Dictionary = map._layout()
	assert(map._passages.size() == 1)
	var first := map._room_rect(map.rooms[0], layout)
	assert(map._room_at(first.position + Vector2.ONE) == 0)
	assert(map._room_at(first.end + Vector2.ONE) == -1)
	var selected := [-1]
	map.room_selected.connect(func(room_id): selected[0] = room_id)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = map._room_rect(map.rooms[1], layout).get_center()
	map._gui_input(click)
	assert(selected[0] == 1 and map.selected_room == 1)
	var before_zoom := map._room_rect(map.rooms[1], layout)
	click.button_index = MOUSE_BUTTON_WHEEL_UP
	map._gui_input(click)
	var zoomed := map._room_rect(map.rooms[1], map._layout())
	assert(zoomed.size.x > before_zoom.size.x)
	assert(zoomed.get_center().is_equal_approx(click.position))
	click.button_index = MOUSE_BUTTON_LEFT
	map.infinite = true
	assert(map.is_boss(4) and map.is_boss(9) and not map.is_locked(4))
	map.compact = true
	map._gui_input(click)
	assert(selected[0] == -1)
	map.free()
	var narrow := DungeonMap.new()
	narrow.rooms = [{"id": 0, "neighbors": [1]}, {"id": 1, "neighbors": [0]}]
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(0, 0, 3, 1)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	grid.update()
	grid.set_point_solid(Vector2i(1, 0))
	grid.set_point_solid(Vector2i(0, 0))
	grid.set_point_solid(Vector2i(2, 0))
	narrow._route_passages(grid, PackedVector2Array([Vector2(0, 0), Vector2(2, 0)]))
	assert(not narrow._route_failure and narrow._passages[0].points.size() >= 4)
	for point in narrow._passages[0].points:
		assert(point != Vector2(1, 0))
	narrow.free()
	var map_battle := Battle.new()
	var map_app := MapApp.new()
	var map_client := MapClient.new()
	map_battle.app = map_app
	map_battle.client = map_client
	map_battle.u = Kit.new()
	map_battle.u.configure({})
	var fighter := Fighter.new()
	fighter.size = Vector2(300, 450)
	fighter.setup(map_battle.u, {"kind": "Adventurer", "name": "Joueur",
		"hp": 20, "max_hp": 20, "tier": "Standard", "combat_stats": {},
		"leader": true, "active": true, "stunned": true}, -1, Store.GAMEPLAY, 1)
	var hero_panel: Panel = fighter.find_children("*", "Panel", false, false)[0]
	assert(hero_panel.get_theme_stylebox("panel").border_color == map_battle.u.RED)
	assert(fighter.has_node("TurnHalo") and fighter.has_node("Stunned"))
	assert("Chef du groupe" in fighter.target.tooltip_text and "Étourdi" in fighter.target.tooltip_text)
	fighter.free()
	fighter = Fighter.new()
	fighter.size = Vector2(300, 450)
	fighter.setup(map_battle.u, {"kind": "Adventurer", "name": "Joueur",
		"hp": 20, "max_hp": 20, "tier": "Standard", "combat_stats": {},
		"leader": true, "active": false}, -1, Store.GAMEPLAY, 1)
	assert(not fighter.has_node("TurnHalo"))
	fighter.free()
	map_battle.state = {"currentTurn": "P:other", "players": [
		{"userId": "leader", "username": "Chef"}, {"userId": "other", "username": "Lyra"}]}
	assert(map_battle._waiting_turn() == "En attente de Lyra")
	map_battle.state.currentTurn = ""
	assert(map_battle._waiting_turn() == "En attente du prochain tour")
	var event_before := {"runId": "run", "players": [{"userId": "leader", "dead": false}]}
	var event_after := {"runId": "run", "players": [{"userId": "leader", "dead": true, "stunEvents": 1}]}
	var events: Dictionary = map_battle._combat_events(event_before, event_after)
	assert(events.death and events.stunned == ["leader"])
	assert(not map_battle._combat_events(event_after, event_after).death)
	assert(map_battle._combat_events({}, event_after).stunned.is_empty())
	assert(not map_battle._combat_events({}, event_after).death)
	map_battle.dynamic = Control.new()
	map_battle.state = {"players": [{"userId": "leader", "dead": false}],
		"escapeVotes": {"other": true}}
	map_battle._escape_buttons()
	var accept: Button = map_battle.dynamic.get_node("EscapeVote")
	var reject: Button = map_battle.dynamic.get_node("ContinueVote")
	assert(not accept.disabled and not reject.disabled)
	accept.pressed.emit()
	assert(map_client.escape_vote == true)
	reject.pressed.emit()
	assert(map_client.escape_vote == false)
	map_battle.dynamic.free()
	map_battle.state = {"phase": "reward", "leader": "leader", "dungeon": "dungeon_01",
		"currentRoom": 0, "bossRoom": 2, "map": [
			{"id": 0, "x": 0, "y": 0, "width": 5, "height": 4, "neighbors": [1.0, 2.0], "cleared": true},
			{"id": 1, "x": 10, "y": 0, "width": 5, "height": 4, "neighbors": [0], "cleared": false,
				"difficulty": "faible", "density": "peu nombreux", "treasure": "ordinaire"},
			{"id": 2, "x": 20, "y": 0, "width": 5, "height": 4, "neighbors": [0], "cleared": false,
				"difficulty": "élevée", "density": "nombreux", "treasure": "rare"},
		]}
	map_battle.shortcut(KEY_M)
	var panel := map_app.overlay.get_node("DungeonMapPanel")
	var expanded: Control
	var move: Button
	for child in panel.get_children():
		if child is DungeonMap:
			expanded = child
		elif child is Button and child.text == "Aller dans cette salle":
			move = child
	assert(expanded != null and move != null and move.disabled)
	# Room 1 connects directly to room 3. Its corridor must bypass room 2.
	var plan := expanded as DungeonMap
	plan._layout()
	assert(plan._passages.size() == 2)
	var route: Dictionary = plan._passages.filter(func(p): return p.b == 2).front()
	assert(route.a == 0 and route.points.size() >= 4)
	assert(route.points[0].is_equal_approx(plan._floors[0].get_center()))
	assert(route.points[-1].is_equal_approx(plan._floors[2].get_center()))
	for i in range(1, route.points.size()):
		var a: Vector2 = route.points[i - 1]
		var b: Vector2 = route.points[i]
		assert(a.x == b.x or a.y == b.y)
		assert(not plan._floors[1].intersects(Rect2(a, b - a).abs().grow(0.17)))
	expanded.room_selected.emit(2)
	assert(move.disabled)
	map_battle.state.map[1].cleared = true
	expanded.room_selected.emit(2)
	assert(not move.disabled)
	map_battle.state.map[1].cleared = false
	map_battle.state.phase = "combat"
	expanded.room_selected.emit(1)
	assert(move.disabled)
	map_battle.state.phase = "reward"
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
