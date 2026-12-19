extends Control

const AccountStore = preload("res://core/account_store.gd")
const Kit = preload("res://ui/kit.gd")
const Adventure = preload("res://core/adventure.gd")
const Fighter = preload("res://ui/fighter.gd")
const Inventory = preload("res://ui/inventory.gd")
const Items = preload("res://core/items.gd")
const Skills = preload("res://core/skills.gd")

var app
var u: Kit
var game: Adventure
var state: Dictionary
var hero: Fighter
var ally: Fighter
var enemies: Array[Fighter] = []
var busy := false
var saved := true
var save_status: Label
var hint: Label
var hero_commands: Control
var outcome := ""
var tutorial_step := 0
var tutorial_inventory_options := {"filter": 1, "sort": 0}
var _top_shade: TextureRect
var _bottom_shade: TextureRect
var _header_rule: ColorRect
var _footer_rule: ColorRect
var skill_targeting := false


func setup(root) -> void:
	app = root
	u = app.u
	if app.store is AccountStore:
		app.store.sync_changed.connect(_show_save_status)
	game = app.game
	state = game.state
	$Dungeon.text = state.dungeon
	$Dungeon.tooltip_text = state.dungeon
	$Dungeon.mouse_filter = MOUSE_FILTER_PASS
	$Dungeon.add_theme_font_override("font", u.heading)
	$Dungeon.add_theme_font_size_override("font_size", u.font_size(24))
	u.style_button($Help, "ghost")
	$Help.pressed.connect(help_panel)
	$Pause.pressed.connect(back)
	if state.has("id"):
		_refresh()
	else:
		_enter()


func set_background_bounds(bounds: Rect2) -> void:
	$Header.position = bounds.position
	$Header.size = Vector2(bounds.size.x, 88 - bounds.position.y)
	$Footer.position = Vector2(bounds.position.x, 685)
	$Footer.size = Vector2(bounds.size.x, bounds.end.y - 685)
	for layer in [_top_shade, _bottom_shade, _header_rule, _footer_rule]:
		layer.position.x = bounds.position.x
		layer.size.x = bounds.size.x


func _refresh(opening := false) -> void:
	u.clear($Stage)
	u.clear($HUD)
	enemies.clear()
	ally = null
	var background := "res://assets/rooms/%s." % state.background
	background += "png" if state.background == "DungeonClassic" else "jpg"
	$Background.texture = load(background)
	_top_shade = u.shade($Stage, Rect2(0, 0, 1440, 300), [Color("070b10ff"), Color("080b11c0"), Color("0b0d1000")], true)
	_bottom_shade = u.shade($Stage, Rect2(0, 445, 1440, 302), [Color("080e1400"), Color("070b12e6")], true)
	_header()
	var stats := game.stats()
	_fighters(stats)
	if state.phase == "cleared":
		_loot()
	_footer(stats)
	set_background_bounds(app.background_bounds())
	if app.tutorial:
		_tutorial_banner()
	if opening:
		var before: int = state.hero.hp
		for event in game.events:
			before += event.damage
		hero.health(before)
		return
	if state.phase in ["dead", "victory"]:
		_ending()
	if outcome != state.phase:
		outcome = state.phase
		if outcome == "cleared" or outcome == "victory":
			app.sound("room_cleared")
		elif outcome == "dead":
			app.sound("hero_death")


func _fighters(stats: Dictionary) -> void:
	hero = Fighter.new()
	u.place($Stage, hero, Rect2(100, 203, 375, 451))
	hero.setup(u, stats, -1, game.settings, 1)
	hero.target.disabled = true
	hero.target.mouse_default_cursor_shape = Control.CURSOR_ARROW
	if not state.ally.is_empty():
		_show_ally(state.ally)
	var count: int = state.enemies.size()
	var spacing := 274.0 if count == 3 else 321.0
	for i in count:
		var x := 1000.0 + (i - count * 0.5) * spacing
		var fighter := Fighter.new()
		u.place($Stage, fighter, Rect2(x, 203, spacing, 451))
		fighter.setup(u, state.enemies[i], i, game.settings, count)
		fighter.chosen.connect(attack.bind(i))
		enemies.append(fighter)


