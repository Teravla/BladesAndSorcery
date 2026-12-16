extends Control

const Kit = preload("res://ui/kit.gd")
const Adventure = preload("res://core/adventure.gd")
const Fighter = preload("res://ui/fighter.gd")
const Inventory = preload("res://ui/inventory.gd")
const Items = preload("res://core/items.gd")

var app
var u: Kit
var game: Adventure
var state: Dictionary
var hero: Fighter
var enemies: Array[Fighter] = []
var busy := false
var saved := true
var save_status: Label
var hint: Label
var hero_commands: Control
var outcome := ""


func setup(root) -> void:
	app = root
	u = app.u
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


func _refresh(opening := false) -> void:
	u.clear($Stage)
	u.clear($HUD)
	enemies.clear()
	var background := "res://assets/rooms/%s." % state.background
	background += "png" if state.background == "DungeonClassic" else "jpg"
	$Background.texture = load(background)
	u.shade($Stage, Rect2(0, 0, 1440, 300), [Color("070b10ff"), Color("080b11c0"), Color("0b0d1000")], true)
	u.shade($Stage, Rect2(0, 445, 1440, 302), [Color("080e1400"), Color("070b12e6")], true)
	_header()
	var stats := game.stats()
	hero = Fighter.new()
	u.place($Stage, hero, Rect2(100, 203, 375, 451))
	hero.setup(u, stats, -1, game.settings, 1)
	hero.chosen.connect(inventory)
	var count: int = state.enemies.size()
	var spacing := 274.0 if count == 3 else 321.0
	for i in count:
		var x := 1000.0 + (i - count * 0.5) * spacing
		var fighter := Fighter.new()
		u.place($Stage, fighter, Rect2(x, 203, spacing, 451))
		fighter.setup(u, state.enemies[i], i, game.settings, count)
		fighter.chosen.connect(attack.bind(i))
		enemies.append(fighter)
	if state.phase == "cleared":
		_loot()
	_footer(stats)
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


func _header() -> void:
	u.color_rect($HUD, Rect2(0, 87, 1440, 1), Color("8b6a43"))
	u.picture($HUD, "res://assets/emblem.svg", Rect2(27, 16, 54, 54))
	u.label($HUD, "Salle %d / %d" % [state.room, state.max_rooms], Rect2(97, 7, 203, 38), 21, u.GOLD)
	u.label($HUD, "%d points" % state.score, Rect2(97, 44, 203, 31), 17, u.IVORY)
	var description := u.label($HUD, state.description, Rect2(45, 98, 1350, 45), 19, u.IVORY, u.CENTER)
	description.add_theme_color_override("font_outline_color", Color("0a0c12"))
	description.add_theme_constant_override("outline_size", 5)


