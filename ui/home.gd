extends Control

const Kit = preload("res://ui/kit.gd")

var app
var u: Kit
var _credits: Control
var _roll: Tween


func setup(root) -> void:
	app = root
	u = app.u
	$Shade.color = Color("0e141e")
	$Shade.visible = u.opaque
	u.shade($Background, app.FULL, [Color("080e16ff"), Color("0d151eed"), Color("0a141c62"),
		Color("0a141c0a"), Color("0a141c00")])
	u.shade($Background, Rect2(0, 620, 1440, 280), [Color("050c1600"), Color("050c16bf")], true)
	$Profile.text = app.store.PROFILES[app.profile] + "    ▾"
	$Profile.pressed.connect(_profiles)
	$Profile.tooltip_text = "Changer de profil ou accéder à l’administration"
	$Admin.visible = app.profile == "admin"
	$Admin.pressed.connect(app.preferences.bind("gameplay"))
	$Ornaments.draw.connect(_ornaments.bind($Ornaments))
	for heading in [$Blades, $LinkWord, $Sorcery, $VII, $NewGame, $History]:
		heading.add_theme_font_override("font", u.heading)
	u.style_button($NewGame, "primary")
	$NewGame.add_theme_font_size_override("font_size", u.font_size(22))
	$History.add_theme_font_size_override("font_size", u.font_size(21))
	$NewGame.pressed.connect(app.creation)
	$History.pressed.connect(app.history)
	$Settings.pressed.connect(app.preferences)
	$Credits.pressed.connect(_show_credits)
	$Quit.pressed.connect(back)
	for button in [$Settings, $Credits, $Quit]:
		u.style_button(button, "ghost")
	var saves: Array = app.store.saves(app.profile)
	if not saves.is_empty():
		var best: int = 0
		for data in saves:
			best = maxi(best, data.score)
		u.label(self, "Record du profil   ·   %d points" % best, Rect2(60, 698, 504, 36), 18, u.GOLD, u.CENTER)
	if u.animated:
		modulate.a = 0.3
		create_tween().tween_property(self, "modulate:a", 1.0, 0.42)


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


func _profiles() -> void:
	var panel: Panel = u.panel(app.modal(), Rect2(421, 177, 598, 546))
	u.label(panel, "Choix du profil", Rect2(0, 32, 598, 70), 36, u.GOLD, u.CENTER, true)
	u.label(panel, "Les aventures de chaque profil sont conservées sur ce PC.",
		Rect2(15, 103, 568, 40), 18, u.MUTED, u.CENTER)
	var y := 171
	for id in app.store.PROFILES:
		var active: bool = app.store.enabled(id)
		var caption: String = app.store.PROFILES[id]
		if not active:
			caption += "   ·   Désactivé"
		var button: Button = u.button(panel, caption, Rect2(70, y, 458, 67), _choose.bind(id),
			"selected" if id == app.profile else "normal")
		button.disabled = not active
		y += 82
	u.button(panel, "Retour", Rect2(180, 445, 238, 56), app.close_modal, "ghost")


func _choose(id: String) -> void:
	app.profile = id
	app.home()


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
