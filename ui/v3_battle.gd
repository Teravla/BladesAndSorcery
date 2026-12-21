extends Control

const Dungeons = preload("res://core/dungeons.gd")
const Fighter = preload("res://ui/fighter.gd")
const Inventory = preload("res://ui/inventory.gd")
const Items = preload("res://core/items.gd")
const Store = preload("res://core/store.gd")
const DungeonMap = preload("res://ui/dungeon_map.gd")
const HERO_NAMES := {
	"ADVENTURER": "Aventurier", "WARRIOR": "Guerrier", "ROGUE": "Voleur",
	"HUNTER": "Chasseur", "MAGE": "Mage", "NECROMANCER": "Nécromancien",
	"ALCHEMIST": "Alchimiste",
}
const HERO_ART := {
	"ADVENTURER": "Adventurer", "WARRIOR": "Warrior", "ROGUE": "Rogue",
	"HUNTER": "Archer", "MAGE": "Sorcerer", "NECROMANCER": "Necromancer",
	"ALCHEMIST": "Alchemist",
}
const ENEMY_ART := {
	"ASSASSIN": "Assassin", "GOBLIN": "Goblin", "LICH": "Lich",
	"SLIME": "Slime", "SUCCUBUS": "Succubus", "WOLF": "Wolf",
}

var app
var u
var client
var state: Dictionary = {}
var _state_queue: Array[Dictionary] = []
var _processing_state_queue := false
var _animating := false
var dungeons: Dictionary = {}
var progress_error := ""
var unlocked_heroes: Array[String] = []
var _run_id := ""
var _lost := false
var dynamic: Control
var event_layer: Control
var dungeon_choice: OptionButton
var dungeon_help: Label
var search_button: Button
var selection_countdown: Label
var _selection_deadline := 0
var _inventory_panel: Panel
var _frame_layers: Array[Control] = []
var return_button: Button
var _reward_run_id := ""
var _reward_amount := 0


func setup(root) -> void:
	app = root
	u = app.u
	app.modal_back = leave
	var title = u.label(self, "Blades & Sorcery · Taverne", Rect2(250, 25, 940, 50), 28, u.GOLD, u.CENTER, true)
	title.name = "Title"
	var status = u.label(self, "Choisissez un donjon pour rechercher un groupe.", Rect2(70, 75, 1300, 38), 18, u.SEA, u.CENTER)
	status.name = "Status"
	dungeon_choice = OptionButton.new()
	dungeons = Dungeons.load_catalog()
	for hero in app.nakama.profile.get("heroes", {"ADVENTURER": true}):
		unlocked_heroes.append(hero)
	if dungeons.is_empty():
		progress_error = "Impossible de charger le catalogue des donjons."
	_refresh_dungeons()
	u.place(self, dungeon_choice, Rect2(410, 125, 400, 48))
	dungeon_help = u.label(self, "Survolez un donjon verrouillé pour voir ses conditions.",
		Rect2(410, 180, 720, 36), 16, u.MUTED)
	search_button = u.button(self, "Rechercher un groupe", Rect2(830, 125, 300, 48),
		_search_selected, "primary")
	if not progress_error.is_empty():
		status.text = progress_error
		search_button.disabled = true
	dynamic = Control.new()
	dynamic.name = "AdventureContent"
	add_child(dynamic)
	event_layer = Control.new()
	event_layer.name = "CombatEvents"
	event_layer.mouse_filter = MOUSE_FILTER_IGNORE
	event_layer.z_index = 30
	add_child(event_layer)

	client = preload("res://network/nakama_v3.gd").new()
	add_child(client)
	client.start(app.nakama)
	app.nakama.lost.connect(_connection_lost)
	client.search_started.connect(func():
		status.text = "Recherche d'un salon…"
		search_button.disabled = true
		dungeon_choice.disabled = true
	)
	client.search_stopped.connect(func():
		status.text = "Recherche annulée."
		search_button.disabled = false
		dungeon_choice.disabled = false
	)
	client.joining.connect(func():
		status.text = "Connexion à un salon…"
		search_button.disabled = true
		dungeon_choice.disabled = true
	)
	client.match_error.connect(func(message):
		status.text = str(message)
		if state.is_empty():
			search_button.disabled = false
			dungeon_choice.disabled = false
		elif client.match_id.is_empty():
			_disable_actions()
	)
	client.matched.connect(func():
		status.text = "Salon Nakama rejoint."
		search_button.disabled = true
		dungeon_choice.disabled = true
	)
	client.state_received.connect(func(next_state): _state(next_state))
	return_button = u.button(self, "Retour", Rect2(1180, 835, 180, 45), leave, "ghost")
	return_button.name = "Return"
	if not app.nakama.active_run.is_empty():
		search_button.text = "Reprendre l’expédition"
		dungeon_choice.disabled = true


func _exit_tree() -> void:
	if is_instance_valid(app.nakama) and app.nakama.lost.is_connected(_connection_lost):
		app.nakama.lost.disconnect(_connection_lost)
	if is_instance_valid(client):
		client.stop()
	_state_queue.clear()


func _process(_delta: float) -> void:
	if _lost and app.nakama.is_socket_ready() and state.is_empty():
		_lost = false
		search_button.disabled = false
		dungeon_choice.disabled = false
		$Status.text = "Connexion rétablie."
	if is_instance_valid(selection_countdown):
		var remaining := maxi(0, _selection_deadline - Time.get_ticks_msec())
		selection_countdown.text = "Temps restant : %d s" % ceili(float(remaining) / 1000.0)


