extends RefCounted
## Style et primitives partagés par les écrans. Les positions sont exprimées
## dans la résolution de référence du projet (1440 × 900).

const GOLD := Color("edc984")
const IVORY := Color("f5ecda")
const MUTED := Color("bdb8ae")
const SEA := Color("87cfbc")
const RED := Color("eb8b78")
const INK := Color("171516")
const CENTER := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
const TITLE := preload("res://assets/fonts/Cinzel.ttf")
const TEXT := preload("res://assets/fonts/Lato.ttf")
const DROPDOWN_ARROW := preload("res://assets/icons/dropdown_arrow.svg")
const DROPDOWN_CHECK := preload("res://assets/icons/dropdown_check.svg")
const DROPDOWN_LOCK := preload("res://assets/icons/dropdown_lock.svg")
const Items = preload("res://core/items.gd")
const ModelLoader = preload("res://models/loader.gd")
static var CLASS_LANGUAGE: Dictionary = ModelLoader.load_directory("res://language/en/classes")
static var TRAIT_LANGUAGE: Dictionary = ModelLoader.load_directory("res://language/en/personalities")
static var CLASS_NAMES: Dictionary = _language_names(CLASS_LANGUAGE)
static var TRAITS: Dictionary = _language_names(TRAIT_LANGUAGE)
static var CLASS_INFO: Dictionary = _language_field(CLASS_LANGUAGE, "description")
static var TRAIT_INFO: Dictionary = _language_field(TRAIT_LANGUAGE, "description")


static func _language_names(entries: Dictionary) -> Dictionary:
	return _language_field(entries, "name")


static func _language_field(entries: Dictionary, field: String) -> Dictionary:
	var values := {}
	for id in entries:
		values[id] = entries[id].get(field, id)
	return values

var theme: Theme
var access: Dictionary
var heading: Font
var scale_factor: float
var high_contrast: bool
var opaque: bool
var animated: bool
var visual_effects: bool


static func stat_rows(actor: Dictionary) -> Array:
	var rows := [
		{"key": "max_hp", "label": "Points de vie", "value": "%d / %d" % [actor.hp, actor.max_hp]},
		{"key": "regen_value", "label": "Régénération", "value": "%d PV · %d %%" % [maxi(0, actor.regen_value), roundi(actor.regen_chance * 100)]},
		{"key": "life_drain", "label": "Vol de vie", "value": "%d %%" % roundi(actor.life_drain * 100)},
		{"key": "damage", "label": "Dégâts", "value": "%d – %d · %s" % [maxi(0, actor.damage_min), maxi(maxi(0, actor.damage_min), actor.damage_max), Items.DAMAGE[actor.damage_type]]},
		{"key": "accuracy", "label": "Précision", "value": "%d %%" % roundi(actor.accuracy * 100)},
		{"key": "crit_chance", "label": "Coup critique", "value": "%d %%" % roundi(actor.crit_chance * 100)},
		{"key": "stun", "label": "Étourdissement", "value": "%d %%" % roundi(actor.stun * 100)},
		{"key": "agility", "label": "Agilité", "value": "%d %%" % roundi(actor.agility * 100)},
		{"key": "speed", "label": "Vitesse", "value": "%d %%" % roundi(actor.speed * 100)},
		{"key": "dodge", "label": "Esquive", "value": "%d %%" % roundi(actor.dodge * 100)},
		{"key": "soak", "label": "Absorption", "value": str(actor.soak)},
	]
	for kind in Items.DAMAGE:
		var amount := roundi((maxf(0.0, actor.modifiers.get(kind, 1.0)) - 1.0) * 100)
		rows.append({"key": "resistance", "label": "Reçu · " + Items.DAMAGE[kind],
			"value": "%+d %%" % amount if amount != 0 else "0 %", "amount": amount})
	return rows