func _footer(stats: Dictionary) -> void:
	u.color_rect($HUD, Rect2(0, 684, 1440, 1), Color("9b784b"))
	for x in [388, 1086]:
		u.color_rect($HUD, Rect2(x, 708, 1, 167), Color("574832"))
	var role: String = "%s  ·  %s" % [u.CLASS_NAMES[stats.kind], u.TRAITS[stats.personality]]
	u.label($HUD, role, Rect2(35, 698, 346, 50), 22, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	var info := [
		[{"Cut": "cut", "Blunt": "blunt", "Magical": "magical"}.get(stats.damage_type, "damage"),
			"%d – %d dégâts %s" % [stats.damage_min, stats.damage_max, Items.DAMAGE[stats.damage_type]]],
		["shield", "%d absorption   ·   %d %% esquive" % [stats.soak, roundi(stats.dodge * 100)]],
		["health", "%d PV régénérés   ·   %d %%" % [stats.regen_value, roundi(stats.regen_chance * 100)]],
	]
	for i in info.size():
		var y := 755 + i * 41
		u.picture($HUD, "res://assets/icons/icon_%s_32.png" % info[i][0], Rect2(33, y, 29, 29))
		u.label($HUD, info[i][1], Rect2(73, y - 4, 309, 37), 17, u.IVORY)
	var prompt := "Cliquez sur un ennemi pour attaquer."
	if state.phase == "cleared":
		prompt = "Vous pouvez modifier votre équipement."
	elif state.chain > 0:
		prompt = "Tour supplémentaire ! Choisissez une cible."
	hint = u.label($HUD, prompt, Rect2(419, 701, 493, 44), 20, u.SEA)
	u.button($HUD, "Journal", Rect2(933, 699, 128, 48), journal, "ghost")
	var start := maxi(0, state.log.size() - 3)
	for i in range(start, state.log.size()):
		var line := u.label($HUD, state.log[i], Rect2(419, 750 + (i - start) * 40, 637, 35),
			18, u.IVORY if i == state.log.size() - 1 else u.MUTED)
		line.mouse_filter = MOUSE_FILTER_PASS
		line.tooltip_text = state.log[i]
	hero_commands = Control.new()
	u.place($HUD, hero_commands, Rect2(1119, 705, 289, 186))
	u.button(hero_commands, "Inventaire  ·  %d" % state.inventory.size(), Rect2(0, 0, 289, 55), inventory)
	if state.phase == "cleared":
		var caption := "Terminer le donjon" if state.room == state.max_rooms else "Salle suivante  ›"
		u.button(hero_commands, caption, Rect2(0, 66, 289, 56), advance, "primary")
	else:
		var run := u.button(hero_commands, "Fuir   (−3 PV)", Rect2(0, 66, 289, 56), flee)
		run.disabled = state.room == state.max_rooms
		run.tooltip_text = "Impossible de fuir la dernière salle." if run.disabled else "Abandonner le butin de la salle"
	save_status = u.label(hero_commands, "", Rect2(0, 132, 289, 43), 16, u.MUTED, u.CENTER)
	_show_save_status()


func checkpoint() -> void:
	saved = app.store.save(app.profile, state)
	if is_instance_valid(save_status):
		_show_save_status()


func _show_save_status() -> void:
	save_status.text = "Partie enregistrée" if saved else "Échec de la sauvegarde"
	save_status.add_theme_color_override("font_color", u.MUTED if saved else u.RED)


func _loot() -> void:
	var panel := u.panel($HUD, Rect2(651, 206, 654, 399))
	u.label(panel, "Salle sécurisée", Rect2(10, 26, 634, 64), 38, u.GOLD, u.CENTER, true)
	var text := "Aucun butin dans cette salle." if state.loot.is_empty() else "Ajouté à votre inventaire"
	u.label(panel, text, Rect2(15, 103, 624, 42), 21, u.MUTED, u.CENTER)
	for i in state.loot.size():
		var id: String = state.loot[i]
		var item := Items.item(id)
		var b := u.button(panel, item.name + "   ·   " + Items.TYPES[item.type],
			Rect2(54, 169 + 65 * i, 546, 56), inventory, "selected")
		b.tooltip_text = Items.tooltip(id)


func attack(index: int) -> void:
	if busy or app.overlay.visible or state.phase != "fight" or index >= enemies.size():
		return
	game.attack(index)
	checkpoint()
	_animate()


func _animate() -> void:
	busy = true
	for actor in enemies + [hero]:
		actor.target.disabled = true
	hint.text = "Combat en cours…"
	# La sauvegarde contient déjà le résultat du tour. Ces animations ne
	# déclenchent aucune action et peuvent être désactivées sans changer le jeu.
	var step := clampf(1.45 / maxf(game.events.size(), 1), 0.14, 0.43)
	for event in game.events:
		var enemy := enemies[event.index]
		var attacker := hero if event.hero else enemy
		var defender := enemy if event.hero else hero
		if u.animated:
			attacker.lunge(step)
			await get_tree().create_timer(step * 0.35).timeout
			attacker.health(event.attacker_hp)
			defender.impact(event, step * 0.60)
		if event.dead and event.hero:
			app.sound("enemy_death")
		elif event.hit:
			app.sound("punch")
		if u.animated:
			await get_tree().create_timer(step * 0.65).timeout
	busy = false
	_refresh()


func advance() -> void:
	if busy or state.phase != "cleared" or app.overlay.visible:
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


func inventory() -> void:
	if busy:
		return
	var view := Inventory.new()
	u.place(app.modal(), view, app.FULL)
	view.setup(u, game)
	view.closed.connect(app.close_modal)
	view.changed.connect(_equipped)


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
	var sections := [
		["Attaquer", "Cliquez sur une cible ou utilisez les touches 1 à 3. Survolez chaque adversaire pour voir ses faiblesses. La vitesse détermine l’initiative et l’agilité peut offrir un tour supplémentaire."],
		["Survivre", "L’absorption réduit les dégâts reçus. Une esquive les annule. La régénération peut rendre des PV au début d’une attaque. À zéro PV, votre aventure prend fin."],
		["S’équiper", "Cliquez sur votre héros ou ouvrez l’inventaire avec I. Le butin y est déposé dès la fin du combat. Équipez les objets par clic ou glisser-déposer. Les trésors augmentent votre score."],
		["Avancer", "Appuyez sur Entrée après la victoire. Fuir coûte 3 PV et abandonne le butin de la salle. Vous devrez vaincre les derniers ennemis pour terminer le donjon."],
		["Sauvegarder", "Chaque action est enregistrée. Échap ouvre la pause. Retrouvez la partie dans « Mes aventures » avec le même profil. J ouvre le journal et F11 bascule le plein écran."],
	]
	for i in sections.size():
		var y := 117 + 127 * i
		u.label(panel, sections[i][0], Rect2(35, y, 226, 85), 22, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
		u.paragraph(panel, sections[i][1], Rect2(264, y - 6, 757, 109), 18)


func back() -> void:
	if busy:
		return
	var panel := u.panel(app.modal(), Rect2(422, 174, 596, 552))
	u.label(panel, "Pause", Rect2(0, 27, 596, 73), 42, u.GOLD, u.CENTER, true)
	u.label(panel, app.store.PROFILES[app.profile] + "   ·   " + state.hero.name, Rect2(25, 115, 546, 40), 20, u.MUTED, u.CENTER)
	u.button(panel, "Reprendre", Rect2(80, 190, 436, 60), app.close_modal, "primary")
	u.button(panel, "Sauvegarder", Rect2(80, 266, 436, 60), _save)
	u.button(panel, "Sauvegarder et retourner au menu", Rect2(80, 342, 436, 60), _save.bind(true))
	if not saved:
		u.button(panel, "Quitter sans sauvegarder", Rect2(80, 432, 436, 57), _abandon, "danger")
	else:
		u.label(panel, "Dernière sauvegarde  ·  " + state.get("updated_at", ""),
			Rect2(20, 433, 556, 56), 17, u.MUTED, u.CENTER)


func _save(leave := false) -> void:
	checkpoint()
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
	u.label(panel, "Score final    %d" % state.score, Rect2(17, 457, 808, 55), 30, u.GOLD, u.CENTER, true)
	if not saved:
		u.label(panel, "Échec de la sauvegarde du résultat.", Rect2(17, 510, 808, 46), 20, u.RED, u.CENTER)
		u.button(panel, "Réessayer", Rect2(103, 569, 302, 65), _retry_end, "primary")
		u.button(panel, "Quitter sans enregistrer", Rect2(437, 569, 302, 65), _abandon_end, "danger")
		return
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
		KEY_J:
			journal()
		KEY_F1:
			help_panel()
		KEY_ENTER, KEY_KP_ENTER:
			advance()