func leave() -> void:
	app.navigate("lobby", "start_menu")


func back() -> void:
	leave()


func shortcut(key: Key) -> void:
	if state.get("phase") not in ["combat", "reward", "ended"]:
		return
	if key == KEY_M and state.phase in ["combat", "reward"]:
		_show_map()
	elif key == KEY_I:
		if not _animating:
			inventory()
	elif key >= KEY_1 and key <= KEY_3 and _can_attack():
		var index := int(key) - int(KEY_1)
		if index < state.enemies.size() and int(state.enemies[index].hp) > 0:
			client.attack(str(state.enemies[index].id))


func set_background_bounds(bounds: Rect2) -> void:
	$Tint.position = bounds.position
	$Tint.size = bounds.size
	for layer in _frame_layers:
		if is_instance_valid(layer):
			layer.position.x = bounds.position.x
			layer.size.x = bounds.size.x
			if layer is ColorRect:
				layer.size.y = bounds.end.y - layer.position.y


func _search_selected() -> void:
	if not progress_error.is_empty() or dungeon_choice.selected < 0:
		$Status.text = progress_error if not progress_error.is_empty() else "Aucun donjon disponible."
		return
	var dungeon: String = dungeon_choice.get_item_metadata(dungeon_choice.selected)
	var model := Dungeons.by_transport(dungeons, dungeon)
	if model.is_empty() or not Dungeons.is_unlocked(model, _progress_summary()):
		$Status.text = "Ce donjon est verrouillé."
		return
	if not client.nakama.is_socket_ready():
		$Status.text = "Connexion à Nakama indisponible. Attendez la reconnexion puis réessayez."
		return
	client.search(dungeon)


func _connection_lost() -> void:
	_lost = true
	search_button.disabled = true
	dungeon_choice.disabled = true
	_disable_actions()
	$Status.text = progress_error + " Connexion perdue." if not progress_error.is_empty() \
		else "Connexion perdue. Reconnexion en cours…"


func _disable_actions() -> void:
	for button in dynamic.find_children("*", "Button", true, false):
		if button.name not in ["RetrySave", "RetryReward"]:
			button.disabled = true


func _progress_summary() -> Dictionary:
	return app.nakama.profile


func _refresh_dungeons() -> void:
	var summary := _progress_summary()
	dungeon_choice.clear()
	for dungeon in dungeons.values():
		var unlocked: bool = progress_error.is_empty() and Dungeons.is_unlocked(dungeon, summary)
		var index := dungeon_choice.item_count
		dungeon_choice.add_item("%s    %s" % [dungeon.id, dungeon.name])
		dungeon_choice.set_item_metadata(index, dungeon.transport)
		dungeon_choice.set_item_disabled(index, not unlocked)
		var hint := Dungeons.describe_conditions(dungeon)
		dungeon_choice.get_popup().set_item_tooltip(index, hint if unlocked else "Verrouillé\n" + hint)


func _clear_dynamic() -> void:
	u.clear(dynamic)
	_frame_layers.clear()


func _state(next_state: Dictionary) -> void:
	_state_queue.append(next_state.duplicate(true))
	if not _processing_state_queue:
		_drain_state_queue()


func _drain_state_queue() -> void:
	_processing_state_queue = true
	while is_inside_tree() and not _state_queue.is_empty():
		await _apply_state(_state_queue.pop_front())
	_processing_state_queue = false


func _apply_state(next_state: Dictionary) -> void:
	var refresh_inventory: bool = is_instance_valid(_inventory_panel) and _inventory_panel.is_inside_tree() and app.overlay.visible
	var refresh_map: bool = app.overlay.visible and app.overlay.get_node_or_null("DungeonMapPanel") != null
	var previous_state := state
	_animating = u.animated and _has_state_damage(previous_state, next_state)
	var was_selection: bool = state.get("phase") == "selection"
	state = next_state
	_lost = false
	if state.phase == "selection":
		var deadline := Time.get_ticks_msec() + clampi(int(state.get("selectionRemainingMs", 0)), 0, 20000)
		_selection_deadline = mini(_selection_deadline, deadline) if was_selection else deadline
	else:
		_selection_deadline = 0
	dungeon_choice.hide()
	dungeon_help.hide()
	search_button.hide()
	selection_countdown = null
	_clear_dynamic()
	var status := get_node("Status") as Label
	var dungeon := Dungeons.by_transport(dungeons, str(state.dungeon))
	var number := int(state.currentRoom) + 1 if not state.get("map", []).is_empty() else int(state.room)
	status.text = "Salle %d · %s" % [number, str(dungeon.get("name", state.dungeon))]
	if state.get("leader") == app.nakama.uid:
		status.text += " · Vous êtes chef"
	$Title.text = "Blades & Sorcery · Préparation" if state.phase == "selection" else "Blades & Sorcery · Expédition"
	$Tint.color.a = 0.82 if state.phase == "selection" else 0.25
	return_button.position = Vector2(1150, 835) if state.phase == "selection" else Vector2(1150, 25)
	return_button.size.x = 230
	return_button.text = "Retour au lobby"
	var run_id: Variant = state.get("runId")
	_run_id = run_id if run_id is String else ""
	if state.phase == "ended":
		_reward_amount = int(state.rewards[app.nakama.uid])
		_reward_run_id = _run_id
	if state.phase == "selection":
		_selection(status)
		_announce_phase(previous_state)
	else:
		_expedition(status)
		_announce_phase(previous_state)
		_show_combat_events(previous_state)
		var should_refresh_after_animation := _animating
		await _animate_state_change(previous_state)
		_animating = false
		if should_refresh_after_animation and _state_queue.is_empty() and is_inside_tree():
			_clear_dynamic()
			_expedition(status)
	if _lost:
		_disable_actions()
	if refresh_inventory:
		inventory()
	elif refresh_map and state.phase in ["combat", "reward"]:
		_show_map()
	elif refresh_map:
		app.close_modal()