func configure(options: Dictionary) -> void:
	access = options
	animated = not access.get("DisableAnimations", false)
	visual_effects = access.get("VisualEffects", true)
	high_contrast = access.get("HighContrast", false)
	opaque = access.get("DisableTransparency", false) or high_contrast
	scale_factor = {"small": 0.9, "medium": 1.0, "large": 1.1, "xl": 1.2}.get(access.get("FontSize", ""), 1.0)
	if access.get("LargeUi", false):
		scale_factor *= 1.1
	theme = Theme.new()
	theme.default_font = TEXT
	heading = TITLE
	match access.get("FontFamily"):
		"serif":
			var serif := SystemFont.new()
			serif.font_names = PackedStringArray(["Georgia", "Liberation Serif", "DejaVu Serif"])
			theme.default_font = serif
			heading = serif
		"sans-serif":
			heading = TEXT
	theme.default_font_size = font_size(20)
	theme.set_color("font_color", "Label", Color.WHITE if high_contrast else IVORY)
	for control in ["Button", "CheckButton", "CheckBox"]:
		for state in ["normal", "hover", "pressed", "disabled", "hover_pressed", "focus"]:
			var variant := "ghost" if control in ["CheckButton", "CheckBox"] else "normal"
			theme.set_stylebox(state, control, _button_box(variant, state))
		theme.set_color("font_color", control, Color.WHITE if high_contrast else IVORY)
		theme.set_color("font_hover_color", control, GOLD)
		theme.set_color("font_pressed_color", control, GOLD)
		theme.set_color("font_disabled_color", control, Color("a6a8ad"))
		theme.set_constant("outline_size", control, 0)
	_configure_dropdowns()
	theme.set_color("font_color", "LineEdit", IVORY)
	theme.set_color("font_placeholder_color", "LineEdit", MUTED)
	theme.set_color("caret_color", "LineEdit", GOLD)
	theme.set_color("selection_color", "LineEdit", Color("605339"))
	theme.set_stylebox("normal", "LineEdit", box(Color("0b1118"), Color("776347"), 1, 13))
	theme.set_stylebox("focus", "LineEdit", box(Color.TRANSPARENT, GOLD, 2))
	theme.set_stylebox("panel", "Panel", _panel_box("normal"))
	theme.set_stylebox("panel", "PanelContainer", _panel_box("normal"))
	theme.set_stylebox("panel", "TooltipPanel", box(Color("101720"), GOLD, 1, 14))
	theme.set_color("font_color", "TooltipLabel", IVORY)
	theme.set_font_size("font_size", "TooltipLabel", font_size(17))


func _configure_dropdowns() -> void:
	var brass := GOLD if high_contrast else Color("96794c")
	for control in ["OptionButton", "PopupMenu"]:
		theme.set_font_size("font_size", control, font_size(18))
		theme.set_color("font_color", control, Color.WHITE if high_contrast else IVORY)
		theme.set_color("font_disabled_color", control, MUTED if high_contrast else Color("9ba5b2"))
		theme.set_color("font_hover_color", control, GOLD)
		theme.set_constant("h_separation", control, 10)
		theme.set_constant("outline_size", control, 0)
	theme.set_icon("arrow", "OptionButton", DROPDOWN_ARROW)
	theme.set_constant("arrow_margin", "OptionButton", 8)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var active: bool = state in ["hover", "pressed", "hover_pressed"]
		var fill := Color("242e39") if active else Color("0d151e")
		var edge := GOLD if active else brass
		var field := box(fill, edge if state != "disabled" else Color("46505a"), 1, 5)
		field.content_margin_left = 15
		field.content_margin_right = 10
		theme.set_stylebox(state, "OptionButton", field)
	theme.set_stylebox("focus", "OptionButton", box(Color.TRANSPARENT, GOLD, 2))
	for state in ["pressed", "hover_pressed", "focus"]:
		theme.set_color("font_" + state + "_color", "OptionButton", GOLD)

	var panel := box(Color("101923"), brass, 1, 6, 5)
	panel.shadow_color = Color(0, 0, 0, 0.4)
	panel.shadow_size = 6
	panel.shadow_offset = Vector2(0, 3)
	var hover := box(Color("354047"), GOLD, 0, 0, 2)
	hover.border_width_left = 3
	theme.set_stylebox("panel", "PopupMenu", panel)
	theme.set_stylebox("hover", "PopupMenu", hover)
	theme.set_constant("item_start_padding", "PopupMenu", 10)
	theme.set_constant("item_end_padding", "PopupMenu", 14)
	theme.set_constant("v_separation", "PopupMenu", 15)
	# Keep native keyboard selection and tooltips, with no radio dots on empty rows.
	var blank := ImageTexture.create_from_image(Image.create_empty(1, 1, false, Image.FORMAT_RGBA8))
	theme.set_icon("radio_unchecked", "PopupMenu", blank)
	theme.set_icon("radio_checked", "PopupMenu", DROPDOWN_CHECK)
	theme.set_icon("radio_unchecked_disabled", "PopupMenu", DROPDOWN_LOCK)
	theme.set_icon("radio_checked_disabled", "PopupMenu", DROPDOWN_LOCK)


func font_size(base: int) -> int:
	return roundi(base * scale_factor) if base <= 26 else base


func box(fill: Color, edge := Color.TRANSPARENT, width := 0, padding := 0, radius := 4) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_border_width_all(width)
	style.border_color = edge
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(padding)
	return style


