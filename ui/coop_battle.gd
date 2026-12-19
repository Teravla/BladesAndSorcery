extends "res://ui/battle.gd"
## La scène solo affiche une projection de l'état du groupe. Seul le moteur
## coopératif modifie les PV, les sacs et le coffre.

const Store = preload("res://core/store.gd")
var client
var account: String
var local: bool
var _message: Dictionary
var _members := {}
var _allies := {}
var _bag: Inventory
var _queued: Array[Dictionary] = []
var _loot_scroll: ScrollContainer
var _loot_panel: Panel
var _dismissed_loot_room := -1
var _scroll_offset := 0
var _quit_on_leave := false
var _inspect_id := ""
var _inspect_panel: Panel
const LocalClient = preload("res://network/client.gd")


func bind_group(group: Dictionary) -> void:
	client = group.client
	account = group.account
	_message = group.message
	local = client is LocalClient


func setup(root) -> void:
	if local:
		client.reparent(self)
	client.message_received.connect(_receive)
	client.failed.connect(_error)
	client.disconnected.connect(_disconnected)
	root.game.settings = Store.GAMEPLAY.duplicate(true)
	root.game.state = _project(_message.game)
	super.setup(root)


func _exit_tree() -> void:
	if is_instance_valid(client):
		client.message_received.disconnect(_receive)
		client.failed.disconnect(_error)
		client.disconnected.disconnect(_disconnected)
		if local:
			client.close()


func _project(snapshot: Dictionary) -> Dictionary:
	var display := snapshot.duplicate(true)
	for member in display.heroes:
		if member.id == account:
			display.merge(member, true)
			break
	display.chain = 0
	return display


func _error(reason: String) -> void:
	if is_instance_valid(_bag) and _bag.is_inside_tree():
		_bag.notice(reason)
	if is_instance_valid(hint):
		hint.text = reason
		hint.add_theme_color_override("font_color", u.RED)


func _disconnected(reason: String) -> void:
	app.home()
	app.message("Connexion interrompue", reason)


func _receive(message: Dictionary) -> void:
	match message.type:
		"welcome", "abandoned":
			if _quit_on_leave:
				app.shutdown()
				return
			app.home()
			var reason: String = message.get("reason", "L’aventure du groupe a été abandonnée.")
			if not reason.is_empty():
				app.message("Fin de la partie", reason)
		"notice", "error":
			_error(message.message)
		"state":
			# Pendant une animation lente, conserver chaque attaque. Fusionner
			# seulement les confirmations du même tour.
			if busy:
				if not _queued.is_empty() and _queued.back().game.turn == message.game.turn:
					_queued.pop_back()
				_queued.append(message)
				return
			await _update_group(message)
			while is_inside_tree() and not _queued.is_empty():
				await _update_group(_queued.pop_front())


func _update_group(message: Dictionary) -> void:
	var snapshot: Dictionary = message.game
	var events: Array = message.get("events", [])
	if snapshot.turn == state.turn + 1 and snapshot.room == state.room and not events.is_empty():
		await _play_events(events)
		if not is_inside_tree():
			return
	var show_vote: bool = state.escape_votes.is_empty() and not snapshot.escape_votes.is_empty()
	var show_loot: bool = state.phase == "fight" and snapshot.phase == "cleared"
	if is_instance_valid(_loot_scroll) and _loot_scroll.is_inside_tree():
		_scroll_offset = _loot_scroll.scroll_vertical
	var new_room: bool = state.room != snapshot.room
	_message = message
	state = _project(snapshot)
	game.state = state
	if new_room:
		_scroll_offset = 0
	if new_room or show_vote or show_loot or state.phase in ["dead", "victory"]:
		app.close_modal()
	_refresh()
	if is_instance_valid(_bag) and _bag.is_inside_tree():
		_bag.sync_group(state)


func _host() -> bool:
	return state.host == account