func _expedition(status: Label) -> void:
	var bottom: TextureRect = u.shade(dynamic, Rect2(0, 445, 1440, 240),
		[Color("080e1400"), Color("070b12e6")], true)
	var footer: ColorRect = u.color_rect(dynamic, Rect2(0, 685, 1440, 215), Color("0e141e"))
	_frame_layers.assign([bottom, footer])
	set_background_bounds(app.background_bounds())
	var count: int = state.players.size()
	for i in count:
		var player: Dictionary = state.players[i]
		var hero_id := str(player.hero)
		if not HERO_ART.has(hero_id):
			push_error("Portrait de héros inconnu : " + hero_id)
			continue
		var name: String = HERO_NAMES.get(hero_id, hero_id)
		name += " · vous" if player.userId == app.nakama.uid else " · " + str(player.get("username", player.userId))
		var actor := _actor(player, HERO_ART[hero_id], name)
		actor.active = state.currentTurn == "P:" + str(player.userId)
		actor.leader = player.userId == state.leader
		actor.stunned = player.get("pendingStun", false)
		var fighter := _place_fighter(actor, -1, i, count, mini(2, count), 23.0, 568.0)
		fighter.name = "Hero" + str(i)
		if player.dead:
			fighter.mark_fallen("Mort", false)
		elif player.userId == app.nakama.uid:
			fighter.target.disabled = true
			fighter.target.mouse_default_cursor_shape = Control.CURSOR_ARROW
		else:
			fighter.target.mouse_default_cursor_shape = Control.CURSOR_ARROW
	count = state.enemies.size()
	for i in count:
		var enemy: Dictionary = state.enemies[i]
		var enemy_id := str(enemy.type)
		if not ENEMY_ART.has(enemy_id):
			push_error("Portrait d'ennemi inconnu : " + enemy_id)
			continue
		var enemy_name := str(enemy.get("name", enemy_id.capitalize()))
		if not str(enemy.get("boss", "")).is_empty():
			for dungeon in dungeons.values():
				if str(dungeon.boss.attributes.id) == str(enemy.boss):
					enemy_name = str(dungeon.boss.attributes.name)
					break
		var actor := _actor(enemy, ENEMY_ART[enemy_id], enemy_name)
		var columns := 3 if count in [5, 6] else mini(4, count)
		var fighter := _place_fighter(actor, i, i, count, columns, 616.0, 802.0)
		fighter.name = "Enemy" + str(i)
		fighter.chosen.connect(func(id = str(enemy.id)): client.attack(id))
		if int(enemy.hp) <= 0:
			fighter.mark_fallen("Vaincu", false)
		else:
			fighter.target.disabled = not _can_attack()

	_hero_stats()
	if int(state.get("bossWave", 0)) > 0 and state.phase == "combat":
		u.label(dynamic, "Vague %d / 3" % int(state.bossWave), Rect2(1100, 76, 280, 36),
			18, u.GOLD, u.RIGHT, true)
	var bag: Button = u.button(dynamic, "Inventaire", Rect2(1110, 705, 270, 44), inventory, "primary")
	bag.name = "Inventory"
	bag.disabled = _animating
	if state.phase == "combat":
		_combat(status)
	elif state.phase == "reward":
		_reward(status)
	elif state.phase == "ended":
		var outcome := "Fin : " + str(state.endReason)
		if state.endReason == "team_wipe":
			outcome = "You have fallen." if state.players.size() == 1 else "Your party has fallen."
		u.label(dynamic, outcome, Rect2(620, 710, 450, 45), 22, u.GOLD, u.CENTER, true)
		if _reward_run_id == _run_id and not _run_id.is_empty():
			u.label(dynamic, "Récompense : %d or" % _reward_amount, Rect2(620, 755, 450, 40), 18, u.SEA, u.CENTER)
		u.button(dynamic, "Retour à la taverne", Rect2(1110, 765, 270, 50), leave, "primary")
	if not state.get("map", []).is_empty() and state.phase in ["combat", "reward"]:
		var minimap := _new_map()
		minimap.name = "Minimap"
		minimap.compact = true
		minimap.tooltip_text = "Ouvrir la carte du donjon (M)"
		u.place(dynamic, minimap, Rect2(35, 18, 272, 108))
		minimap.room_selected.connect(func(_room_id): _show_map())
	var log_y := 825
	for entry in state.log.slice(maxi(0, state.log.size() - 2)):
		var line: Label = u.label(dynamic, str(entry), Rect2(600, log_y, 480, 25), 13, u.MUTED)
		line.mouse_filter = MOUSE_FILTER_PASS
		line.tooltip_text = line.text
		log_y += 26


