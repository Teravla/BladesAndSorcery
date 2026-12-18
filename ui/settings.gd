extends Control

const AccountStore = preload("res://core/account_store.gd")

## Les réglages restent dans un brouillon jusqu'au clic sur Enregistrer.
## Les actions sur les sauvegardes sont indépendantes de ce brouillon.
signal preview(options: Dictionary)
signal applied
signal closed

const Store = preload("res://core/store.gd")
const Actors = preload("res://core/actors.gd")
const Kit = preload("res://ui/kit.gd")
const GOLD := Kit.GOLD
const TABS := {
	"access": "Interface", "graphics": "Graphismes", "gameplay": "Donjon", "hero": "Héros",
	"enemy": "Ennemis", "sprites": "Bestiaire", "data": "Profil",
}
const CREATIVE_TABS := ["gameplay", "hero", "enemy", "sprites"]

var _store: Store
var _kit := Kit.new()
var _rules: Dictionary
var _access: Dictionary
var _creative: bool
var _tab: String
var _nav := {}
var _scroll: ScrollContainer
var _content: VBoxContainer
var _notice: Label
var _reset: Button
var _title: Label
var _name: String
var _fullscreen: CheckButton
var _creative_toggle: CheckButton


func setup(store: Store, initial_tab: String = "") -> void:
	_store = store
	_name = store.player_name
	_creative = store.creative_mode
	_access = store.access.duplicate(true)
	_rules = store.settings.duplicate(true)
	_kit.configure(_access)
	theme = _kit.theme
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	add_child(panel)
	var inset := Vector2(0.075, 0.045)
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
	_title = _label(heading, "Options", 34, GOLD)
	_title.add_theme_font_override("font", _kit.heading)
	var bar := _row(layout, 10)
	for key in TABS:
		var btn := _button(bar, TABS[key], _page.bind(key))
		btn.size_flags_horizontal = SIZE_EXPAND_FILL
		_nav[key] = btn
	_update_navigation()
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
	_page(initial_tab if initial_tab in _nav else "access")


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		closed.emit()


func _page(key: String) -> void:
	if key in CREATIVE_TABS and not _creative:
		key = "access"
	_tab = key
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	_scroll.scroll_vertical = 0
	for tab in _nav:
		_kit.style_button(_nav[tab], "selected" if tab == key else "ghost")
	_reset.visible = key != "data"
	_reset.text = "Graphismes par défaut" if key == "graphics" else ("Interface par défaut" if key == "access" else "Jeu par défaut")
	_notice.text = ""
	match key:
		"access":
			_access_page()
		"graphics":
			_graphics_page()
		"gameplay":
			_game_page()
		"hero", "enemy":
			_actor_page("GlobalHero" if key == "hero" else "GlobalEnemy")
		"sprites":
			_sprite_page()
		"data":
			_profile_page()


func _restore_defaults() -> void:
	if _tab == "graphics":
		for key in ["Resolution", "TextureFilter", "VisualEffects", "Fullscreen"]:
			_access[key] = Store.ACCESS[key]
		preview.emit(_access)
	elif _tab == "access":
		_access = Store.ACCESS.duplicate(true)
		_refresh_interface()
		preview.emit(_access)
	else:
		_rules = Store.GAMEPLAY.duplicate(true)
	_page(_tab)
	_notice.text = "Valeurs par défaut rétablies. Enregistrez pour les conserver."


func _apply() -> void:
	if _name.strip_edges().is_empty():
		_page("data")
		_notice.text = "Entrez un nom pour le profil."
		return
	var old_name := _store.player_name
	_store.player_name = _name.strip_edges()
	var old_access := _store.access
	var old_rules := _store.settings
	var old_creative := _store.creative_mode
	_store.access = _access
	_store.settings = _rules
	_store.creative_mode = _creative
	if not _store.save_settings():
		_store.player_name = old_name
		_store.access = old_access
		_store.settings = old_rules
		_store.creative_mode = old_creative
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
		label.set_meta("base_font_size", font_size)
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
	box.toggled.connect(func(active):
		options[key] = active
		if key in ["HighContrast", "DisableTransparency", "LargeUi"]:
			_refresh_interface()
	)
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
	menu.item_selected.connect(func(index):
		_access[key] = choices.keys()[index]
		_refresh_interface()
		if key in ["Resolution", "TextureFilter"]:
			preview.emit(_access)
	)
	line.add_child(menu)


