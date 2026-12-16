extends Control

const Kit = preload("res://ui/kit.gd")
const Actors = preload("res://core/actors.gd")
var app
var u: Kit


func setup(root) -> void:
	app = root
	u = app.u
	$Back.pressed.connect(app.home)
	$Heading.add_theme_font_override("font", u.heading)
	u.label(self, app.store.player_name, Rect2(1160, 40, 214, 55), 19, u.IVORY, u.RIGHT)
	var panel := $Adventures
	var saves: Array = app.store.saves()
	if saves.is_empty():
		u.picture(panel, "res://assets/emblem.svg", Rect2(560, 127, 122, 122))
		u.label(panel, "Aucune aventure", Rect2(50, 281, 1142, 63), 32, u.GOLD, u.CENTER, true)
		u.paragraph(panel, "Votre progression sera enregistrée automatiquement à chaque tour.",
			Rect2(120, 351, 1002, 52), 21, u.MUTED, u.CENTER)
		u.button(panel, "Nouvelle aventure", Rect2(435, 458, 372, 62), app.creation, "primary")
		return
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	u.place(panel, scroll, Rect2(24, 23, 1194, 654))
	var rows := VBoxContainer.new()
	scroll.add_child(rows)
	rows.size_flags_horizontal = SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 13)
	for game in saves:
		_row(rows, game)


func _row(rows: VBoxContainer, game: Dictionary) -> void:
	var row := u.panel(rows, Rect2(), "inset")
	row.custom_minimum_size = Vector2(1150, 146)
	u.picture(row, "res://assets/characters/%s.png" % Actors.portrait(game.hero.kind), Rect2(12, 12, 122, 122))
	var name_label := u.label(row, game.hero.name, Rect2(156, 11, 360, 43), 25, u.GOLD)
	name_label.tooltip_text = game.hero.name
	name_label.mouse_filter = MOUSE_FILTER_PASS
	var info := "%s   ·   %s   ·   %d PV" % [u.CLASS_NAMES[game.hero.kind], u.TRAITS[game.hero.personality], game.hero.hp]
	u.label(row, info, Rect2(156, 53, 360, 40), 18)
	u.label(row, game.updated_at, Rect2(156, 94, 350, 36), 17, u.MUTED)
	var dungeon := u.label(row, game.dungeon, Rect2(530, 11, 317, 43), 19)
	dungeon.mouse_filter = MOUSE_FILTER_PASS
	dungeon.tooltip_text = game.dungeon
	u.label(row, "Salle %d / %d" % [game.room, game.max_rooms], Rect2(530, 53, 323, 40), 19, u.MUTED)
	var score := "%d points" % game.score
	if game.get("creative", false):
		score += "   ·   Mode Créatif"
	u.label(row, score, Rect2(530, 94, 323, 36), 19, u.GOLD)
	if game.phase in ["dead", "victory"]:
		var won: bool = game.phase == "victory"
		u.label(row, "Victoire" if won else "Défaite", Rect2(855, 45, 154, 54), 21, u.SEA if won else u.RED, u.CENTER)
	else:
		u.button(row, "Reprendre", Rect2(855, 45, 154, 54), app.resume.bind(game), "primary")
	u.button(row, "Effacer", Rect2(1021, 45, 126, 54), _confirm.bind(game), "ghost")


func _confirm(game: Dictionary) -> void:
	app.message("Effacer l’aventure", "Supprimer définitivement la partie de %s et sa copie de secours ?" % game.hero.name,
		_delete.bind(game), "Effacer")


func _delete(game: Dictionary) -> void:
	if app.store.erase(game):
		app.history()
	else:
		app.message("Échec de la suppression", "Impossible de supprimer cette partie du disque.")
