extends Control

const Kit = preload("res://ui/kit.gd")
const Online = preload("res://ui/online.gd")
const MENU_SHADE := [Color("080e16ff"), Color("0d151eed"), Color("0a141c62"),
	Color("0a141c0a"), Color("0a141c00")]

var app
var u: Kit
var _credits: Control
var _roll: Tween
var _menu_shade: TextureRect
var _floor_shade: TextureRect


func setup(root) -> void:
	app = root
	u = app.u
	$Shade.color = Color("0e141e")
	$Shade.visible = u.opaque
	_menu_shade = u.shade($Background, app.FULL, MENU_SHADE)
	_floor_shade = u.shade($Background, Rect2(0, 620, 1440, 280), [Color("050c1600"), Color("050c16bf")], true)
	$Profile.text = app.store.player_name + "   ✎"
	$Profile.pressed.connect(app.preferences.bind("data"))
	$Profile.tooltip_text = "Renommer le profil"
	if app.store.creative_mode:
		u.label(self, "Mode Créatif", Rect2(68, 105, 290, 40), 20, u.SEA)
	else:
		var amount: int = app.store.gold()
		u.label(self, "%d pièces d’or" % amount if amount >= 0 else "Portefeuille indisponible",
			Rect2(68, 105, 360, 40), 18, u.GOLD if amount >= 0 else u.RED)
	$Ornaments.draw.connect(_ornaments.bind($Ornaments))
	for heading in [$Blades, $LinkWord, $Sorcery, $VII, $NewGame, $History]:
		heading.add_theme_font_override("font", u.heading)
	u.style_button($NewGame, "primary")
	$NewGame.add_theme_font_size_override("font_size", u.font_size(22))
	$History.add_theme_font_size_override("font_size", u.font_size(21))
	$NewGame.pressed.connect(app.creation)
	$History.pressed.connect(app.history)
	u.button(self, "Multijoueur", Rect2(96, 691, 432, 40), _online)
	$Tutorial.pressed.connect(app.start_tutorial)
	$Settings.pressed.connect(app.preferences)
	$Credits.pressed.connect(_show_credits)
	$Quit.pressed.connect(back)
	for button in [$Settings, $Credits, $Quit, $Tutorial]:
		u.style_button(button, "ghost")
	var saves: Array = app.store.statistical_saves()
	if not saves.is_empty():
		var best: int = 0
		for data in saves:
			best = maxi(best, data.score)
		u.label(self, "Record du profil   ·   %d points" % best, Rect2(60, 474, 504, 36), 18, u.GOLD, u.CENTER)
	if u.animated:
		modulate.a = 0.3
		create_tween().tween_property(self, "modulate:a", 1.0, 0.42)


func set_background_bounds(bounds: Rect2) -> void:
	_menu_shade.position = Vector2.ZERO
	_menu_shade.size = bounds.size
	var colors := PackedColorArray([MENU_SHADE[0]])
	var offsets := PackedFloat32Array([0.0])
	for i in MENU_SHADE.size():
		var offset := (-bounds.position.x + i * 360.0) / bounds.size.x
		if offset > offsets[-1]:
			offsets.append(offset)
			colors.append(MENU_SHADE[i])
	if offsets[-1] < 1.0:
		offsets.append(1.0)
		colors.append(MENU_SHADE[-1])
	var gradient: Gradient = _menu_shade.texture.gradient
	gradient.offsets = offsets
	gradient.colors = colors
	_floor_shade.position = Vector2(0, 620 - bounds.position.y)
	_floor_shade.size = Vector2(bounds.size.x, bounds.end.y - 620)
	$Shade.position = bounds.position
	$Shade.size = Vector2(630 - bounds.position.x, bounds.size.y)


func _ornaments(canvas: Control) -> void:
	# Filets dorés du titre.
	var tint := Color("bd955c")
	for y in [294, 435]:
		for side in [-1, 1]:
			var end := Vector2(312 + 170 * side, y)
			canvas.draw_line(Vector2(312 + 64 * side, y), end, tint, 1.5, true)
			canvas.draw_colored_polygon(PackedVector2Array([end + Vector2.UP * 4, end + Vector2.RIGHT * 7,
				end + Vector2.DOWN * 4, end + Vector2.LEFT * 7]), tint)
	for x in [222, 391]:
		canvas.draw_line(Vector2(x, 813), Vector2(x, 834), tint, 1.0)


func back() -> void:
	app.message("Quitter le jeu", "Voulez-vous fermer Blades and Sorcery VII ?", app.shutdown, "Quitter")


func _online() -> void:
	var view := Online.new()
	u.place(app.modal(), view, app.FULL)
	view.setup(app)


func _show_credits() -> void:
	var panel: Panel = u.panel(app.modal(), Rect2(355, 93, 730, 714))
	u.label(panel, "Crédits", Rect2(0, 30, 730, 68), 42, u.GOLD, u.CENTER, true)
	var mask := Control.new()
	u.place(panel, mask, Rect2(15, 120, 700, 460))
	mask.clip_contents = true
	_credits = Control.new()
	mask.add_child(_credits)
	var lines := ["Blades and Sorcery VII", "Conception et développement",
		"Yann Renvoise  ·  Valentin Menon", "EFREI  ·  Projet .NET",
		"Moteur de jeu", "Godot Engine  ·  godotengine.org/license",
		"Typographies", "Cinzel  ·  The Cinzel Project Authors",
		"Lato  ·  Łukasz Dziedzic", "SIL Open Font License 1.1",
		"Merci d’avoir joué !"]
	for i in lines.size():
		var title := i in [0, 4, 6, 10]
		u.label(_credits, lines[i], Rect2(0, i * 57, 700, 52), 26 if title else 20,
			u.GOLD if title else u.IVORY, u.CENTER, title)
	if u.animated:
		_roll = _credits.create_tween().set_loops()
		_roll.tween_property(_credits, "position:y", -645.0, 22.0)
		_roll.tween_property(_credits, "position:y", 460.0, 0.0)
		_roll.tween_property(_credits, "position:y", 0.0, 14.0)
		var pause: Button = u.button(panel, "Pause", Rect2(120, 615, 220, 56), Callable())
		pause.pressed.connect(func():
			if _roll.is_running():
				_roll.pause()
				pause.text = "Reprendre"
			else:
				_roll.play()
				pause.text = "Pause"
		)
	else:
		_credits.scale = Vector2.ONE * 0.72
		_credits.position.x = 98
	u.button(panel, "Retour", Rect2(390, 615, 220, 56), app.close_modal)