func _refresh_interface() -> void:
	_kit.configure(_access)
	theme = _kit.theme
	_title.add_theme_font_override("font", _kit.heading)
	for label in find_children("*", "Label", true, false):
		if label.has_meta("base_font_size"):
			label.add_theme_font_size_override("font_size", _kit.font_size(label.get_meta("base_font_size")))
	for key in _nav:
		_kit.style_button(_nav[key], "selected" if key == _tab else "ghost")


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
		if key.ends_with("Volume"):
			preview.emit(_access)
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
	_section(left, "Mode de jeu")
	_creative_toggle = CheckButton.new()
	_creative_toggle.text = "Mode Créatif (OP)"
	_creative_toggle.button_pressed = _creative
	_creative_toggle.tooltip_text = "Autorise les réglages de jeu. Les parties créatives ne comptent pas dans les statistiques."
	_creative_toggle.toggled.connect(_set_creative)
	left.add_child(_creative_toggle)
	_section(left, "Volume")
	_slider(left, "MasterVolume", "Général")
	_slider(left, "MusicVolume", "Musique")
	_slider(left, "SfxVolume", "Effets sonores")
	_section(left, "Texte")
	_select(left, "FontSize", "Taille", Store.FONT_SIZES)
	_select(left, "FontFamily", "Police", Store.FONTS)
	var right := _column(columns, 16)
	_section(right, "Affichage")
	_fullscreen = _toggle(right, "Fullscreen", "Plein écran (F11)")
	_fullscreen.toggled.connect(func(_value): preview.emit(_access))
	_toggle(right, "HighContrast", "Contraste élevé")
	_toggle(right, "DisableTransparency", "Fonds opaques")
	_toggle(right, "LargeUi", "Agrandir l’interface")
	_section(right, "Interactions")
	_toggle(right, "EasyDragDrop", "Faciliter le glisser-déposer")
	_toggle(right, "DisableAnimations", "Désactiver les animations")


func _graphics_page() -> void:
	_section(_content, "Fenêtre")
	_fullscreen = _toggle(_content, "Fullscreen", "Plein écran (F11)")
	_fullscreen.toggled.connect(func(_value): preview.emit(_access))
	_select(_content, "Resolution", "Résolution en mode fenêtré", Store.RESOLUTIONS)
	var note := _label(_content, "En plein écran, la résolution du bureau est utilisée.", 17)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_section(_content, "Rendu")
	_select(_content, "TextureFilter", "Qualité des textures (filtrage)", Store.TEXTURE_FILTERS)
	_toggle(_content, "VisualEffects", "Effets visuels des impacts")


func _set_creative(active: bool) -> void:
	_creative = active
	_update_navigation()
	_notice.text = "Les parties créatives ne comptent pas dans les statistiques." if active else ""


func _update_navigation() -> void:
	for key in CREATIVE_TABS:
		if _nav.has(key):
			_nav[key].disabled = not _creative
			_nav[key].tooltip_text = "" if _creative else "Activez le mode Créatif pour modifier ces règles."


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


func toggle_fullscreen() -> void:
	_access.Fullscreen = not _access.Fullscreen
	if is_instance_valid(_fullscreen) and _fullscreen.is_inside_tree() and _tab in ["access", "graphics"]:
		_fullscreen.set_pressed_no_signal(_access.Fullscreen)
	preview.emit(_access)


func _profile_page() -> void:
	if _store.is_guest():
		_section(_content, "Mode hors ligne")
		_notice.text = "Connectez-vous depuis le menu principal pour enregistrer vos aventures et vos succès."
		if _creative:
			_personalities()
		return
	if _store is AccountStore:
		var client = _store.session
		_section(_content, "Mode en ligne · " + client.username)
		var stats: Dictionary = client.profile
		_label(_row(_content), "%d parties · %d victoires · record salle %d · %d pièces" % [
			stats.games, stats.wins, stats.best_floor, stats.wallet])
		var badges := "Aucun succès" if stats.games == 0 else "Première aventure"
		if stats.wins > 0:
			badges += " · Donjon conquis"
		_label(_row(_content), badges)
	var row := _row(_content)
	_label(row, "Nom du profil", 22, GOLD)
	var field := LineEdit.new()
	field.size_flags_horizontal = SIZE_EXPAND_FILL
	field.max_length = 20
	field.text = _name
	field.text_changed.connect(func(value): _name = value)
	field.text_submitted.connect(func(_value): _apply())
	row.add_child(field)
	field.grab_focus()
	field.select_all()
	var games := _store.saves()
	var actions := _row(_content)
	_label(actions, "%d aventure(s)" % games.size()).size_flags_horizontal = SIZE_EXPAND_FILL
	_button(actions, "Exporter en CSV", _export_profiles)
	_button(actions, "Effacer les aventures", _clear, "danger").disabled = games.is_empty()
	if _creative:
		_personalities()
		_notice.text = "Enregistrez pour valider le nom. Les changements de personnalités sont immédiats."
	else:
		_notice.text = "Enregistrez pour valider le nom. Les personnalités se règlent en mode Créatif."


func _personalities() -> void:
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
			check.button_pressed = _store.creative_unlocked(kind, trait_name)
			check.disabled = trait_name == "Standard"
			check.tooltip_text = "%s · %s" % [Kit.CLASS_NAMES[kind], Kit.TRAITS[trait_name]]
			check.toggled.connect(_set_trait.bind(kind, trait_name, check))
			grid.add_child(check)


func _set_trait(allowed: bool, kind: String, trait_name: String, check: CheckBox) -> void:
	if not _creative:
		check.set_pressed_no_signal(not allowed)
		return
	if not _store.set_unlocked(kind, trait_name, allowed):
		check.set_pressed_no_signal(not allowed)
		_notice.text = "Impossible d’enregistrer cette personnalité."


func _clear() -> void:
	_ask("Effacer définitivement toutes les aventures et leurs copies de secours ?", _erase_all)


func _erase_all() -> bool:
	for game in _store.saves():
		if not _store.erase(game):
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
