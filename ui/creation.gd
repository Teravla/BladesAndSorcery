extends Control

const Kit = preload("res://ui/kit.gd")
const Items = preload("res://core/items.gd")
const Actors = preload("res://core/actors.gd")
const TRAIT_INFO := {
	"Standard": "Les caractéristiques de la classe restent inchangées.",
	"Brave": "Plus robuste et plus puissant, mais moins habile à esquiver.",
	"Cautious": "Bonne défense et régénération accrue, au prix de la vitesse et de la force.",
	"Curious": "Un peu plus de précision, d’agilité, d’esquive et de régénération.",
	"Greedy": "Rapide et incisif, mais plus fragile et moins agile en défense.",
	"Impulsive": "Plus de puissance, de vitesse et de vol de vie, moins de précision et d’esquive.",
}
const CLASS_INFO := {
	"Warrior": "Encaisse les coups et étourdit ses adversaires.",
	"Rogue": "Esquive les attaques et joue souvent en premier.",
	"Sorcerer": "Inflige de lourds dégâts magiques et se régénère.",
	"Alchemist": "Prépare une potion de soin par salle.",
	"Archer": "Attaque à distance avec 20 % de dégâts supplémentaires.",
	"Necromancer": "Réanime un ennemi vaincu comme allié pendant trois tours.",
}
var app
var u: Kit
var kind := "Warrior"
var personality := "Standard"
var artifact := ""
var hero_name: LineEdit
var launch: Button
var classes := {}
var traits := {}
var artifacts := {}
var portrait: Control
var trait_hint: Label
var artifact_hint: Label


func set_background_bounds(bounds: Rect2) -> void:
	$Shade.position = bounds.position
	$Shade.size = bounds.size