func _blocked() -> bool:
	return _message.get("paused", false) or _message.get("syncing", false) or _message.get("money_pending", false) \
		or _message.get("recording", false)


func _can_act() -> bool:
	return not _blocked() and state.escape_votes.is_empty() and state.hero.hp > 0 and state.active_id == account


func _send(command: Dictionary) -> void:
	if busy or (_blocked() and not (_message.get("syncing", false) and _host() and not _message.get("paused", false))) \
			or (command.type in ["attack", "ability", "skill"] and not _can_act()):
		_error("Action indisponible pour le moment.")
		return
	command.room = state.room
	client.send({"type": "act", "command": command})


func _fighters(_stats: Dictionary) -> void:
	_members.clear()
	_allies.clear()
	var count: int = state.heroes.size()
	var columns := mini(2, count)
	for i in count:
		var member: Dictionary = state.heroes[i]
		var actor := Items.stats(member)
		actor.active = member.id == state.active_id
		if member.id == account:
			actor.name += " · vous"
		var fighter := _place_fighter(actor, -1, i, count, columns, 23.0, 568.0)
		_members[member.id] = fighter
		if member.id == account:
			hero = fighter
		if actor.hp <= 0:
			_fallen(fighter, member)
			continue
		if member.id == account:
			fighter.target.disabled = true
			fighter.target.mouse_default_cursor_shape = Control.CURSOR_ARROW
		else:
			fighter.target.tooltip_text = member.id + "\n" + fighter.target.tooltip_text
			fighter.chosen.connect(_inspect_ally.bind(member.id))
		if not member.ally.is_empty():
			_summon(member.id, member.ally)
	count = state.enemies.size()
	columns = mini(4, count)
	if count in [5, 6]:
		columns = 3
	for i in count:
		var fighter := _place_fighter(state.enemies[i], i, i, count, columns, 616.0, 802.0)
		fighter.chosen.connect(attack.bind(i))
		fighter.target.disabled = not _can_act()
		enemies.append(fighter)


func _can_revive(member: Dictionary) -> bool:
	return member.id != account and member.hero.hp <= 0 and not member.revived \
			and state.hero.hp > 0 and not _blocked() and (state.phase == "cleared" or _can_act())


func _fallen(fighter: Fighter, member: Dictionary) -> void:
	var available := _can_revive(member)
	var caption := "Mort · résurrection possible"
	var tip := "Un allié vivant peut relever ce héros à son tour ou en salle sécurisée."
	if member.revived:
		caption = "Mort · résurrection utilisée"
		tip = "Ce héros a déjà été ressuscité pendant cette partie."
	elif available:
		caption = "Mort · Ressusciter"
		tip = "Cliquez pour voir ses statistiques et le relever."
	fighter.mark_fallen(caption, available)
	if member.id != account:
		fighter.target.disabled = false
		fighter.target.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		fighter.chosen.connect(_inspect_ally.bind(member.id))
	fighter.target.tooltip_text = member.id + "\n" + tip


func _refresh(opening := false) -> void:
	super._refresh(opening)
	if state.phase in ["dead", "victory"] or not state.escape_votes.is_empty():
		_inspect_id = ""
	elif not _inspect_id.is_empty():
		_draw_ally_stats()


func _inspect_ally(id: String) -> void:
	if busy or app.overlay.visible:
		return
	_inspect_id = id
	_draw_ally_stats()