func _header() -> void:
	_header_rule = u.color_rect($HUD, Rect2(0, 87, 1440, 1), Color("8b6a43"))
	u.picture($HUD, "res://assets/emblem.svg", Rect2(27, 16, 54, 54))
	u.label($HUD, "Salle %d / %d" % [state.room, state.max_rooms], Rect2(97, 7, 203, 38), 21, u.GOLD)
	u.label($HUD, "%d points" % state.score, Rect2(97, 44, 203, 31), 17, u.IVORY)
	if state.get("creative", false):
		u.label($HUD, "Mode Créatif", Rect2(1125, 142, 270, 42), 19, u.SEA, u.RIGHT)
	var description := u.label($HUD, state.description, Rect2(45, 98, 1350, 45), 19, u.IVORY, u.CENTER)
	description.add_theme_color_override("font_outline_color", Color("0a0c12"))
	description.add_theme_constant_override("outline_size", 5)


func _footer(stats: Dictionary) -> void:
	_footer_rule = u.color_rect($HUD, Rect2(0, 684, 1440, 1), Color("9b784b"))
	u.color_rect($HUD, Rect2(1086, 708, 1, 167), Color("574832"))
	var role: String = "%s  ·  %s" % [u.CLASS_NAMES[stats.kind], u.TRAITS[stats.personality]]
	u.label($HUD, role, Rect2(35, 690, 365, 36), 20, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	var prompt := "Cliquez sur un ennemi pour attaquer."
	if state.phase == "cleared":
		skill_targeting = false
		prompt = "Vous pouvez modifier votre équipement."
	elif skill_targeting:
		prompt = "Choisissez une cible pour la compétence."
	elif state.chain > 0:
		prompt = "Tour supplémentaire ! Choisissez une cible."
	hint = u.label($HUD, prompt, Rect2(410, 690, 655, 36), 18, u.SEA)
	var rows := Kit.stat_rows(stats)
	for i in rows.size():
		var row: Dictionary = rows[i]
		var x := 35 + floori(i / 7.0) * 345
		var y := 731 + (i % 7) * 22
		var title: String = Items.STAT_SYMBOLS[row.key] + " " + row.label
		var name := u.label($HUD, title, Rect2(x, y, 158, 22), 15, u.MUTED)
		var color: Color = u.IVORY
		if row.key == "resistance":
			color = u.SEA if row.amount < 0 else (u.RED if row.amount > 0 else u.MUTED)
		var value := u.label($HUD, row.value, Rect2(x + 158, y, 170, 22), 15, color)
		for label in [name, value]:
			label.mouse_filter = MOUSE_FILTER_PASS
			label.tooltip_text = title + " : " + row.value
	hero_commands = Control.new()
	u.place($HUD, hero_commands, Rect2(1119, 705, 289, 186))
	u.button(hero_commands, "Inventaire  ·  %d" % state.inventory.size(), Rect2(0, 0, 289, 55), inventory)
	if state.phase == "cleared":
		var caption := "Terminer le donjon" if state.room == state.max_rooms else "Salle suivante  ›"
		var next := u.button(hero_commands, caption, Rect2(0, 66, 289, 56), advance, "primary")
		next.disabled = app.tutorial and tutorial_step < 2
	else:
		var run := u.button(hero_commands, "Fuir   (−3 PV)", Rect2(0, 66, 289, 56), flee)
		run.disabled = app.tutorial or state.room == state.max_rooms
		run.tooltip_text = "La fuite est désactivée pendant le tutoriel." if app.tutorial else ("Impossible de fuir la dernière salle." if run.disabled else "Abandonner le butin de la salle")
	var has_ability: bool = state.hero.kind in ["Alchemist", "Necromancer"] and state.phase == "fight"
	var has_skill: bool = int(state.get("skills", {}).get("active", 0)) > 0 and state.phase == "fight"
	if has_ability:
		var alchemist: bool = state.hero.kind == "Alchemist"
		var caption := "Potion de soin  ·  P" if alchemist else "Réanimer  ·  P"
		var action := u.button(hero_commands, caption if not has_skill else ("Potion" if alchemist else "Réanimer"),
			Rect2(0, 132, 140 if has_skill else 289, 48), _ability)
		action.disabled = (state.potion_used or stats.hp >= stats.max_hp) if alchemist \
			else (state.corpse.is_empty() or not state.ally.is_empty())
		action.tooltip_text = "Une potion par salle, rend 25 % des PV maximum et coûte un tour." if alchemist \
			else "Réanime le dernier ennemi pour trois tours ; un allié à la fois."
	if has_skill:
		var definition: Dictionary = Skills.node(state.hero.kind, "active")
		var action := u.button(hero_commands, "Annuler" if skill_targeting else definition.name,
			Rect2(149 if has_ability else 0, 132, 140 if has_ability else 289, 48), _activate_skill)
		action.disabled = state.get("special_used", false) or (state.hero.kind == "Alchemist" and stats.hp >= stats.max_hp)
		action.tooltip_text = definition.description + " Une fois par salle ; coûte un tour."
	save_status = u.label(hero_commands, "", Rect2(0, -32 if has_ability or has_skill else 132, 289, 32), 16, u.MUTED, u.CENTER)
	_show_save_status()


func checkpoint() -> void:
	if app.tutorial or app.store.is_guest():
		return
	saved = app.store.save(state)
	if is_instance_valid(save_status):
		_show_save_status()


func _show_save_status() -> void:
	if not is_instance_valid(save_status):
		return
	if app.store is AccountStore and app.store.sync_failed:
		save_status.text = "Échec de synchronisation"
		save_status.add_theme_color_override("font_color", u.RED)
		return
	if app.store.is_guest() and not app.tutorial:
		save_status.text = "Hors ligne · sans sauvegarde"
		return
	save_status.text = "" if saved else "Échec de la sauvegarde"
	save_status.add_theme_color_override("font_color", u.RED)


func _tutorial_banner() -> void:
	if state.phase == "cleared" and tutorial_step == 0:
		tutorial_step = 1
	var instructions := [
		"Attaquez l’ennemi au clic ou avec 1. En partie normale, les ennemis peuvent riposter à leur tour.",
		"Salle sécurisée ! Ouvrez l’inventaire avec I ou le bouton Inventaire pour examiner votre équipement.",
		"Comparez ou équipez l’objet du sac, puis fermez l’inventaire et choisissez Salle suivante.",
	]
	var panel := u.panel($HUD, Rect2(376, 95, 750, 130))
	u.label(panel, "Tutoriel", Rect2(16, 5, 550, 32), 20, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	u.paragraph(panel, instructions[tutorial_step], Rect2(16, 38, 565, 86), 17, u.IVORY)
	u.button(panel, "Passer", Rect2(594, 29, 140, 50), app.finish_tutorial)


func _loot() -> void:
	var panel := u.panel($HUD, Rect2(651, 206, 654, 399))
	u.label(panel, "Salle sécurisée", Rect2(10, 26, 634, 64), 38, u.GOLD, u.CENTER, true)
	var text := "Aucun butin dans cette salle." if state.loot.is_empty() else "Ajouté à votre inventaire"
	u.label(panel, text, Rect2(15, 103, 624, 42), 21, u.MUTED, u.CENTER)
	for i in state.loot.size():
		var id: String = state.loot[i]
		var item := Items.item(id)
		var b := u.button(panel, item.name + "   ·   " + Items.TYPES[item.type],
			Rect2(54, 169 + 65 * i, 546, 56), inventory.bind(id), "selected")
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		for style in ["normal", "hover", "hover_pressed", "pressed", "disabled", "focus"]:
			b.get_theme_stylebox(style).set_content_margin(SIDE_LEFT, 58)
			b.get_theme_stylebox(style).set_content_margin(SIDE_RIGHT, 155)
		var glyph := Inventory.GearGlyph.new()
		glyph.kind = item.type
		glyph.modulate = Inventory.COLORS[item.type]
		glyph.mouse_filter = MOUSE_FILTER_IGNORE
		u.place(b, glyph, Rect2(14, 13, 30, 30))
		u.label(b, "Valeur %d" % item.value, Rect2(385, 4, 145, 48), 17, u.GOLD, u.RIGHT)
		b.tooltip_text = Items.tooltip(id)


func attack(index: int) -> void:
	if busy or app.overlay.visible or state.phase != "fight" or index >= enemies.size():
		return
	if skill_targeting:
		skill_targeting = false
		if not game.use_skill(index):
			_refresh()
			return
	else:
		game.attack(index)
	checkpoint()
	_animate()


func _activate_skill() -> void:
	if busy or app.overlay.visible or state.phase != "fight":
		return
	if state.hero.kind == "Alchemist":
		_perform_skill(-1)
		return
	skill_targeting = not skill_targeting
	_refresh()


func _perform_skill(index: int) -> void:
	if game.use_skill(index):
		checkpoint()
		_animate()


func _ability() -> void:
	if busy or app.overlay.visible or state.phase != "fight":
		return
	var acted := game.use_potion() if state.hero.kind == "Alchemist" else game.reanimate()
	if acted:
		checkpoint()
		_animate()


func _show_ally(actor: Dictionary) -> void:
	ally = Fighter.new()
	u.place($Stage, ally, Rect2(360, 290, 240, 450))
	ally.mouse_filter = MOUSE_FILTER_IGNORE
	ally.scale = Vector2(0.7, 0.7)
	var display := actor.duplicate(true)
	display.name = "Allié · " + actor.name
	ally.setup(u, display, -1, game.settings, 1)
	ally.target.disabled = true
	ally.target.mouse_filter = MOUSE_FILTER_IGNORE


func _animate() -> void:
	await _play_events(game.events)
	_refresh()


func _event_member(_event: Dictionary) -> Fighter:
	return hero


func _event_ally(event: Dictionary) -> Fighter:
	if not is_instance_valid(ally):
		_show_ally(event.ally_actor)
	return ally


func _event_duration(count: int) -> float:
	return clampf(1.45 / maxi(count, 1), 0.14, 0.43)


func _show_attack(_attacker: Fighter, _defender: Fighter, _event: Dictionary, _step: float) -> void:
	pass


func _play_events(events: Array) -> void:
	busy = true
	for actor in enemies + [hero]:
		actor.target.disabled = true
	hint.text = "Combat en cours…"
	# La sauvegarde contient déjà le résultat du tour. Ces animations ne
	# déclenchent aucune action et peuvent être désactivées sans changer le jeu.
	var step := _event_duration(events.size())
	for event in events:
		var member := _event_member(event)
		if event.get("revive", false):
			member.revive(event.hero_hp)
			hint.text = "Résurrection · +%d PV" % event.hero_hp
			if u.animated:
				await get_tree().create_timer(step).timeout
				if not is_inside_tree():
					return
			continue
		if event.get("potion", false):
			member.health(event.hero_hp)
			continue
		var enemy := enemies[event.index]
		if not event.hero and not enemy.visible:
			continue
		var attacker: Fighter = (_event_ally(event) if event.get("ally", false) else member) if event.hero else enemy
		var defender: Fighter = enemy if event.hero else (ally if event.get("target_ally", false) else member)
		if u.animated:
			_show_attack(attacker, defender, event, step)
			attacker.lunge(step)
			await get_tree().create_timer(step * 0.35).timeout
			if not is_inside_tree():
				return
			attacker.health(event.attacker_hp)
			if u.visual_effects:
				defender.impact(event, step * 0.60)
			else:
				defender.health(event.target_hp)
		if event.dead and event.hero:
			app.sound("enemy_death")
		elif event.hit:
			app.sound("punch")
		if u.animated:
			await get_tree().create_timer(step * 0.65).timeout
			if not is_inside_tree():
				return
		if event.dead:
			defender.hide()
	busy = false


func advance() -> void:
	if busy or state.phase != "cleared" or app.overlay.visible:
		return
	if app.tutorial:
		if tutorial_step < 2:
			return
		app.message("Tutoriel terminé", "Avec un compte connecté, les actions sont sauvegardées, la fuite coûte 3 PV et Échap ouvre la pause. Ce tutoriel ne compte pas dans les statistiques.",
			app.finish_tutorial, "Continuer", app.finish_tutorial)
		return
	game.next_room()
	_enter()


func flee() -> void:
	if busy or state.phase != "fight" or state.room >= state.max_rooms:
		return
	var cost := "Vous perdrez 3 PV et le butin de cette salle."
	if state.hero.hp <= Adventure.ESCAPE_COST:
		cost = "Il vous reste au plus 3 PV. Cette fuite mettra fin à votre aventure."
	app.message("Prendre la fuite", cost, _escape, "Fuir")


func _escape() -> void:
	game.escape()
	_enter()


func _enter() -> void:
	checkpoint()
	_refresh(not game.events.is_empty())
	if not game.events.is_empty():
		_animate()


func inventory(preferred_item := "") -> void:
	if busy:
		return
	if app.tutorial and tutorial_step == 1:
		tutorial_step = 2
		_refresh()
	var view := Inventory.new()
	u.place(app.modal(), view, app.FULL)
	var economy := {}
	if not app.tutorial and not app.store.is_guest() and not state.get("creative", false):
		economy = {"balance": app.store.gold, "sell": _sell_item}
	view.setup(u, game, tutorial_inventory_options if app.tutorial else app.inventory_options, preferred_item, economy)
	view.closed.connect(app.close_modal)
	view.changed.connect(_equipped)


func _sell_item(index: int) -> Dictionary:
	var result: Dictionary = app.store.sell(state, index)
	saved = result.get("ok", false)
	if saved:
		app.sound("equipment")
	_refresh()
	return result


func _equipped() -> void:
	app.sound("equipment")
	checkpoint()
	_refresh()


func journal() -> void:
	if busy:
		return
	var panel := u.panel(app.modal(), Rect2(210, 77, 1020, 746))
	u.label(panel, "Journal de combat", Rect2(26, 22, 700, 68), 32, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	u.button(panel, "Retour", Rect2(819, 28, 166, 54), app.close_modal)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	u.place(panel, scroll, Rect2(34, 112, 952, 597))
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 13)
	scroll.add_child(list)
	for i in range(state.log.size() - 1, -1, -1):
		var line := u.paragraph(list, state.log[i], Rect2(), 19, u.GOLD if i == state.log.size() - 1 else u.IVORY)
		line.clip_text = false
		line.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		line.custom_minimum_size.y = u.font_size(19) * 1.6


func help_panel() -> void:
	if busy:
		return
	var panel := u.panel(app.modal(), Rect2(190, 62, 1060, 776))
	u.label(panel, "Guide du donjon", Rect2(26, 22, 715, 68), 34, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	u.button(panel, "Retour", Rect2(850, 29, 168, 54), app.close_modal)
	var sections := _guide()
	for i in sections.size():
		var y := 117 + 127 * i
		u.label(panel, sections[i][0], Rect2(35, y, 226, 85), 22, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
		u.paragraph(panel, sections[i][1], Rect2(264, y - 6, 757, 109), 18)


func _guide() -> Array:
	return [
		["Attaquer", "Cliquez sur une cible ou utilisez les touches 1 à 3. La vitesse détermine l’initiative et l’agilité peut offrir un tour supplémentaire. P utilise la capacité de classe disponible."],
		["Survivre", "L’absorption réduit les dégâts reçus. Une esquive les annule. La régénération peut rendre des PV au début d’une attaque. À zéro PV, votre aventure prend fin."],
		["S’équiper", "Cliquez sur votre héros ou ouvrez l’inventaire avec I. Le butin y est déposé dès la fin du combat. Équipez les objets par clic ou glisser-déposer. Les trésors augmentent votre score."],
		["Avancer", "Appuyez sur Entrée après la victoire. Fuir coûte 3 PV et abandonne le butin de la salle. Vous devrez vaincre les derniers ennemis pour terminer le donjon."],
		["Sauvegarder", "Connectez-vous avant de jouer pour sauvegarder. Échap ouvre la pause. Retrouvez la partie dans « Mes aventures ». J ouvre le journal et F11 bascule le plein écran."],
	]


func back() -> void:
	if busy:
		return
	if app.tutorial:
		app.message("Quitter le tutoriel", "Vous pourrez le relancer depuis le menu principal.",
			app.finish_tutorial, "Quitter")
		return
	var panel := u.panel(app.modal(), Rect2(422, 174, 596, 552))
	u.label(panel, "Pause", Rect2(0, 27, 596, 73), 42, u.GOLD, u.CENTER, true)
	u.label(panel, app.store.player_name + "   ·   " + state.hero.name, Rect2(25, 115, 546, 40), 20, u.MUTED, u.CENTER)
	u.button(panel, "Reprendre", Rect2(80, 190, 436, 60), app.close_modal, "primary")
	if app.store.is_guest():
		u.label(panel, "Hors ligne · partie non sauvegardée.", Rect2(28, 265, 540, 60), 17, u.GOLD, u.CENTER)
		u.button(panel, "Quitter la partie", Rect2(80, 342, 436, 60), _abandon)
		return
	u.button(panel, "Sauvegarder", Rect2(80, 266, 436, 60), _save)
	u.button(panel, "Sauvegarder et retourner au menu", Rect2(80, 342, 436, 60), _save.bind(true))
	if not saved:
		u.button(panel, "Quitter sans sauvegarder", Rect2(80, 432, 436, 57), _abandon, "danger")
	else:
		u.label(panel, "Dernière sauvegarde  ·  " + state.get("updated_at", ""),
			Rect2(20, 433, 556, 56), 17, u.MUTED, u.CENTER)


func _save(leave := false) -> void:
	checkpoint()
	if saved and not await app.flush_profile():
		app.message("Synchronisation impossible", "Vérifiez votre connexion à Nakama et réessayez.")
		return
	if saved and leave:
		app.home()
	elif saved:
		app.close_modal()
	else:
		app.message("Sauvegarde impossible", "Vérifiez l’espace disponible et les droits d’écriture du dossier de données de Godot.")


func _abandon() -> void:
	app.message("Quitter sans sauvegarder", "La progression depuis la dernière sauvegarde sera perdue.", app.home, "Quitter")


func _ending() -> void:
	var won: bool = state.phase == "victory"
	var panel := u.panel(app.modal(func(): pass), Rect2(299, 112, 842, 676))
	u.picture(panel, "res://assets/citadel.png", Rect2(2, 2, 838, 292), true)
	u.shade(panel, Rect2(2, 2, 838, 294), [Color("10161f00"), Color("10161fff")], true)
	u.label(panel, "Donjon conquis" if won else "Vous avez succombé", Rect2(0, 246, 842, 87),
		43, u.GOLD if won else u.RED, u.CENTER, true)
	u.label(panel, state.hero.name, Rect2(45, 343, 752, 53), 28, u.IVORY, u.CENTER)
	u.label(panel, "Salle %d sur %d    ·    Ennemis vaincus  %d" % [state.room, state.max_rooms, state.kills],
		Rect2(15, 410, 812, 43), 21, u.MUTED, u.CENTER)
	var score := "Score final    %d" % state.score
	if state.get("creative", false):
		score += "   ·   Mode Créatif"
	u.label(panel, score, Rect2(17, 457, 808, 55), 26 if state.get("creative", false) else 30, u.GOLD, u.CENTER, true)
	if not saved:
		u.label(panel, "Échec de la sauvegarde du résultat.", Rect2(17, 510, 808, 46), 20, u.RED, u.CENTER)
		u.button(panel, "Réessayer", Rect2(103, 569, 302, 65), _retry_end, "primary")
		u.button(panel, "Quitter sans enregistrer", Rect2(437, 569, 302, 65), _abandon_end, "danger")
		return
	_end_buttons(panel)


func _end_buttons(panel: Panel) -> void:
	u.button(panel, "Retour au menu", Rect2(103, 569, 302, 65), app.home)
	u.button(panel, "Nouvelle aventure", Rect2(437, 569, 302, 65), app.creation, "primary")


func _retry_end() -> void:
	checkpoint()
	_ending()


func _abandon_end() -> void:
	app.message("Quitter sans sauvegarder", "La progression depuis la dernière sauvegarde sera perdue.",
		app.home, "Quitter", _ending)


func shortcut(key: int) -> void:
	if busy:
		return
	match key:
		KEY_1, KEY_2, KEY_3:
			attack(key - KEY_1)
		KEY_KP_1, KEY_KP_2, KEY_KP_3:
			attack(key - KEY_KP_1)
		KEY_I:
			inventory()
		KEY_P:
			_ability()
		KEY_J:
			journal()
		KEY_F1:
			help_panel()
		KEY_ENTER, KEY_KP_ENTER:
			advance()
