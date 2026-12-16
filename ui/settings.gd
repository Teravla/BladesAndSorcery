extends Control

## Les réglages restent dans un brouillon jusqu'au clic sur Enregistrer.
## Les actions sur les sauvegardes sont indépendantes de ce brouillon.
signal applied
signal closed

const Store = preload("res://core/store.gd")
const Actors = preload("res://core/actors.gd")
const Kit = preload("res://ui/kit.gd")
const GOLD := Kit.GOLD
const TABS := {
	"access": "Interface", "gameplay": "Donjon", "hero": "Héros",
	"enemy": "Ennemis", "sprites": "Bestiaire", "data": "Profils",
}

var _store: Store
var _kit := Kit.new()
var _rules: Dictionary
var _access: Dictionary
var _tab: String
var _nav := {}
var _scroll: ScrollContainer
var _content: VBoxContainer
var _notice: Label
var _reset: Button
var _expanded := ""


func setup(store: Store, admin: bool, initial_tab: String = "") -> void:
	_store = store
	_access = store.access.duplicate(true)
	_rules = store.settings.duplicate(true)
	_kit.configure(_access)
	theme = _kit.theme
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	add_child(panel)
	var inset := Vector2(0.075, 0.045) if admin else Vector2(0.105, 0.12)
	panel.set_anchor_and_offset(SIDE_RIGHT, 1.0 - inset.x, 0)
	panel.set_anchor_and_offset(SIDE_BOTTOM, 1.0 - inset.y, 0)
	panel.set_anchor_and_offset(SIDE_LEFT, inset.x, 0)
	panel.set_anchor_and_offset(SIDE_TOP, inset.y, 0)
	var margin := MarginContainer.new()
	panel.add_child(margin)
	for side in ["top", "bottom", "left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 26)
	var layout := _column(margin, 16)
	var heading := _row(layout)
	var crest := TextureRect.new()
	crest.texture = preload("res://assets/emblem.svg")
	crest.custom_minimum_size = Vector2(56, 56)
	crest.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	crest.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	heading.add_child(crest)
	var title := _label(heading, "Administration" if admin else "Son et accessibilité", 34, GOLD)
	title.add_theme_font_override("font", _kit.heading)
	if admin:
		var bar := _row(layout, 10)
		for key in TABS:
			var btn := _button(bar, TABS[key], _page.bind(key))
			btn.size_flags_horizontal = SIZE_EXPAND_FILL
			_nav[key] = btn
	layout.add_child(HSeparator.new())
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	layout.add_child(_scroll)
	_content = _column(_scroll, 14)
	_notice = _label(layout, "", 18, GOLD)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(HSeparator.new())
	var footer := _row(layout)
	var back := _button(footer, "Retour", closed.emit)
	back.tooltip_text = "Fermer sans appliquer les réglages (Échap)"
	var spacer := Control.new()
	spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	footer.add_child(spacer)
	_reset = _button(footer, "", _restore_defaults)
	_reset.custom_minimum_size.x = 240
	_button(footer, "Enregistrer", _apply, "primary").custom_minimum_size.x = 170
	_page(initial_tab if initial_tab in _nav else ("gameplay" if admin else "access"))


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		closed.emit()


func _page(key: String) -> void:
	_tab = key
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	_scroll.scroll_vertical = 0
	for tab in _nav:
		_kit.style_button(_nav[tab], "selected" if tab == key else "ghost")
	_reset.visible = key != "data"
	_reset.text = "Interface par défaut" if key == "access" else "Jeu par défaut"
	_notice.text = ""
	match key:
		"access":
			_access_page()
		"gameplay":
			_game_page()
		"hero", "enemy":
			_actor_page("GlobalHero" if key == "hero" else "GlobalEnemy")
		"sprites":
			_sprite_page()
		"data":
			_profiles_page()


func _restore_defaults() -> void:
	if _tab == "access":
		_access = Store.ACCESS.duplicate(true)
	else:
		_rules = Store.GAMEPLAY.duplicate(true)
	_page(_tab)
	_notice.text = "Valeurs par défaut rétablies. Enregistrez pour les conserver."


func _apply() -> void:
	var old_access := _store.access
	var old_rules := _store.settings
	_store.access = _access
	_store.settings = _rules
	if not _store.save_settings():
		_store.access = old_access
		_store.settings = old_rules
		_notice.text = "Échec de l’enregistrement des réglages. Vérifiez l’espace disque."
		return
	applied.emit()
	closed.emit()


func _column(parent: Node, gap := 12) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", gap)
	box.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(box)
	return box


func _row(parent: Node, gap := 16) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", gap)
	parent.add_child(box)
	return box


func _label(parent: Node, caption: String, font_size := 0, color := Color.WHITE) -> Label:
	var label := Label.new()
	label.text = caption
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if font_size > 0:
		label.add_theme_font_size_override("font_size", _kit.font_size(font_size))
	if color != Color.WHITE:
		label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _section(parent: Node, caption: String) -> void:
	_label(parent, caption, 24, GOLD)


func _button(parent: Node, caption: String, callback: Callable, style := "normal") -> Button:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(callback)
	button.custom_minimum_size = Vector2(100, 42)
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	if style != "normal":
		_kit.style_button(button, style)
	parent.add_child(button)
	button.custom_minimum_size.x = maxf(100, button.get_minimum_size().x + 20)
	return button


func _toggle(parent: Node, key: String, caption: String) -> CheckButton:
	var options := _access if key in Store.ACCESS else _rules
	var box := CheckButton.new()
	box.text = caption
	box.custom_minimum_size.y = 40
	box.button_pressed = options[key]
	box.toggled.connect(func(active): options[key] = active)
	parent.add_child(box)
	return box


func _select(parent: Node, key: String, caption: String, choices: Dictionary) -> void:
	var line := _row(parent)
	_label(line, caption).size_flags_horizontal = SIZE_EXPAND_FILL
	var menu := OptionButton.new()
	for choice in choices:
		menu.add_item(choices[choice])
	menu.select(choices.keys().find(_access[key]))
	menu.custom_minimum_size = Vector2(240, 40)
	menu.item_selected.connect(func(index): _access[key] = choices.keys()[index])
	line.add_child(menu)


func _slider(parent: Node, key: String, caption: String) -> void:
	var options := _access if key in Store.ACCESS else _rules
	var group := _column(parent, 2)
	var line := _row(group)
	_label(line, caption).size_flags_horizontal = SIZE_EXPAND_FILL
	var value_label := _label(line, _display(key, options[key]), 20, GOLD)
	var limits := Store.limits(key)
	var slider := HSlider.new()
	slider.custom_minimum_size.y = 22
	slider.add_theme_stylebox_override("slider", _kit.box(Color("56565c"), Color.TRANSPARENT, 0, 3))
	slider.add_theme_stylebox_override("grabber_area", _kit.box(Color("ccab79"), Color.TRANSPARENT, 0, 3))
	slider.add_theme_stylebox_override("grabber_area_highlight", _kit.box(GOLD, Color.TRANSPARENT, 0, 3))
	slider.min_value = limits[0]
	slider.max_value = limits[1]
	slider.step = limits[2]
	slider.value = options[key]
	slider.value_changed.connect(func(value: float):
		if options[key] is int:
			options[key] = roundi(value)
		else:
			options[key] = value
		value_label.text = _display(key, value)
	)
	group.add_child(slider)


func _display(key: String, number: float) -> String:
	if key.ends_with("Volume"):
		return "%d %%" % roundi(number)
	if key == "MaxRooms" or Store.GAMEPLAY[key] is int:
		return str(roundi(number))
	if Store.GAMEPLAY[key] > 0:
		return ("× %.2f" % number).replace(".", ",")
	return "%+d %%" % roundi(number * 100)


func _access_page() -> void:
	var columns := _row(_content, 64)
	var left := _column(columns, 16)
	_section(left, "Volume")
	_slider(left, "MasterVolume", "Général")
	_slider(left, "MusicVolume", "Musique")
	_slider(left, "SfxVolume", "Effets sonores")
	_section(left, "Texte")
	_select(left, "FontSize", "Taille", Store.FONT_SIZES)
	_select(left, "FontFamily", "Police", Store.FONTS)
	var right := _column(columns, 16)
	_section(right, "Lisibilité")
	_toggle(right, "HighContrast", "Contraste élevé")
	_toggle(right, "DisableTransparency", "Fonds opaques")
	_toggle(right, "LargeUi", "Agrandir l’interface")
	_section(right, "Interactions")
	_toggle(right, "EasyDragDrop", "Faciliter le glisser-déposer")
	_toggle(right, "DisableAnimations", "Désactiver les animations")


func _game_page() -> void:
	var columns := _row(_content, 64)
	var left := _column(columns)
	_section(left, "Exploration")
	_slider(left, "MaxRooms", "Salles par nouveau donjon")
	_toggle(left, "EnableRoomScaling", "Difficulté croissante")
	_slider(left, "DangerLimit", "Dernière salle qui renforce les ennemis")
	_section(left, "Dégâts")
	var hero := _toggle(left, "SaveCharacterStatsAfterFightIfEnemyAttack", "Le héros peut perdre des PV")
	hero.tooltip_text = "La fuite coûte toujours 3 PV."
	var enemies := _toggle(left, "SaveCharacterStatsAfterFightIfHeroAttack", "Les ennemis peuvent perdre des PV")
	enemies.tooltip_text = "Des ennemis invulnérables empêchent la victoire."
	enemies.toggled.connect(_damage_warning)
	_damage_warning(enemies.button_pressed)
	_slider(left, "GlobalDamageResistanceModifier", "Résistance de tous les combattants")
	var right := _column(columns)
	_section(right, "Initiative et enchaînements")
	_slider(right, "GlobalHeroTurnChance", "Bonus d’initiative du héros")
	_toggle(right, "EnableExtraTurns", "Tours supplémentaires")
	_toggle(right, "EnableHeroChainAttacks", "Enchaînements du héros")
	_toggle(right, "EnableEnemyChainAttacks", "Enchaînements des ennemis")
	_slider(right, "GlobalHeroExtraAttackChance", "Bonus de tour du héros")
	_slider(right, "GlobalEnemyExtraAttackChance", "Bonus de tour des ennemis")


func _damage_warning(can_lose_hp: bool) -> void:
	_notice.text = "" if can_lose_hp else "Les ennemis invulnérables empêchent de conquérir le donjon."


func _actor_page(prefix: String) -> void:
	var columns := _row(_content, 64)
	var left := _column(columns, 16)
	_section(left, "Survie")
	_slider(left, prefix + "HPModifier", "Points de vie")
	_slider(left, prefix + "SoakBonus", "Bonus d’absorption")
	_slider(left, prefix + "DodgeModifier", "Esquive")
	_slider(left, prefix + "RegenChanceModifier", "Probabilité de régénération")
	_slider(left, prefix + "RegenValueModifier", "PV régénérés supplémentaires")
	var right := _column(columns, 16)
	_section(right, "Attaque")
	_slider(right, prefix + "DamageMultiplier", "Dégâts")
	_slider(right, prefix + "AccuracyModifier", "Précision")
	_slider(right, prefix + "CritChanceModifier", "Probabilité de coup critique")
	_slider(right, prefix + "CritValue", "Dégâts critiques")
	_notice.text = "Les caractéristiques de base s’appliquent aux personnages nouvellement créés."


func _sprite_page() -> void:
	_section(_content, "Ennemis autorisés dans les nouvelles salles")
	var gallery := _row(_content, 8)
	for kind in Store.ENEMIES:
		var entry := _column(gallery, 4)
		var image := TextureRect.new()
		image.texture = load("res://assets/characters/%s.png" % kind)
		image.custom_minimum_size.y = 125
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		entry.add_child(image)
		var toggle := CheckBox.new()
		toggle.text = Actors.ENEMY_LABELS[kind].capitalize()
		toggle.size_flags_horizontal = SIZE_SHRINK_CENTER
		toggle.button_pressed = kind in _rules.AllowedEnemyTypes
		toggle.toggled.connect(_toggle_enemy.bind(kind, toggle))
		entry.add_child(toggle)
	_content.add_child(HSeparator.new())
	var columns := _row(_content, 64)
	for group in ["Hero", "Enemy"]:
		var pane := _column(columns)
		_section(pane, "Taille du héros" if group == "Hero" else "Taille des ennemis")
		_slider(pane, group + "SpriteScaleWidth", "Largeur")
		_slider(pane, group + "SpriteScaleHeight", "Hauteur")
	var presets := _row(_content)
	_button(presets, "Mode chibi", _set_scale.bind(0.65, 0.5))
	_button(presets, "Taille normale", _set_scale.bind(1.0, 1.0))


func _toggle_enemy(active: bool, kind: String, toggle: CheckBox) -> void:
	var allowed: Array = _rules.AllowedEnemyTypes
	_notice.text = ""
	if active:
		allowed.append(kind)
	elif allowed.size() == 1:
		toggle.set_pressed_no_signal(true)
		_notice.text = "Gardez au moins un type d’ennemi pour peupler les salles."
	else:
		allowed.erase(kind)


func _set_scale(width: float, height: float) -> void:
	for group in ["Hero", "Enemy"]:
		_rules[group + "SpriteScaleWidth"] = width
		_rules[group + "SpriteScaleHeight"] = height
	_page("sprites")


func _profiles_page() -> void:
	var stats := _store.statistics()
	var count := 0
	var active := 0
	var total := 0
	var leader := ""
	for profile in stats:
		count += stats[profile].games.size()
		total += int(stats[profile].score)
		active += int(stats[profile].active)
		if not stats[profile].games.is_empty() and (leader.is_empty() or stats[profile].score > stats[leader].score):
			leader = profile
	var summary := _row(_content)
	_metric(summary, "Profils actifs", "%d / %d" % [active, stats.size()])
	_metric(summary, "Aventures", str(count))
	_metric(summary, "Score moyen", ("%.1f" % (float(total) / stats.size())).replace(".", ","))
	_metric(summary, "Meilleur profil", Store.PROFILES[leader] if count > 0 else "—")
	_content.add_child(HSeparator.new())
	for profile in stats:
		_profile_row(profile, stats[profile])
	_content.add_child(HSeparator.new())
	var actions := _row(_content)
	_button(actions, "Exporter en CSV", _export_profiles)
	var clear := _button(actions, "Effacer toutes les aventures", _clear.bind(""), "danger")
	clear.disabled = count == 0
	_notice.text = "Les actions sur les profils s’appliquent immédiatement."


func _metric(parent: Node, title: String, value: String) -> void:
	var column := _column(parent, 4)
	_label(column, title, 18)
	_label(column, value, 23, GOLD)


func _profile_row(profile: String, stats: Dictionary) -> void:
	var row := _row(_content)
	var title: String = Store.PROFILES[profile]
	var count: int = stats.games.size()
	_label(row, title, 22, GOLD).custom_minimum_size.x = 180
	var points := "%d point%s" % [stats.score, "s" if stats.score > 1 else ""]
	var games := "%d aventure%s" % [count, "s" if count > 1 else ""]
	var label := _label(row, points + "   ·   " + games)
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	_button(row, "Masquer" if _expanded == profile else "Voir", _expand.bind(profile))
	if profile != "admin":
		_button(row, "Désactiver" if stats.active else "Réactiver",
			_switch_profile.bind(profile, not stats.active))
	_button(row, "Vider", _clear.bind(profile), "danger").disabled = count == 0
	if _expanded != profile:
		return
	_personalities(profile)
	_section(_content, "Aventures")
	if count == 0:
		_label(_content, "Aucune aventure sur ce profil.")
	for game in stats.games:
		var details := _row(_content)
		var text := "%s    ·    Salle %d    ·    %d pts    ·    %s" % [
			game.hero.name, game.room, game.score, game.updated_at]
		var name_label := _label(details, text)
		name_label.size_flags_horizontal = SIZE_EXPAND_FILL
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_label.tooltip_text = "Création le %s\nDernière partie le %s\n%s" % [
			game.created_at, game.updated_at, game.dungeon]
		_button(details, "Supprimer", _ask.bind(
			"Supprimer l’aventure de %s sur le profil « %s » ?" % [game.hero.name, title],
			_store.erase.bind(profile, game.id)), "danger")


func _personalities(profile: String) -> void:
	_section(_content, "Personnalités autorisées pour les nouveaux héros")
	var grid := GridContainer.new()
	grid.columns = Actors.personalities.size() + 1
	grid.add_theme_constant_override("h_separation", 12)
	_content.add_child(grid)
	_label(grid, "Classe", 18, GOLD)
	for trait_name in Actors.personalities:
		var title := _label(grid, Kit.TRAITS[trait_name], 18, GOLD)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.size_flags_horizontal = SIZE_EXPAND_FILL
	for kind in Actors.HEROES:
		_label(grid, Kit.CLASS_NAMES[kind])
		for trait_name in Actors.personalities:
			var check := CheckBox.new()
			check.size_flags_horizontal = SIZE_SHRINK_CENTER
			check.button_pressed = _store.unlocked(profile, kind, trait_name)
			check.disabled = trait_name == "Standard"
			check.tooltip_text = "%s · %s" % [Kit.CLASS_NAMES[kind], Kit.TRAITS[trait_name]]
			check.toggled.connect(_set_trait.bind(profile, kind, trait_name, check))
			grid.add_child(check)


func _set_trait(allowed: bool, profile: String, kind: String, trait_name: String, check: CheckBox) -> void:
	if not _store.set_unlocked(profile, kind, trait_name, allowed):
		check.set_pressed_no_signal(not allowed)
		_notice.text = "Impossible d’enregistrer cette personnalité."


func _expand(profile: String) -> void:
	_expanded = "" if _expanded == profile else profile
	_page("data")


func _switch_profile(profile: String, active: bool) -> void:
	var ok := _store.set_enabled(profile, active)
	_page("data")
	if not ok:
		_notice.text = "Impossible de modifier l’état du profil."


func _clear(profile: String) -> void:
	var target: String = "tous les profils" if profile == "" else Store.PROFILES[profile]
	_ask("Effacer définitivement toutes les aventures de %s ?" % target, _erase_all.bind(profile))


func _erase_all(profile: String) -> bool:
	var targets := Store.PROFILES.keys() if profile.is_empty() else [profile]
	for target in targets:
		for game in _store.saves(target):
			if not _store.erase(target, game.id):
				return false
	return true


func _ask(question: String, action: Callable) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Confirmer la suppression"
	dialog.dialog_text = question
	dialog.ok_button_text = "Supprimer"
	dialog.cancel_button_text = "Annuler"
	add_child(dialog)
	dialog.canceled.connect(dialog.queue_free)
	dialog.confirmed.connect(func():
		dialog.queue_free()
		var ok: bool = action.call()
		_page("data")
		_notice.text = "Suppression terminée." if ok else "Suppression incomplète. Vérifiez le disque."
	)
	dialog.popup_centered()
	dialog.get_cancel_button().grab_focus()


func _export_profiles() -> void:
	var path := _store.export_csv()
	_notice.text = "Export enregistré dans %s" % path if path else "Échec de l’export CSV."