func _draw_ally_stats() -> void:
	if is_instance_valid(_inspect_panel) and _inspect_panel.is_inside_tree():
		_inspect_panel.queue_free()
	var member := {}
	for entry in state.heroes:
		if entry.id == _inspect_id and entry.id != account:
			member = entry
			break
	if member.is_empty():
		_inspect_id = ""
		return
	var actor := Items.stats(member)
	_inspect_panel = u.panel($HUD, Rect2(20, 145, 510, 530))
	_inspect_panel.z_index = 5
	u.label(_inspect_panel, actor.name, Rect2(18, 8, 360, 42), 24, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	u.button(_inspect_panel, "Fermer", Rect2(386, 12, 108, 38), _close_ally_stats)
	u.label(_inspect_panel, "%s · %s · %s" % [member.id, u.CLASS_NAMES[actor.kind], u.TRAITS[actor.personality]],
		Rect2(18, 49, 474, 30), 16, u.MUTED)
	var rows := Kit.stat_rows(actor)
	for i in rows.size():
		var row: Dictionary = rows[i]
		var x := 18 + floori(i / 10.0) * 242
		var y := 82 + (i % 10) * 36
		u.label(_inspect_panel, Items.STAT_SYMBOLS[row.key] + " " + row.label, Rect2(x, y, 225, 18), 14, u.MUTED)
		var color: Color = u.IVORY
		if row.key == "resistance":
			color = u.SEA if row.amount < 0 else (u.RED if row.amount > 0 else u.MUTED)
		u.label(_inspect_panel, row.value, Rect2(x + 16, y + 17, 209, 19), 15, color)
	if member.hero.hp <= 0:
		if _can_revive(member):
			u.button(_inspect_panel, "Ressusciter", Rect2(115, 454, 280, 52),
				_confirm_revive.bind(member.id), "primary")
		else:
			var text := "Résurrection déjà utilisée." if member.revived else "Résurrection indisponible pour le moment."
			u.label(_inspect_panel, text, Rect2(18, 454, 474, 52), 17, u.MUTED, u.CENTER)


func _close_ally_stats() -> void:
	_inspect_id = ""
	if is_instance_valid(_inspect_panel):
		_inspect_panel.queue_free()


func _confirm_revive(id: String) -> void:
	if busy or app.overlay.visible:
		return
	var cost := "Cette action prend votre tour." if state.phase == "fight" else "La salle est sécurisée."
	app.message("Ressusciter un allié ?", "%s reviendra avec 50 %% de ses PV maximum. Une seule résurrection par héros et par partie. %s" % [_hero_name(id), cost],
		_revive.bind(id, state.room, state.turn), "Ressusciter")


func _revive(id: String, room: int, turn: int) -> void:
	for i in state.heroes.size():
		var member: Dictionary = state.heroes[i]
		if member.id == id and state.room == room and state.turn == turn and _can_revive(member):
			_send({"type": "revive", "index": i})
			return
	_error("Cette résurrection n’est plus possible.")


func _place_fighter(actor: Dictionary, index: int, i: int, count: int, columns: int, left: float, width: float) -> Fighter:
	var rows := ceili(float(count) / columns)
	var row := floori(float(i) / columns)
	var w := minf(380, width / columns)
	var h := minf(451, 518.0 / rows)
	var n := mini(columns, count - row * columns)
	var x := left + (width - n * w) / 2.0 + (i % columns) * w
	var fighter := Fighter.new()
	u.place($Stage, fighter, Rect2(x, 660 - (rows - row) * h, w, h - 5))
	fighter.setup(u, actor, index, game.settings, count, rows > 1 or columns > 1)
	return fighter


func _summon(id: String, actor: Dictionary) -> Fighter:
	var owner: Fighter = _members[id]
	var summoned := Fighter.new()
	u.place($Stage, summoned, Rect2(owner.position + Vector2(owner.size.x - 94, owner.size.y - 192), Vector2(220, 310)))
	summoned.scale = Vector2(0.42, 0.42)
	summoned.setup(u, actor, -1, game.settings, 1, true)
	summoned.mouse_filter = MOUSE_FILTER_IGNORE
	summoned.target.mouse_filter = MOUSE_FILTER_IGNORE
	_allies[id] = summoned
	return summoned


func _event_member(event: Dictionary) -> Fighter:
	return _members[event.player]


func _event_ally(event: Dictionary) -> Fighter:
	if not _allies.has(event.player):
		return _summon(event.player, event.ally_actor)
	return _allies[event.player]


func _event_duration(count: int) -> float:
	return clampf(3.2 / maxi(count, 1), 0.48, 0.78)


func _show_attack(attacker: Fighter, defender: Fighter, event: Dictionary, step: float) -> void:
	var human: String = event.ally_actor.name if event.get("ally", false) else _hero_name(event.player)
	var foe := "%d · %s" % [event.index + 1, state.enemies[event.index].name]
	hint.text = "%s attaque %s" % ([human, foe] if event.hero else [foe, human])
	_combat_marker(attacker, "ATTAQUE", u.GOLD, step)
	_combat_marker(defender, "CIBLE", u.RED, step)


func _combat_marker(fighter: Fighter, caption: String, color: Color, duration: float) -> void:
	var badge := u.panel(fighter, Rect2(0, 0, fighter.size.x, 34), "inset")
	badge.mouse_filter = MOUSE_FILTER_IGNORE
	badge.z_index = 5
	badge.add_theme_stylebox_override("panel", u.box(Color("1d1718ed"), color, 2, 0, 2))
	u.label(badge, caption, Rect2(2, 1, fighter.size.x - 4, 32), 16, color, u.CENTER, true)
	var tween := badge.create_tween()
	tween.tween_interval(duration * 0.65)
	tween.tween_property(badge, "modulate:a", 0.0, duration * 0.3)
	tween.tween_callback(badge.queue_free)


func _hero_name(id: String) -> String:
	for member in state.heroes:
		if member.id == id:
			for other in state.heroes:
				if other.id != id and member.hero.name == other.hero.name:
					return id
			return member.hero.name
	return id


func _footer(stats: Dictionary) -> void:
	super._footer(stats)
	var control: Button = hero_commands.get_child(1)
	if state.phase == "fight":
		control.text = "Fuir   (−%d PV)" % state.escape_cost
		control.tooltip_text = "Proposer la fuite à tout le groupe"
		control.disabled = control.disabled or _blocked() or not state.escape_votes.is_empty()
	else:
		control.disabled = _blocked() or not state.loot.is_empty()
		control.visible = state.loot.is_empty()
		if state.phase == "cleared":
			var living: Array = state.heroes.filter(func(member): return member.hero.hp > 0)
			var pending: Array = living.filter(func(member): return member.id not in state.ready_votes)
			if state.room < state.max_rooms and not pending.is_empty():
				control.disabled = true
				control.tooltip_text = "En attente de : " + ", ".join(pending.map(func(member): return _hero_name(member.id)))
			var ready: bool = account in state.ready_votes
			var button := u.button(hero_commands, "Annuler · prêt" if ready else "Je suis prêt",
				Rect2(0, 132, 289, 48), _set_ready.bind(not ready), "selected" if ready else "normal")
			button.disabled = _blocked() or state.hero.hp <= 0
			save_status.position.y = -32
	if not _host():
		control.disabled = true
		control.text = "Hôte · " + _hero_name(state.host)
		control.tooltip_text = "Seul l’hôte peut proposer une fuite ou changer de salle."
	for button in hero_commands.get_children():
		if state.phase == "fight" and button is Button and button.get_index() > 1 and not _can_act():
			button.disabled = true
	if _message.get("paused", false):
		hint.text = "Pause · joueur déconnecté"
	elif _blocked():
		hint.text = "Synchronisation du groupe…"
	elif not state.escape_votes.is_empty():
		hint.text = "Fuite proposée par " + _hero_name(state.host)
	elif state.phase == "fight":
		hint.text = "Votre tour · choisissez une cible" if _can_act() else "Tour de " + _hero_name(state.active_id)
	elif state.phase == "cleared":
		var living: Array = state.heroes.filter(func(member): return member.hero.hp > 0)
		var ready_count: int = living.filter(func(member): return member.id in state.ready_votes).size()
		hint.text = "Salle sécurisée · %d / %d prêts" % [ready_count, living.size()]
	if not state.escape_votes.is_empty():
		_escape_panel()
	if _message.get("money_retry", false) and not _message.get("money_error", "").is_empty():
		u.button(hero_commands, "Réessayer l’or", Rect2(0, 131, 289, 46), _retry.bind("retry_money"))
	elif state.phase == "cleared" and not _message.get("record_error", "").is_empty():
		hint.text = _message.record_error
		u.button(hero_commands, "Réessayer la sauvegarde", Rect2(0, 131, 289, 46), _retry.bind("retry_record"))


func _escape_panel() -> void:
	var panel := u.panel($HUD, Rect2(360, 248, 720, 324))
	u.label(panel, "Fuite du groupe", Rect2(10, 14, 700, 55), 32, u.GOLD, u.CENTER, true)
	u.label(panel, "Chaque héros perdra %d PV. Le butin sera perdu." % state.escape_cost,
		Rect2(15, 73, 690, 45), 21, u.IVORY, u.CENTER)
	var pending := []
	for member in state.heroes:
		if member.id not in state.escape_votes:
			pending.append(_hero_name(member.id))
	u.label(panel, "En attente de " + ", ".join(pending), Rect2(20, 130, 680, 48), 19, u.SEA, u.CENTER)
	var voted: bool = account in state.escape_votes
	var no := u.button(panel, "Annuler la fuite" if voted else "Refuser", Rect2(50, 215, 285, 60),
		_send.bind({"type": "cancel_escape"}))
	no.disabled = _blocked()
	var yes := u.button(panel, "Fuite confirmée" if voted else "Confirmer la fuite", Rect2(385, 215, 285, 60),
		_send.bind({"type": "agree"}), "primary")
	yes.disabled = voted or _blocked()


func _show_save_status() -> void:
	if is_instance_valid(save_status):
		save_status.text = "Cagnotte : %d or" % int(state.common_gold)


func _balance() -> int:
	return int(_message.get("wallet", 0))


func _loot() -> void:
	if _dismissed_loot_room == state.room:
		return
	var panel := u.panel($HUD, Rect2(586, 144, 826, 522))
	_loot_panel = panel
	u.label(panel, "Salle sécurisée", Rect2(24, 10, 520, 48), 31, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	u.label(panel, "Cagnotte : %d or" % int(state.common_gold), Rect2(510, 14, 288, 44), 18, u.SEA, u.RIGHT)
	var text := "Aucun objet trouvé." if state.recent_loot.is_empty() else "Butin ajouté au sac commun."
	u.label(panel, text, Rect2(24, 62, 778, 39), 18, u.MUTED)
	_loot_scroll = ScrollContainer.new()
	_loot_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	u.place(panel, _loot_scroll, Rect2(22, 111, 782, 300))
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	_loot_scroll.add_child(list)
	for id in state.recent_loot:
		var item := Items.item(id)
		var button := u.button(list, "", Rect2(), _open_loot_inventory.bind(id), "ghost")
		button.custom_minimum_size.y = 68
		button.tooltip_text = Items.tooltip(id)
		var glyph := Inventory.GearGlyph.new()
		glyph.kind = item.type
		glyph.modulate = Inventory.COLORS[item.type]
		glyph.mouse_filter = MOUSE_FILTER_IGNORE
		u.place(button, glyph, Rect2(15, 19, 30, 30))
		u.label(button, item.name, Rect2(60, 4, 410, 56), 20, u.IVORY)
		u.label(button, "Valeur %d" % item.value, Rect2(475, 8, 145, 52), 17, u.GOLD, u.RIGHT)
		u.label(button, "Voir le sac", Rect2(622, 8, 140, 52), 18, u.SEA, u.RIGHT)
	_loot_scroll.set_deferred("scroll_vertical", _scroll_offset)
	u.button(panel, "Ouvrir le sac commun", Rect2(208, 435, 410, 58), _open_loot_inventory, "primary")


func _open_loot_inventory(preferred_item := "") -> void:
	if busy:
		return
	_dismissed_loot_room = state.room
	if is_instance_valid(_loot_panel):
		_loot_panel.hide()
	inventory(preferred_item)


func attack(index: int) -> void:
	if not app.overlay.visible and state.phase == "fight" and index >= 0 and index < enemies.size():
		var action := "skill" if skill_targeting else "attack"
		skill_targeting = false
		_send({"type": action, "index": index})


func _perform_skill(index: int) -> void:
	_send({"type": "skill", "index": index})


func _ability() -> void:
	if state.phase == "fight" and state.hero.kind in ["Alchemist", "Necromancer"]:
		_send({"type": "ability"})


func advance() -> void:
	if _host() and state.phase == "cleared" and state.loot.is_empty() and not app.overlay.visible:
		_send({"type": "next_room"})


func _set_ready(ready: bool) -> void:
	_send({"type": "ready" if ready else "unready"})


func flee() -> void:
	if _host() and state.phase == "fight" and not busy and not _blocked() and state.room < state.max_rooms:
		app.message("Proposer la fuite ?", "Chaque héros perdra %d PV si tout le groupe accepte. Le butin sera perdu." % state.escape_cost,
			_group_escape.bind(state.room, state.turn), "Proposer")


func _group_escape(room: int, turn: int) -> void:
	if _host() and state.room == room and state.turn == turn:
		_send({"type": "escape"})


func inventory(preferred_item := "") -> void:
	if busy:
		return
	_bag = Inventory.new()
	u.place(app.modal(), _bag, app.FULL)
	_bag.setup(u, game, app.inventory_options, preferred_item, {"balance": _balance, "command": _gear})
	_bag.closed.connect(app.close_modal)


func _gear(command: Dictionary) -> void:
	if state.phase != "cleared":
		return
	command.revision = state.shared_revision if command.type in ["sell", "equip_shared", "unequip_shared"] else state.inventory_revision
	command.game = _message.code
	_send(command)


func _guide() -> Array:
	return [
		["Attaquer", "Le héros encadré en or joue. Cliquez sur un ennemi ou utilisez les touches 1 à 3. P déclenche votre capacité de classe."],
		["Fuir", "L’hôte propose la fuite. Tous les joueurs doivent accepter. Le coût de 3 PV augmente de 5 aux salles 10, 20, 30 et suivantes."],
		["Résurrection", "Cliquez sur un allié pour voir ses statistiques. S’il est mort, utilisez Ressusciter pour le relever à 50 % de ses PV, une fois par partie. En combat, cela prend votre tour."],
		["Butin", "Les objets rejoignent automatiquement le sac commun. L’or de chaque salle sécurisée rejoint la cagnotte."],
		["S’équiper", "I ouvre le sac commun. Glissez un objet sur un emplacement pour l’équiper. L’hôte avance avec Entrée."],
	]


func back() -> void:
	if not busy:
		_pause(false)


func request_quit() -> void:
	if state.phase in ["dead", "victory"] or (not local and client._connecting):
		app.shutdown()
		return
	_pause(true)


func _pause(quitting: bool) -> void:
	_quit_on_leave = quitting
	var panel := u.panel(app.modal(_resume), Rect2(402, 191, 636, 518))
	var title := "Quitter le jeu ?" if quitting else "Aventure en groupe"
	u.label(panel, title, Rect2(10, 26, 616, 60), 33, u.GOLD, u.CENTER, true)
	u.label(panel, "Salle %d · Hôte · %s" % [state.room, state.host], Rect2(10, 98, 616, 44), 21, u.MUTED, u.CENTER)
	u.button(panel, "Reprendre", Rect2(65, 157, 506, 58), _resume, "primary")
	var info := "À deux, un départ dissout le groupe."
	var y := 232
	if state.heroes.size() > 2 and _host():
		var transfer := u.button(panel, "Transférer le rôle d’hôte et quitter", Rect2(65, y, 506, 58), _transfer_menu)
		transfer.disabled = _blocked()
		info = "Le transfert exige que tous les joueurs soient présents."
		y += 75
	elif state.heroes.size() > 2:
		info = "Les autres pourront continuer après votre départ."
	var action := "Dissoudre le groupe" if _host() or state.heroes.size() == 2 else "Quitter la partie"
	u.button(panel, action, Rect2(65, y, 506, 58), _confirm_abandon, "danger")
	y += 75
	if _message.get("paused", false) or (not local and client._connecting):
		u.button(panel, "Revenir au menu et attendre le groupe", Rect2(65, y, 506, 52), _leave.bind(false))
		y += 55
	u.label(panel, info, Rect2(15, y, 606, 62), 17, u.MUTED, u.CENTER)


func _resume() -> void:
	_quit_on_leave = false
	app.close_modal()


func _transfer_menu() -> void:
	var panel := u.panel(app.modal(back), Rect2(402, 190, 636, 522))
	u.label(panel, "Choisir le nouvel hôte", Rect2(12, 24, 612, 62), 31, u.GOLD, u.CENTER, true)
	var y := 115
	for member in state.heroes:
		if member.id != account:
			u.button(panel, member.id, Rect2(65, y, 506, 58), _confirm_transfer.bind(member.id))
			y += 74
	u.button(panel, "Retour", Rect2(65, 403, 506, 58), back)


func _confirm_transfer(id: String) -> void:
	app.message("Transférer et quitter ?", "%s deviendra l’hôte. Votre équipement et votre sac iront au groupe." % id,
		_transfer.bind(id), "Transférer", _transfer_menu)


func _transfer(id: String) -> void:
	for i in state.heroes.size():
		if state.heroes[i].id == id and _host() and state.heroes.size() > 2:
			client.send({"type": "transfer", "index": i})
			return
	_error("Le groupe a changé. Choisissez à nouveau un hôte.")


func _confirm_abandon() -> void:
	if not _host() and state.heroes.size() > 2:
		app.message("Quitter le groupe ?", "Les autres continueront. Vos objets seront transférés au sac commun.",
			_depart, "Quitter", back)
		return
	app.message("Dissoudre le groupe ?", "Tous les joueurs quitteront le donjon. La cagnotte non répartie sera perdue.",
		_leave.bind(true), "Dissoudre", back)


func _depart() -> void:
	if state.heroes.size() <= 2:
		_confirm_abandon()
		return
	client.send({"type": "depart"})


func _leave(abandon: bool) -> void:
	if local and not abandon:
		if _quit_on_leave:
			app.shutdown()
			return
		app.home()
		return
	client.send({"type": "abandon" if abandon else "leave"})


func _retry(kind: String) -> void:
	client.send({"type": kind})


func _end_buttons(panel: Panel) -> void:
	var amount := int(state.gold_shares.get(account, 0))
	u.label(panel, "Part de la cagnotte : %d or" % amount, Rect2(17, 510, 808, 46), 20, u.GOLD, u.CENTER)
	if _message.get("money_pending", false):
		var error: String = _message.get("money_error", "")
		if not error.is_empty() and _message.get("money_retry", false):
			var retry := u.button(panel, "Réessayer le versement", Rect2(176, 569, 490, 65), _retry.bind("retry_money"), "danger")
			retry.tooltip_text = error
		else:
			u.label(panel, "Enregistrement de l’or en cours…", Rect2(176, 569, 490, 65), 20, u.MUTED, u.CENTER)
		return
	if _message.get("recording", false):
		if not str(_message.get("record_error", "")).is_empty():
			u.button(panel, "Réessayer l’enregistrement", Rect2(176, 569, 490, 65), _retry.bind("retry_record"))
		else:
			u.label(panel, "Enregistrement des résultats…", Rect2(176, 569, 490, 65), 20, u.MUTED, u.CENTER)
		return
	u.button(panel, "Retour au menu", Rect2(176, 569, 490, 65), _leave.bind(false), "primary")