func setup(root) -> void:
	app = root
	u = app.u
	kind = app.store.starting_choice("kind")
	personality = app.store.starting_choice("personality")
	artifact = app.store.starting_choice("artifact")
	$Back.pressed.connect(app.home)
	$Heading.add_theme_font_override("font", u.heading)
	u.label(self, app.store.player_name, Rect2(1160, 40, 214, 55), 19, u.IVORY, u.RIGHT)
	var left := $ClassPanel
	var form := $Form
	portrait = Control.new()
	u.place(left, portrait, Rect2(0, 0, 506, 718))
	for key in u.CLASS_NAMES:
		var x := 20 + classes.size() % 3 * 157
		var y := 24 + floori(classes.size() / 3.0) * 55
		classes[key] = u.button(left, u.CLASS_NAMES[key], Rect2(x, y, 151, 50), _select_class.bind(key))
	u.label(form, "Nom du héros", Rect2(32, 29, 300, 46), 23, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	hero_name = $Form/HeroName
	u.label(form, "Personnalité", Rect2(32, 101, 650, 46), 23, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	for key in u.TRAITS:
		traits[key] = u.button(form, u.TRAITS[key], _choice_rect(traits.size(), 157), _select_trait.bind(key))
	trait_hint = u.paragraph(form, "", Rect2(33, 263, 725, 64), 18, u.MUTED)
	u.label(form, "Artefact de départ", Rect2(32, 330, 700, 46), 23, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	var options: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/StartingArtifactsConfig.json"))
	for id in options:
		if not options[id].unlocked:
			continue
		if artifact.is_empty():
			artifact = id
		var b := u.button(form, options[id].displayName, _choice_rect(artifacts.size(), 384), _select_artifact.bind(id))
		b.add_theme_font_size_override("font_size", u.font_size(18))
		b.tooltip_text = Items.tooltip(id)
		artifacts[id] = b
	artifact_hint = u.paragraph(form, "", Rect2(33, 545, 725, 56), 19, u.SEA)
	launch = $Form/Launch
	u.style_button(launch, "primary")
	launch.pressed.connect(_begin)
	launch.add_theme_font_override("font", u.heading)
	hero_name.text_changed.connect(_validate)
	hero_name.text_submitted.connect(func(_value): _begin())
	_validate("")
	_refresh()
	hero_name.grab_focus()


func _choice_rect(index: int, y: int) -> Rect2:
	return Rect2(32 + index % 3 * 246, y + floori(index / 3.0) * 55, 236, 47)


func _validate(value: String) -> void:
	launch.disabled = value.strip_edges().is_empty()
	launch.tooltip_text = "Donnez un nom au héros pour commencer." if launch.disabled else ""


func _begin() -> void:
	if not launch.disabled and app.store.class_unlocked(kind) \
			and app.store.unlocked(kind, personality) and app.store.artifact_unlocked(artifact):
		launch.disabled = true
		app.begin(hero_name.text.strip_edges(), kind, personality, artifact)


func _select_class(key: String) -> void:
	if not app.store.class_unlocked(key):
		return
	kind = key
	if not app.store.unlocked(kind, personality):
		personality = app.store.starting_choice("personality")
	_refresh()


func _select_trait(key: String) -> void:
	if not app.store.unlocked(kind, key):
		return
	personality = key
	_refresh()


func _select_artifact(id: String) -> void:
	if not app.store.artifact_unlocked(id):
		return
	artifact = id
	_refresh()


func _highlight(group: Dictionary, selected: String) -> void:
	for key in group:
		u.style_button(group[key], "selected" if key == selected else "normal")


func _refresh() -> void:
	_highlight(classes, kind)
	_highlight(traits, personality)
	_highlight(artifacts, artifact)
	for key in classes:
		var locked: bool = not app.store.class_unlocked(key)
		classes[key].disabled = locked
		classes[key].tooltip_text = _unlock_hint("kind", key) if locked else CLASS_INFO[key]
	for key in traits:
		var locked: bool = not app.store.unlocked(kind, key)
		traits[key].disabled = locked
		traits[key].tooltip_text = _unlock_hint("personality", key) if locked and not app.store.creative_mode \
			else ("Désactivé dans les options créatives." if locked else TRAIT_INFO[key])
	for key in artifacts:
		var locked: bool = not app.store.artifact_unlocked(key)
		artifacts[key].disabled = locked
		artifacts[key].tooltip_text = _unlock_hint("artifact", key) if locked else Items.tooltip(key)
	trait_hint.text = TRAIT_INFO[personality]
	artifact_hint.text = Items.item(artifact).description
	u.clear(portrait)
	var stats: Dictionary = app.game.preview(kind, personality, artifact, app.store.rules_for(app.store.creative_mode),
		app.store.skill_tree(kind))
	var image := u.picture(portrait, "res://assets/characters/%s.png" % Actors.portrait(kind), Rect2(40, 140, 426, 288))
	image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if u.access.get("TextureFilter", "original") == "original" else CanvasItem.TEXTURE_FILTER_PARENT_NODE
	image.add_to_group("pixel_art")
	u.paragraph(portrait, CLASS_INFO[kind], Rect2(30, 443, 446, 55), 18, u.IVORY, u.CENTER)
	var weapons := 2 if "SideWeapon" in Items.class_slots(kind) else 1
	u.label(portrait, "%d arme%s · %d artefacts" % [weapons, "s" if weapons > 1 else "", 4 - weapons],
		Rect2(30, 500, 446, 27), 18, u.SEA, u.CENTER)
	u.color_rect(portrait, Rect2(32, 532, 442, 1), Color("64563e"))
	var values := [
		["Vie", "%d PV" % stats.max_hp], ["Dégâts", "%d – %d" % [stats.damage_min, stats.damage_max]],
		["Précision", "%d %%" % roundi(stats.accuracy * 100)], ["Esquive", "%d %%" % roundi(stats.dodge * 100)],
		["Absorption", str(stats.soak)], ["Critique", "%d %%" % roundi(stats.crit_chance * 100)],
	]
	for i in values.size():
		var x := 32 + i % 2 * 234
		var y := 550 + floori(i / 2.0) * 48
		u.label(portrait, values[i][0], Rect2(x, y, 120, 40), 18, u.MUTED)
		u.label(portrait, values[i][1], Rect2(x + 105, y, 103, 40), 20, u.GOLD, u.RIGHT)


func _unlock_hint(category: String, id: String) -> String:
	var order: Array = app.store.UNLOCK_ORDER[category]
	var previous: String = order[posmod(order.find(id) - 1, order.size())]
	var names: Dictionary = u.CLASS_NAMES if category == "kind" else (u.TRAITS if category == "personality" else {})
	var name: String = names.get(previous, Items.item(previous).name)
	return "Atteignez la salle 30 dans deux parties avec %s (%d / 2)." % [
		name, app.store.unlock_progress(category, id)]
