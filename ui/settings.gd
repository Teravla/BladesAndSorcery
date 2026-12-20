extends Control

## Les réglages restent dans un brouillon jusqu'au clic sur Enregistrer.
signal preview(options: Dictionary)
signal applied
signal closed

const Store = preload("res://core/store.gd")
const Kit = preload("res://ui/kit.gd")
const GOLD := Kit.GOLD
const TABS := {"access": "Interface", "graphics": "Graphismes"}
const GRAPHICS := ["Resolution", "TextureFilter", "VisualEffects", "Fullscreen"]

var _store: Store
var _kit := Kit.new()
var _access: Dictionary
var _tab: String
var _nav := {}
var _scroll: ScrollContainer
var _content: VBoxContainer
var _notice: Label
var _reset: Button
var _title: Label
var _fullscreen: CheckButton


func setup(store: Store, initial_tab: String = "") -> void:
	_store = store
	_access = store.access.duplicate(true)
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
	if key not in TABS:
		key = "access"
	_tab = key
	for child in _content.get_children():
		_content.remove_child(child)
		child.queue_free()
	_scroll.scroll_vertical = 0
	for tab in _nav:
		_kit.style_button(_nav[tab], "selected" if tab == key else "ghost")
	_reset.text = "Graphismes par défaut" if key == "graphics" else "Interface par défaut"
	_notice.text = ""
	match key:
		"access":
			_access_page()
		"graphics":
			_graphics_page()


func _restore_defaults() -> void:
	for key in Store.ACCESS:
		if (key in GRAPHICS) == (_tab == "graphics"):
			_access[key] = Store.ACCESS[key]
	_refresh_interface()
	preview.emit(_access)
	_page(_tab)
	_notice.text = "Valeurs par défaut rétablies. Enregistrez pour les conserver."


func _apply() -> void:
	var old_access := _store.access
	_store.access = _access
	if not _store.save_settings():
		_store.access = old_access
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
	var box := CheckButton.new()
	box.text = caption
	box.custom_minimum_size.y = 40
	box.button_pressed = _access[key]
	box.toggled.connect(func(active):
		_access[key] = active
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
	var group := _column(parent, 2)
	var line := _row(group)
	_label(line, caption).size_flags_horizontal = SIZE_EXPAND_FILL
	var value_label := _label(line, _volume(_access[key]), 20, GOLD)
	var limits := Store.limits(key)
	var slider := HSlider.new()
	slider.custom_minimum_size.y = 22
	slider.add_theme_stylebox_override("slider", _kit.box(Color("56565c"), Color.TRANSPARENT, 0, 3))
	slider.add_theme_stylebox_override("grabber_area", _kit.box(Color("ccab79"), Color.TRANSPARENT, 0, 3))
	slider.add_theme_stylebox_override("grabber_area_highlight", _kit.box(GOLD, Color.TRANSPARENT, 0, 3))
	slider.min_value = limits[0]
	slider.max_value = limits[1]
	slider.step = limits[2]
	slider.value = _access[key]
	slider.value_changed.connect(func(value: float):
		if _access[key] is int:
			_access[key] = roundi(value)
		else:
			_access[key] = value
		value_label.text = _volume(value)
		preview.emit(_access)
	)
	group.add_child(slider)


func _volume(number: float) -> String:
	return "%d %%" % roundi(number)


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


func toggle_fullscreen() -> void:
	_access.Fullscreen = not _access.Fullscreen
	if is_instance_valid(_fullscreen) and _fullscreen.is_inside_tree() and _tab in ["access", "graphics"]:
		_fullscreen.set_pressed_no_signal(_access.Fullscreen)
	preview.emit(_access)
