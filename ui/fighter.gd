extends Control
## Cible de combat. Sa position reste fixe pendant les animations du sprite.
signal chosen

const Kit = preload("res://ui/kit.gd")
const Actors = preload("res://core/actors.gd")
const Items = preload("res://core/items.gd")
const RANK := {"Weak": "Faible", "Standard": "", "Strong": "Élite", "Boss": "Boss"}

var u: Kit
var sprite: TextureRect
var hp_fill: ColorRect
var hp_caption: Label
var max_hp: int
var target: Button
var is_hero: bool


func setup(kit: Kit, actor: Dictionary, index: int, options: Dictionary, count: int) -> void:
	u = kit
	is_hero = index < 0
	max_hp = actor.max_hp
	var width := size.x
	var middle := width / 2.0
	var art_size := 370.0 if is_hero or actor.get("tier") == "Boss" else (285.0 if count == 3 else 316.0)
	var key := "Hero" if is_hero else "Enemy"
	# La mise à l'échelle prend les pieds comme origine et conserve les zones cliquables.
	var shadow := Control.new()
	shadow.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(shadow)
	shadow.draw.connect(func():
		shadow.draw_set_transform(Vector2(middle, 350), 0.0, Vector2(1, 0.18))
		shadow.draw_circle(Vector2.ZERO, art_size * 0.37, Color("00000091"), true, -1.0, true)
	)
	sprite = u.picture(self, "res://assets/characters/%s.png" % Actors.portrait(actor.kind),
		Rect2(middle - art_size * 0.5, 358 - art_size, art_size, art_size))
	sprite.add_to_group("pixel_art")
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if u.access.get("TextureFilter", "original") == "original" else CanvasItem.TEXTURE_FILTER_PARENT_NODE
	sprite.pivot_offset = Vector2(art_size * 0.5, art_size)
	sprite.scale = Vector2(options[key + "SpriteScaleWidth"], options[key + "SpriteScaleHeight"])
	var span := minf(270.0, width - 18.0)
	var panel := u.panel(self, Rect2(middle - span / 2, 363, span, 84), "inset")
	panel.mouse_filter = MOUSE_FILTER_IGNORE
	var caption: String = actor.name
	var accent := u.SEA
	if not is_hero:
		var rank: String = RANK[actor.tier]
		caption = "%d   %s" % [index + 1, Actors.ENEMY_LABELS[actor.kind].capitalize()]
		if not rank.is_empty():
			caption += "  ·  " + rank
		accent = u.GOLD if actor.tier in ["Boss", "Strong"] else u.IVORY
	u.label(panel, caption, Rect2(7, 3, span - 14, 33), 19, accent, u.CENTER)
	u.color_rect(panel, Rect2(13, 39, span - 26, 7), Color("432b2e"))
	hp_fill = u.color_rect(panel, Rect2(13, 39, span - 26, 7), u.SEA if is_hero else u.RED)
	hp_caption = u.label(panel, "", Rect2(0, 46, span, 33), 17, u.IVORY, u.CENTER)
	health(actor.hp)
	target = Button.new()
	target.flat = true
	target.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	target.tooltip_text = _describe(actor)
	target.pressed.connect(chosen.emit)
	for state in ["normal", "pressed", "hover", "hover_pressed", "disabled"]:
		target.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	if not is_hero:
		target.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	target.mouse_entered.connect(_highlight.bind(true))
	target.mouse_exited.connect(_highlight.bind(false))
	target.focus_entered.connect(_highlight.bind(true))
	target.focus_exited.connect(_highlight.bind(false))
	u.place(self, target, Rect2(0, maxf(0, 358 - art_size), width, minf(358, art_size) + 89))


func _highlight(on: bool) -> void:
	sprite.modulate = Color(1.25, 1.19, 1.08) if on and not target.disabled else Color.WHITE


func _describe(actor: Dictionary) -> String:
	var info: String = actor.name + "\n"
	info += "Inspecter le héros" if is_hero else "Attaquer  ·  " + u.TRAITS[actor.personality]
	info += "\n%d – %d dégâts %s" % [actor.damage_min, actor.damage_max, Items.DAMAGE[actor.damage_type]]
	info += "\nAbsorption %d  ·  Esquive %d %%" % [actor.soak, roundi(actor.dodge * 100)]
	for kind in actor.modifiers:
		var rate := roundi((actor.modifiers[kind] - 1.0) * 100)
		if rate != 0:
			info += "\n%+d %% de dégâts %s reçus" % [rate, Items.DAMAGE[kind]]
	return info


func health(current: int) -> void:
	hp_fill.size.x = (hp_fill.get_parent().size.x - 26.0) * current / max_hp
	hp_caption.text = "%d / %d PV" % [current, max_hp]


func lunge(duration: float) -> void:
	var start := sprite.position
	var tween := create_tween().set_trans(Tween.TRANS_QUAD)
	var direction := 1.0 if is_hero else -1.0
	tween.tween_property(sprite, "position", start + Vector2(56 * direction, -10), duration * 0.36)
	tween.tween_property(sprite, "position", start, duration * 0.58)


func impact(event: Dictionary, duration: float) -> void:
	health(event.target_hp)
	var value := "Esquive"
	if event.hit:
		value = "−%d" % event.damage if event.damage else "Bloqué"
	if event.critical:
		value += " !"
	var text := u.label(self, value, Rect2(-20, 54, size.x + 40, 66), 40,
		u.GOLD if event.critical else u.IVORY, u.CENTER)
	text.add_theme_color_override("font_outline_color", Color("160d0a"))
	text.add_theme_constant_override("outline_size", 9)
	var tween := create_tween().set_parallel()
	tween.tween_property(text, "position:y", -8.0, duration)
	if event.hit:
		sprite.modulate = Color("ff7963")
		tween.tween_property(sprite, "modulate", Color.TRANSPARENT if event.dead else Color.WHITE, duration)
	tween.chain().tween_callback(text.queue_free)
