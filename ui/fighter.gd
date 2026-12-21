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
var death_mark: Control


func setup(kit: Kit, actor: Dictionary, index: int, options: Dictionary, count: int, compact := false) -> void:
	u = kit
	is_hero = index < 0
	max_hp = actor.max_hp
	var width := size.x
	var middle := width / 2.0
	var art_size := 370.0 if is_hero or actor.get("tier") == "Boss" else (285.0 if count == 3 else 316.0)
	var extra := 22.0 if compact and not is_hero else 0.0
	var bar_height := 60.0 + extra if compact else 84.0
	var baseline := size.y - bar_height - 6.0 if compact else 358.0
	if compact:
		art_size = minf(width * 1.05, baseline)
	var key := "Hero" if is_hero else "Enemy"
	# La mise à l'échelle prend les pieds comme origine et conserve les zones cliquables.
	var shadow := Control.new()
	shadow.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(shadow)
	shadow.draw.connect(func():
		shadow.draw_set_transform(Vector2(middle, baseline - 8), 0.0, Vector2(1, 0.18))
		shadow.draw_circle(Vector2.ZERO, art_size * 0.37, Color("00000091"), true, -1.0, true)
	)
	if is_hero and actor.get("active", false):
		var halo := Control.new()
		halo.name = "TurnHalo"
		halo.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(halo)
		halo.draw.connect(func():
			halo.draw_set_transform(Vector2(middle, baseline - art_size * 0.52), 0.0, Vector2(0.7, 1.0))
			for i in range(18, 0, -1):
				halo.draw_circle(Vector2.ZERO, art_size * (0.32 + i * 0.014), Color(u.GOLD, 0.012), true, -1.0, true)
		)
	sprite = u.picture(self, "res://assets/characters/%s.png" % actor.kind,
		Rect2(middle - art_size * 0.5, baseline - art_size, art_size, art_size))
	sprite.add_to_group("pixel_art")
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if u.access.get("TextureFilter", "original") == "original" else CanvasItem.TEXTURE_FILTER_PARENT_NODE
	sprite.pivot_offset = Vector2(art_size * 0.5, art_size)
	sprite.scale = Vector2(options[key + "SpriteScaleWidth"], options[key + "SpriteScaleHeight"])
	var span := minf(270.0, width - (8.0 if compact else 18.0))
	var panel := u.panel(self, Rect2(middle - span / 2, baseline + 5, span, bar_height), "inset")
	panel.mouse_filter = MOUSE_FILTER_IGNORE
	var caption: String = actor.name
	var accent := u.SEA
	if not is_hero:
		var rank: String = RANK[actor.tier]
		caption = "%d   %s" % [index + 1, actor.name]
		if not rank.is_empty():
			caption += "  ·  " + rank
		accent = u.GOLD if actor.tier in ["Boss", "Strong"] else u.IVORY
	if actor.get("active", false):
		panel.add_theme_stylebox_override("panel", u.box(Color("152d2d"), u.GOLD, 2))
		accent = u.GOLD
	if actor.get("leader", false):
		panel.add_theme_stylebox_override("panel", u.box(
			Color("152d2d") if actor.get("active", false) else Color("090e15"), u.RED, 3))
	var line := 24 if compact else 33
	var name_size := 15 if compact else 19
	var name_label := u.label(panel, caption, Rect2(5, 2, span - 10, line + extra), name_size, accent, u.CENTER)
	if not is_hero:
		var font := u.theme.default_font
		var pixels := u.font_size(name_size)
		if compact:
			name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			name_label.add_theme_constant_override("line_spacing", 0)
			while pixels > 11 and font.get_multiline_string_size(caption, u.CENTER, span - 10, pixels).y > line + extra:
				pixels -= 1
		else:
			while pixels > 11 and font.get_string_size(caption, u.CENTER, -1, pixels).x > span - 10:
				pixels -= 1
		name_label.add_theme_font_size_override("font_size", pixels)
	name_label.tooltip_text = caption
	if is_hero and actor.get("stunned", false):
		var stunned: Label = u.label(self, "ÉTOURDI", Rect2(0, maxf(0, baseline - art_size), width, 34),
			16, u.GOLD, u.CENTER, true)
		stunned.name = "Stunned"
		stunned.add_theme_color_override("font_outline_color", Color("160d0a"))
		stunned.add_theme_constant_override("outline_size", 5)
	var bar := Rect2(13, 27 + extra if compact else 39, span - 26, 6)
	u.color_rect(panel, bar, Color("432b2e"))
	hp_fill = u.color_rect(panel, bar, u.SEA if is_hero else u.RED)
	hp_caption = u.label(panel, "", Rect2(0, 33 + extra if compact else 46, span, line), 14 if compact else 17, u.IVORY, u.CENTER)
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
	u.place(self, target, Rect2(0, maxf(0, baseline - art_size), width, minf(baseline, art_size) + bar_height + 5))