func _panel_box(kind: String) -> StyleBoxFlat:
	if kind == "inset":
		return box(Color("090e15"), Color("a99b80") if high_contrast else Color("38363a"), 1)
	var body := Color("10161f") if opaque else Color("10161ff7")
	var style := box(body, GOLD if high_contrast else Color("826942"), 1)
	style.shadow_size = 12
	style.shadow_color = Color(0, 0, 0, 0.27)
	return style


func _button_box(kind: String, state: String) -> StyleBoxFlat:
	var active := state in ["hover", "hover_pressed", "pressed"]
	var padding := 7 if access.get("LargeUi", false) else 4
	if state == "focus":
		return box(Color.TRANSPARENT, Color("fff3c9"), 2, padding)
	if state == "disabled":
		return box(Color("161a21"), Color("3c3b39"), 1, padding)
	var edge := GOLD if active or high_contrast else Color("816947")
	var fill := Color("35302b") if active else Color("1a2029")
	match kind:
		"primary":
			fill = Color("ffe0a2") if active else Color("e6bc76")
			edge = Color("fff1bf")
		"multiplayer":
			fill = Color("236762") if active else Color("144846")
			edge = Color("b0f8e2") if active or high_contrast else SEA
		"quit":
			fill = Color("bb353b") if active else Color("98242d")
			edge = Color("ffb5ab") if active or high_contrast else Color("f37a74")
		"selected":
			fill = Color("51402b") if active else Color("3b3024")
			edge = GOLD
		"ghost":
			if not active:
				return box(Color.TRANSPARENT, Color.TRANSPARENT, 0, padding)
			fill = Color("27272c")
			edge = Color("78613e")
		"danger":
			fill = Color("682c29") if active else Color("432326")
			edge = RED
	if state == "pressed":
		fill = fill.darkened(0.12)
	return box(fill, edge, 1, padding)


func place(parent: Node, child: Control, rect: Rect2) -> void:
	parent.add_child(child)
	child.position = rect.position
	child.size = rect.size


func panel(parent: Node, rect: Rect2, kind := "normal") -> Panel:
	var result := Panel.new()
	result.add_theme_stylebox_override("panel", _panel_box(kind))
	place(parent, result, rect)
	return result


func label(parent: Node, text: String, rect: Rect2, size := 20, color := IVORY,
		align := HORIZONTAL_ALIGNMENT_LEFT, title := false) -> Label:
	var result := Label.new()
	result.text = text
	result.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	result.horizontal_alignment = align
	result.clip_text = true
	result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if high_contrast and (color == MUTED or color == IVORY):
		color = Color.WHITE
	result.add_theme_color_override("font_color", color)
	result.add_theme_font_size_override("font_size", font_size(size))
	if title:
		result.add_theme_font_override("font", heading)
	place(parent, result, rect)
	return result


func paragraph(parent: Node, text: String, rect: Rect2, size := 20, color := IVORY,
		align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var result := label(parent, text, rect, size, color, align)
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result.add_theme_constant_override("line_spacing", 3)
	return result


func button(parent: Node, text: String, rect: Rect2, action: Callable, kind := "normal") -> Button:
	var result := Button.new()
	result.text = text
	result.clip_text = true
	result.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if kind != "normal":
		style_button(result, kind)
	if action.is_valid():
		result.pressed.connect(action)
	place(parent, result, rect)
	return result


func style_button(target: Button, kind: String) -> void:
	for state in ["normal", "hover", "hover_pressed", "pressed", "disabled", "focus"]:
		target.add_theme_stylebox_override(state, _button_box(kind, state))
	var base := Color.WHITE if high_contrast else IVORY
	match kind:
		"primary":
			base = INK
		"selected":
			base = GOLD
		"multiplayer", "quit":
			base = Color.WHITE
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		target.add_theme_color_override(key, base)


func picture(parent: Node, path: String, rect: Rect2, cover := false) -> TextureRect:
	var result := TextureRect.new()
	result.texture = load(path)
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	result.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	result.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if cover else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	place(parent, result, rect)
	return result


func color_rect(parent: Node, rect: Rect2, color: Color) -> ColorRect:
	var result := ColorRect.new()
	result.color = color
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(parent, result, rect)
	return result


func shade(parent: Node, rect: Rect2, colors: Array, vertical := false) -> TextureRect:
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray(colors)
	var offsets := PackedFloat32Array()
	for i in colors.size():
		offsets.append(float(i) / (colors.size() - 1))
	gradient.offsets = offsets
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	if vertical:
		texture.fill_to = Vector2.DOWN
	var result := TextureRect.new()
	result.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	result.texture = texture
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(parent, result, rect)
	return result


func clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