func _actor(entity: Dictionary, art: String, caption: String) -> Dictionary:
	return {"kind": art, "name": caption, "hp": int(entity.hp), "max_hp": int(entity.maxHp),
		"tier": "Boss" if not str(entity.get("boss", "")).is_empty() else "Standard", "combat_stats": entity.get("stats", {}),
		"modifiers": entity.get("modifiers", {}),
		"damage_type": entity.get("damageType", "")}


func _place_fighter(actor: Dictionary, index: int, i: int, count: int, columns: int, left: float, width: float) -> Fighter:
	var rows := ceili(float(count) / columns)
	var row := floori(float(i) / columns)
	var w := minf(380, width / columns)
	var h := minf(451, 518.0 / rows)
	var n := mini(columns, count - row * columns)
	var x := left + (width - n * w) / 2.0 + (i % columns) * w
	var fighter := Fighter.new()
	u.place(dynamic, fighter, Rect2(x, 660 - (rows - row) * h, w, h - 5))
	fighter.setup(u, actor, index, Store.GAMEPLAY, count, rows > 1 or columns > 1)
	return fighter


func _can_attack() -> bool:
	return not _lost and not _animating and state.get("phase") == "combat" \
		and state.get("currentTurn") == "P:" + app.nakama.uid


func _hero_stats() -> void:
	var own = _own_player()
	if own == null:
		return
	var stats: Dictionary = own.get("stats", {})
	u.label(dynamic, HERO_NAMES.get(str(own.hero), str(own.hero)), Rect2(35, 698, 500, 32), 20, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	if stats.is_empty():
		return
	var rows := _hero_stat_rows(own)
	for i in rows.size():
		var row: Dictionary = rows[i]
		var column := floori(float(i) / 6.0)
		var y := 735 + (i % 6) * 21
		var line: Label = u.label(dynamic, "%s : %s" % [row.label, row.value],
			Rect2(35 + column * 185, y, 180, 20), 12, u.IVORY)
		line.tooltip_text = "%s : %s" % [row.label, row.value]


func _hero_stat_rows(own: Dictionary) -> Array[Dictionary]:
	var stats: Dictionary = own.get("stats", {})
	var rows: Array[Dictionary] = [
		{"label": "PV", "value": "%d / %d" % [int(own.get("hp", 0)), int(own.get("maxHp", 0))]},
		{"label": "Régénération", "value": "%d · %d %%" % [
			int(stats.get("RegenValue", 0)), int(stats.get("RegenChance", 0))]},
		{"label": "Dégâts", "value": "%d–%d · %s" % [
			int(stats.get("DamageMin", 0)), int(stats.get("DamageMax", 0)),
			str(Items.DAMAGE.get(str(own.get("damageType", "")), own.get("damageType", "")))]},
		{"label": "Précision", "value": "%d %%" % int(stats.get("Accuracy", 0))},
		{"label": "Vitesse", "value": str(stats.get("Speed", 0))},
		{"label": "Absorption", "value": str(stats.get("Soak", 0))},
		{"label": "Esquive", "value": "%d %%" % int(stats.get("Dodge", 0))},
		{"label": "Étourdissement", "value": "%d %%" % int(stats.get("Stun", 0))},
		{"label": "Critique", "value": "%d %%" % int(stats.get("CritChance", 0))},
		{"label": "Rés. étourdissement", "value": "%d %%" % int(stats.get("BaseStunResistance", 0))},
	]
	var modifiers: Dictionary = own.get("modifiers", {})
	for kind in Items.DAMAGE:
		if not modifiers.has(kind):
			continue
		var amount := roundi((float(modifiers.get(kind, 1.0)) - 1.0) * 100)
		rows.append({"label": "Rés. " + str(Items.DAMAGE[kind]), "value": "%+d %%" % amount})
	return rows


func _announce_phase(previous: Dictionary) -> void:
	var old_phase: String = str(previous.get("phase", ""))
	var phase: String = str(state.get("phase", ""))
	if phase == "selection" and old_phase != "selection":
		app.soundtrack("launch_menu")
	elif phase == "combat" and old_phase != "combat":
		app.soundtrack("fight_room")
	elif phase == "ended" and old_phase != "ended":
		app.soundtrack("start_menu")
	if old_phase == "combat" and phase == "reward":
		app.sound("room_cleared")
	if phase == "ended" and state.get("endReason") == "team_wipe":
		app.sound("hero_death")


func _has_state_damage(previous: Dictionary, next_state: Dictionary) -> bool:
	return not _state_damage_sequence(previous, next_state).is_empty()


func _state_damage_sequence(previous: Dictionary, next_state: Dictionary) -> Array[Dictionary]:
	var hits: Array[Dictionary] = []
	if previous.get("phase") != "combat" or next_state.get("phase") not in ["combat", "reward", "ended"] \
			or int(previous.get("room", -1)) != int(next_state.get("room", -2)):
		return hits
	for i in mini(previous.get("enemies", []).size(), next_state.get("enemies", []).size()):
		var before: Dictionary = previous.enemies[i]
		var after: Dictionary = next_state.enemies[i]
		if before.get("id") == after.get("id") and int(after.hp) < int(before.hp):
			hits.append({"enemy": true, "index": i, "before": before, "after": after})
	for i in mini(previous.get("players", []).size(), next_state.get("players", []).size()):
		var before: Dictionary = previous.players[i]
		var after: Dictionary = next_state.players[i]
		if int(after.hp) < int(before.hp):
			hits.append({"enemy": false, "index": i, "before": before, "after": after})
	return hits


func _combat_events(previous: Dictionary, next_state: Dictionary) -> Dictionary:
	var result := {"death": false, "stunned": []}
	if previous.is_empty() or previous.get("runId") != next_state.get("runId"):
		return result
	for player in next_state.get("players", []):
		for old in previous.get("players", []):
			if old.get("userId") != player.get("userId"):
				continue
			if player.get("userId") == app.nakama.uid and not old.get("dead", false) and player.get("dead", false):
				result.death = true
			if int(player.get("stunEvents", 0)) > int(old.get("stunEvents", 0)):
				result.stunned.append(str(player.userId))
			break
	return result


func _show_combat_events(previous: Dictionary) -> void:
	var events := _combat_events(previous, state)
	for id in events.stunned:
		for i in state.players.size():
			if str(state.players[i].userId) != id:
				continue
			var fighter := dynamic.get_node_or_null("Hero%d" % i) as Fighter
			if fighter != null:
				var notice: Label = u.label(event_layer, "ÉTOURDI !",
					Rect2(fighter.position + Vector2(0, 20), Vector2(fighter.size.x, 40)),
					21, u.GOLD, u.CENTER, true)
				notice.name = "StunNotice"
				notice.add_theme_color_override("font_outline_color", Color("160d0a"))
				notice.add_theme_constant_override("outline_size", 6)
				var tween := create_tween()
				tween.tween_interval(2.0)
				tween.tween_property(notice, "modulate:a", 0.0, 0.4)
				tween.tween_callback(notice.queue_free)
			break
	if events.death:
		var banner := Control.new()
		banner.name = "DeathBanner"
		banner.mouse_filter = MOUSE_FILTER_IGNORE
		u.place(event_layer, banner, Rect2(0, 0, 1440, 900))
		u.color_rect(banner, Rect2(0, 0, 1440, 900), Color("14070ac7"))
		var label: Label = u.label(banner, "YOU'RE DEAD", Rect2(120, 335, 1200, 180), 76, u.RED, u.CENTER, true)
		label.add_theme_color_override("font_outline_color", Color("090609"))
		label.add_theme_constant_override("outline_size", 8)
		var tween := create_tween()
		tween.tween_interval(2.0)
		tween.tween_property(banner, "modulate:a", 0.0, 0.6)
		tween.tween_callback(banner.queue_free)


func _animate_state_change(previous: Dictionary) -> void:
	for hit in _state_damage_sequence(previous, state):
		var enemy: bool = hit.enemy
		var index: int = hit.index
		var target_name := "Enemy" if enemy else "Hero"
		var target := dynamic.get_node_or_null("%s%d" % [target_name, index]) as Fighter
		if target == null:
			continue
		var attacker := _attacking_hero(previous) if enemy else _first_living_enemy()
		await _animate_hit(attacker, target, hit.before, hit.after, enemy)
		if not is_inside_tree():
			return


func _attacking_hero(snapshot: Dictionary) -> Fighter:
	var active_id := str(snapshot.get("currentTurn", "")).trim_prefix("P:")
	for i in snapshot.get("players", []).size():
		if str(snapshot.players[i].get("userId", "")) == active_id:
			return dynamic.get_node_or_null("Hero%d" % i) as Fighter
	return null


func _first_living_enemy() -> Fighter:
	for i in state.enemies.size():
		if int(state.enemies[i].hp) > 0:
			var fighter := dynamic.get_node_or_null("Enemy%d" % i) as Fighter
			if fighter != null:
				return fighter
	return null


func _animate_hit(attacker: Fighter, defender: Fighter, before: Dictionary, after: Dictionary,
		enemy: bool) -> void:
	var final_phase: bool = state.phase in ["reward", "ended"]
	var animation_speed := maxf(float(ProjectSettings.get_setting("gameplay/combat_animation_speed", 2.0)), 0.1)
	if not u.animated:
		if not final_phase:
			app.sound("enemy_death" if enemy and int(after.hp) <= 0 else
				("hero_death" if not enemy and int(after.hp) <= 0 else "punch"))
		return
	if is_instance_valid(attacker):
		attacker.lunge(0.58 / animation_speed)
		await get_tree().create_timer(0.55 / animation_speed).timeout
		if not is_inside_tree():
			return
	if int(after.hp) <= 0:
		if not final_phase:
			app.sound("enemy_death" if enemy else "hero_death")
		return
	if not final_phase:
		app.sound("punch")
	var impact_duration := 0.5 / animation_speed
	if u.visual_effects:
		defender.impact({
			"hit": true, "damage": int(before.hp) - int(after.hp), "critical": false,
			"dead": false, "target_hp": int(after.hp),
		}, impact_duration)
	else:
		defender.health(int(after.hp))
	await get_tree().create_timer(impact_duration).timeout


func _selection(status: Label) -> void:
	var dungeon := Dungeons.by_transport(dungeons, str(state.dungeon))
	status.text = "Préparation du groupe · " + str(dungeon.get("name", state.dungeon))
	u.label(dynamic, "Équipe · %d/4" % state.players.size(), Rect2(70, 145, 500, 45), 22, u.GOLD)
	var y := 205
	for player in state.players:
		var hero: String = str(player.get("hero", ""))
		var hero_name: String = HERO_NAMES.get(hero, "Aventurier par défaut")
		var name: String = str(player.get("username", player.userId))
		if player.userId == app.nakama.uid:
			name += " (vous)"
		u.label(dynamic, name, Rect2(70, y, 300, 32), 19, u.IVORY)
		u.label(dynamic, "Ready" if player.get("ready", false) else "En attente",
			Rect2(390, y, 155, 32), 17, u.SEA if player.get("ready", false) else u.MUTED)
		u.label(dynamic, hero_name, Rect2(70, y + 34, 330, 32), 16, u.MUTED)
		if state.players.size() == 1:
			u.label(dynamic, "Chef du groupe", Rect2(390, y + 33, 190, 32), 17, u.GOLD)
		else:
			var voted: bool = state.get("leaderVotes", {}).get(app.nakama.uid) == player.userId
			u.button(dynamic, "Votre vote" if voted else "Voter chef", Rect2(390, y + 33, 155, 32),
				func(id = str(player.userId)): client.vote_leader(id), "selected" if voted else "ghost")
		var gear: Dictionary = player.get("equipment", {})
		if not gear.is_empty():
			var detail: Label = u.label(dynamic, " · ".join(gear.values()), Rect2(70, y + 66, 475, 26), 15, u.GOLD)
			detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			detail.tooltip_text = "\n".join(gear.values())
			detail.mouse_filter = Control.MOUSE_FILTER_PASS
		y += 100

	u.label(dynamic, "Choisissez votre héros", Rect2(620, 145, 500, 45), 22, u.GOLD)
	selection_countdown = u.label(dynamic, "", Rect2(1120, 145, 250, 45), 19, u.SEA, u.CENTER)
	selection_countdown.name = "SelectionCountdown"
	_process(0.0)
	var own = _own_player()
	var selected := str(own.get("hero", "")) if own else ""
	var index := 0
	for hero in HERO_NAMES:
		var x := 620 + (index % 3) * 235
		var hero_y := 225 + int(index / 3) * 65
		var button: Button = u.button(dynamic, HERO_NAMES[hero], Rect2(x, hero_y, 215, 50),
			func(h = hero): client.select_hero(h), "selected" if selected == hero else "normal")
		button.name = "Hero" + hero
		button.disabled = own == null or hero not in unlocked_heroes
		if hero not in unlocked_heroes:
			button.tooltip_text = "Terminez de nouveaux donjons pour débloquer les héros."
		index += 1
	u.label(dynamic, "L'Aventurier est disponible dès le début.", Rect2(620, 445, 700, 35), 16, u.MUTED)
	var is_ready: bool = own != null and own.get("ready", false)
	var ready_button: Button = u.button(dynamic, "Annuler Ready" if is_ready else "Ready",
		Rect2(820, 505, 260, 55), func(): client.ready(not is_ready), "primary")
	ready_button.name = "Ready"
	ready_button.disabled = own == null
	if state.players.size() > 1:
		u.label(dynamic, "Le départ est immédiat lorsque tout le groupe est prêt.",
			Rect2(600, 570, 740, 48), 16, u.MUTED, u.CENTER)
	if state.players.size() == 1 and own != null:
		ready_button.position.x = 660
		var solo: Button = u.button(dynamic, "Partir seul", Rect2(960, 505, 260, 55),
			func(): client.start_solo(), "multiplayer")
		solo.name = "StartSolo"
		u.label(dynamic, "Ready ou Partir seul lancent immédiatement l’expédition.",
			Rect2(600, 570, 740, 48), 16, u.MUTED, u.CENTER)


func _combat(status: Label) -> void:
	if _animating:
		u.label(dynamic, "Animations en cours…", Rect2(600, 700, 490, 38), 18, u.MUTED, u.CENTER)
	elif _can_attack():
		u.label(dynamic, "À votre tour · cliquez sur un ennemi", Rect2(600, 700, 490, 38), 18, u.SEA, u.CENTER, true)
		var own = _own_player()
		var actions: Array[Dictionary] = []
		if own and own.ability == "healing_potion" and not own.potionUsed:
			actions.append({"label": "Potion", "action": func(): client.potion()})
			for player in state.players:
				if player.userId != app.nakama.uid and not player.dead and int(player.hp) < int(player.maxHp):
					actions.append({"label": "Soigner " + str(player.get("username", player.userId)),
						"action": func(id = str(player.userId)): client.potion(id)})
		if own and own.ability == "reanimate" and not own.reanimateUsed:
			actions.append({"label": "Réanimer", "action": func(): client.reanimate()})
		if own and own.ability == "bodyguard" and not own.bodyguardUsed:
			for player in state.players:
				if player.userId != app.nakama.uid and not player.dead:
					actions.append({"label": "Protéger " + str(player.get("username", player.userId)),
						"action": func(id = str(player.userId)): client.bodyguard(id)})
		for i in actions.size():
			u.button(dynamic, actions[i].label, Rect2(600 + (i % 2) * 245, 745 + int(i / 2) * 40, 235, 38),
				actions[i].action, "ghost")
	else:
		u.label(dynamic, _waiting_turn(), Rect2(600, 700, 490, 38), 18, u.MUTED, u.CENTER)
	_escape_buttons()


func _waiting_turn() -> String:
	var turn := str(state.get("currentTurn", ""))
	if turn.begins_with("P:"):
		var id := turn.trim_prefix("P:")
		for player in state.get("players", []):
			if str(player.userId) == id:
				return "En attente de " + str(player.get("username", id))
	return "En attente du prochain tour"


func _reward(status: Label) -> void:
	var material := ""
	for drop in state.get("loot", []):
		if drop.type == "Resource":
			material = " · " + str(drop.id)
	u.label(dynamic, "Salle sécurisée" + material, Rect2(600, 700, 490, 45), 22, u.GOLD, u.CENTER)
	if state.leader == app.nakama.uid and state.get("map", []).is_empty():
		var next_button: Button = u.button(dynamic, "Salle suivante", Rect2(600, 755, 235, 44), func(): client.next_room(), "primary")
		next_button.name = "NextRoom"
	elif state.leader == app.nakama.uid and int(state.get("bossRoom", -1)) >= 0 \
			and str(state.dungeon) != "hell" and state.map[int(state.bossRoom)].cleared:
		var finish_button: Button = u.button(dynamic, "Terminer", Rect2(600, 755, 235, 44), func(): client.next_room("finish"), "primary")
		finish_button.name = "NextRoom"
	elif not state.get("map", []).is_empty():
		var caption := "Choisir une salle   [M]" if state.leader == app.nakama.uid else "Voir la carte   [M]"
		u.button(dynamic, caption, Rect2(680, 755, 330, 48), _show_map, "primary")
	_escape_buttons()


func _new_map() -> DungeonMap:
	var view := DungeonMap.new()
	view.rooms = state.map
	view.current_room = int(state.currentRoom)
	view.boss_room = int(state.get("bossRoom", -1))
	view.infinite = state.dungeon == "hell"
	return view


func _show_map() -> void:
	var rooms: Array = state.get("map", [])
	if rooms.is_empty():
		return
	var overlay = app.modal(app.close_modal)
	var panel: Panel = u.panel(overlay, Rect2(104, 66, 1232, 768))
	panel.name = "DungeonMapPanel"
	var dungeon := Dungeons.by_transport(dungeons, str(state.dungeon))
	u.label(panel, "Carte du donjon", Rect2(32, 13, 540, 47), 30, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	u.label(panel, str(dungeon.get("name", state.dungeon)), Rect2(34, 55, 550, 32), 18, u.MUTED)
	var secured := rooms.filter(func(room): return room.get("cleared", false)).size()
	u.label(panel, "Salles sécurisées   %d / %d" % [secured, rooms.size()],
		Rect2(644, 21, 350, 36), 18, u.IVORY, u.RIGHT)
	u.color_rect(panel, Rect2(724, 66, 270, 4), Color("32404b"))
	u.color_rect(panel, Rect2(724, 66, 270.0 * secured / rooms.size(), 4), u.SEA)
	u.button(panel, "Fermer", Rect2(1032, 26, 168, 48), app.close_modal)
	var map_view := _new_map()
	map_view.name = "Map"
	u.place(panel, map_view, Rect2(32, 104, 810, 552))
	var details: Panel = u.panel(panel, Rect2(866, 104, 334, 552), "inset")
	var heading: Label = u.label(details, "", Rect2(20, 23, 294, 52), 27, u.IVORY, u.CENTER, true)
	var status: Label = u.label(details, "", Rect2(20, 76, 294, 36), 18, u.GOLD, u.CENTER)
	var values := {}
	var index := 0
	var titles := {"difficulty": "Difficulté", "density": "Ennemis", "treasure": "Trésor"}
	var secured_values := {"difficulty": "Aucun danger", "density": "Vaincus", "treasure": "Récupéré"}
	for key in titles:
		var y := 144 + index * 59
		u.color_rect(details, Rect2(22, y, 290, 1), Color("293543"))
		u.label(details, titles[key], Rect2(22, y, 110, 58), 16, u.MUTED)
		values[key] = u.label(details, "", Rect2(132, y, 180, 58), 17, u.IVORY, u.RIGHT)
		index += 1
	u.color_rect(details, Rect2(22, 321, 290, 1), Color("293543"))
	var hint: Label = u.paragraph(details, "", Rect2(22, 336, 290, 120), 17, u.MUTED, u.CENTER)
	var move: Button = u.button(panel, "Aller dans cette salle", Rect2(888, 578, 290, 54), func():
		var target := str(map_view.selected_room)
		app.close_modal()
		client.next_room(target), "primary")
	map_view.room_selected.connect(func(room_id):
		map_view.selected_room = room_id
		var room: Dictionary = rooms[room_id]
		var current: bool = room_id == map_view.current_room
		var cleared: bool = room.get("cleared", false)
		var locked := map_view.is_locked(room_id)
		heading.text = "Salle %02d" % (room_id + 1)
		if map_view.is_boss(room_id):
			heading.text += " · Boss"
		status.text = "Vous êtes ici" if current else ("Sécurisée" if cleared else "Inexplorée")
		status.add_theme_color_override("font_color", u.GOLD if current else (u.SEA if cleared else u.MUTED))
		for key in values:
			var value := str(room.get(key, "—"))
			values[key].text = secured_values[key] if cleared else value.left(1).to_upper() + value.substr(1)
			var color: Color = u.RED if value == "élevée" else (u.GOLD if value == "rare" else u.IVORY)
			values[key].add_theme_color_override("font_color", u.MUTED if cleared else color)
		move.disabled = true
		if locked:
			status.text = "Verrouillée"
			status.add_theme_color_override("font_color", u.RED)
			hint.text = "Sécurisez toutes les autres salles pour accéder au boss."
		elif state.phase != "reward":
			hint.text = "Terminez le combat pour vous déplacer."
		elif state.leader != app.nakama.uid:
			hint.text = "Le chef du groupe choisit la prochaine salle."
		elif current:
			hint.text = "Choisissez une salle reliée à votre position par un chemin doré."
		elif not map_view.adjacent(room_id):
			hint.text = "Aucun passage direct. Choisissez une salle voisine."
		else:
			hint.text = "Vous pouvez repasser ici sans combattre." if cleared else "Le combat commencera dès votre entrée."
			move.disabled = false
	)
	map_view.room_selected.emit(map_view.current_room)
	map_view.add_legend(panel, Vector2(32, 670))
	u.label(panel, "Molette pour zoomer   ·   Clic droit maintenu pour déplacer la carte",
		Rect2(32, 714, 810, 32), 15, u.MUTED, u.CENTER)
	u.label(panel, "Vous êtes chef" if state.leader == app.nakama.uid else "Membre du groupe",
		Rect2(866, 680, 334, 48), 17, u.SEA, u.CENTER)


func _escape_buttons() -> void:
	var own = _own_player()
	if own == null or own.dead:
		return
	var pending: bool = not state.get("escapeVotes", {}).is_empty()
	var votes: Dictionary = state.get("escapeVotes", {})
	var voted: bool = votes.has(app.nakama.uid)
	var vote: Button = u.button(dynamic, "Accepter l’extraction" if pending else "Proposer extraction",
		Rect2(1110, 755, 270, 44), func(): client.escape(true),
		"selected" if voted and votes[app.nakama.uid] else "ghost")
	vote.name = "EscapeVote"
	vote.disabled = _animating
	if pending:
		var reject: Button = u.button(dynamic, "Refuser l’extraction", Rect2(1110, 805, 270, 44),
			func(): client.escape(false), "selected" if voted and not votes[app.nakama.uid] else "ghost")
		reject.name = "ContinueVote"
		reject.disabled = _animating


func inventory() -> void:
	if state.get("phase") not in ["combat", "reward", "ended"]:
		return
	var overlay = app.modal(app.close_modal)
	_inventory_panel = u.panel(overlay, Rect2(350, 130, 740, 620))
	_inventory_panel.name = "TreasureInventory"
	u.label(_inventory_panel, "Inventaire commun", Rect2(40, 25, 660, 50), 26, u.GOLD, u.CENTER, true)
	u.label(_inventory_panel, "Trésors et ressources de cette expédition", Rect2(40, 85, 660, 35), 17, u.MUTED, u.CENTER)
	var loot: Array = state.get("runLoot", []).filter(
		func(item): return item is Dictionary and item.get("type") in ["Treasure", "Resource"])
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	u.place(_inventory_panel, scroll, Rect2(45, 135, 650, 390))
	var content := Control.new()
	content.custom_minimum_size = Vector2(620, maxf(1, loot.size() * 62))
	scroll.add_child(content)
	if loot.is_empty():
		u.label(content, "Aucun butin pour le moment.", Rect2(0, 15, 620, 45), 18, u.MUTED, u.CENTER)
	for i in loot.size():
		var item: Dictionary = loot[i]
		var row: Panel = u.panel(content, Rect2(0, i * 62, 610, 56), "inset")
		if item.type == "Treasure":
			var glyph := Inventory.GearGlyph.new()
			glyph.kind = "Treasure"
			glyph.modulate = Inventory.COLORS.Treasure
			u.place(row, glyph, Rect2(15, 12, 30, 30))
			u.label(row, "Trésor · salle %d" % int(item.room), Rect2(60, 5, 350, 46), 18, u.IVORY)
			u.label(row, "%d or" % int(item.value), Rect2(430, 5, 155, 46), 18, u.GOLD, u.RIGHT)
		else:
			u.label(row, "◆", Rect2(15, 5, 30, 46), 22, u.SEA, u.CENTER)
			u.label(row, "%s · salle %d" % [str(item.id).capitalize(), int(item.room)],
				Rect2(60, 5, 400, 46), 18, u.IVORY)
			u.label(row, "Ressource × 1", Rect2(440, 5, 145, 46), 16, u.SEA, u.RIGHT)
	var note := "Butin en attente : partage à la fin de l'expédition."
	if not state.get("sharedMaterials", false):
		note = "Ancienne expédition : une ressource par joueur éligible."
	if state.phase == "ended":
		note = "Récompense enregistrée : %d or." % _reward_amount if not _run_id.is_empty() and _reward_run_id == _run_id \
			else "Récompense en attente d'enregistrement."
	u.label(_inventory_panel, note, Rect2(40, 535, 660, 25), 14, u.MUTED, u.CENTER)
	u.button(_inventory_panel, "Fermer", Rect2(250, 565, 240, 40), app.close_modal, "ghost")


func _own_player():
	for player in state.get("players", []):
		if player.userId == app.nakama.uid:
			return player
	return null