func mark_fallen(status: String, actionable: bool) -> void:
	sprite.hide()
	hp_caption.text = status
	hp_caption.add_theme_color_override("font_color", u.GOLD if actionable else u.RED)
	death_mark = Control.new()
	death_mark.mouse_filter = MOUSE_FILTER_IGNORE
	var center := sprite.position + sprite.size * 0.5
	var radius := clampf(sprite.size.y * 0.30, 36, 62)
	u.place(self, death_mark, Rect2(center, Vector2.ZERO))
	death_mark.draw.connect(func():
		death_mark.draw_circle(Vector2.ZERO, radius, Color("0d1019ef"), true, -1, true)
		death_mark.draw_arc(Vector2.ZERO, radius, 0, TAU, 64, u.GOLD if actionable else Color("ad5148"), 3, true)
		for direction in [Vector2(1, 1), Vector2(1, -1)]:
			var end: Vector2 = direction * radius * 0.44
			death_mark.draw_line(-end, end, u.RED, radius * 0.19, true)
	)
	target.disabled = not actionable
	target.mouse_default_cursor_shape = CURSOR_POINTING_HAND if actionable else CURSOR_ARROW


func revive(hp: int) -> void:
	if is_instance_valid(death_mark):
		death_mark.hide()
	sprite.show()
	hp_caption.remove_theme_color_override("font_color")
	health(hp)
	if u.animated:
		sprite.modulate = u.SEA
		create_tween().tween_property(sprite, "modulate", Color.WHITE, 0.3)


func _highlight(on: bool) -> void:
	if is_instance_valid(death_mark) and not target.disabled:
		death_mark.scale = Vector2.ONE * (1.1 if on else 1.0)
	sprite.modulate = Color(1.25, 1.19, 1.08) if on and not target.disabled else Color.WHITE


func _describe(actor: Dictionary) -> String:
	var info: String = actor.name + "\n"
	if actor.get("leader", false):
		info += "Chef du groupe\n"
	if actor.get("stunned", false):
		info += "Étourdi\n"
	if actor.has("combat_stats"):
		var stats: Dictionary = actor.combat_stats
		info += "Dégâts : %d–%d · %s" % [int(stats.get("DamageMin", 0)),
			int(stats.get("DamageMax", 0)), str(actor.get("damage_type", ""))]
		for row in [["Accuracy", "Précision", " %"], ["Speed", "Vitesse", ""],
				["Soak", "Absorption", ""], ["Dodge", "Esquive", " %"],
				["CritChance", "Critique", " %"], ["RegenValue", "Régénération", " PV"],
				["RegenChance", "Chance de régénération", " %"], ["Stun", "Étourdissement", " %"],
				["BaseStunResistance", "Résistance à l’étourdissement", " %"]]:
			if stats.has(row[0]):
				info += "\n%s : %s%s" % [row[1], str(stats[row[0]]), row[2]]
		for kind in actor.get("modifiers", {}):
			var amount := roundi((float(actor.modifiers[kind]) - 1.0) * 100)
			info += "\nRés. %s : %+d %%" % [Items.DAMAGE.get(kind, kind), amount]
		return info
	info += "Statistiques du héros" if is_hero else "Attaquer  ·  " + u.TRAITS[actor.personality]
	for row in Kit.stat_rows(actor):
		info += "\n%s %s : %s" % [Items.STAT_SYMBOLS[row.key], row.label, row.value]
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
