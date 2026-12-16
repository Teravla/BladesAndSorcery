extends Control
## Panneau de l'aventure. Les clics et le glisser-déposer empruntent
## les mêmes opérations, qui valident les emplacements dans Items.

signal changed
signal closed

const Items = preload("res://core/items.gd")
const Kit = preload("res://ui/kit.gd")
const SLOT_TYPES := {
	"MainWeapon": "Weapon", "SideWeapon": "Weapon", "Armor": "Armor",
	"Apparel": "Apparel", "Artifact1": "Artifact", "Artifact2": "Artifact",
}
const FILTERS := ["Tout", "À équiper", "Trésors"]
const COLORS := {
	"Weapon": Kit.GOLD, "Apparel": Color("a1bde8"), "Armor": Kit.SEA,
	"Artifact": Color("d6abea"), "Treasure": Color("efab68"),
}

var u: Kit
var adventure
var state: Dictionary
var _filter := 0
var _scroll: ScrollContainer
var _details: Panel
var _selected: Button
var _slots := {}
var _bag_buttons := {}


func setup(kit: Kit, game) -> void:
	u = kit
	adventure = game
	state = adventure.state
	size = Vector2(1440, 900)
	_refresh()


func _refresh(preferred_slot := "", preferred_item := "") -> void:
	var offset := _scroll.scroll_vertical if is_instance_valid(_scroll) else 0
	_selected = null
	_slots.clear()
	_bag_buttons.clear()
	u.clear(self)
	var panel := u.panel(self, Rect2(48, 42, 1344, 816))
	u.label(panel, "Inventaire", Rect2(28, 12, 340, 62), 36, Kit.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	u.label(panel, "Sélectionnez un objet ou faites-le glisser entre le sac et l’équipement.",
		Rect2(330, 18, 812, 50), 18, Kit.MUTED)
	u.button(panel, "Retour", Rect2(1164, 19, 156, 48), closed.emit)
	_build_bag(u.panel(panel, Rect2(24, 84, 414, 482), "inset"))
	_build_slots(u.panel(panel, Rect2(452, 84, 420, 482), "inset"))
	_build_stats(u.panel(panel, Rect2(886, 84, 434, 708), "inset"))
	_details = u.panel(panel, Rect2(24, 580, 848, 212), "inset")
	_scroll.set_deferred("scroll_vertical", offset)
	if preferred_slot in _slots:
		_slots[preferred_slot].pressed.emit()
	elif preferred_item in _bag_buttons:
		_bag_buttons[preferred_item].pressed.emit()
		_scroll.ensure_control_visible.call_deferred(_bag_buttons[preferred_item])
	elif not _bag_buttons.is_empty():
		_bag_buttons.values()[0].pressed.emit()
	elif not state.equipment.is_empty():
		_slots[state.equipment.keys()[0]].pressed.emit()
	else:
		u.label(_details, "Équipez le butin trouvé en explorant le donjon.",
			Rect2(20, 72, 808, 68), 20, Kit.MUTED, Kit.CENTER)


func _build_bag(panel: Panel) -> void:
	u.label(panel, "Sac", Rect2(18, 8, 178, 40), 24, Kit.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	var count: int = state.inventory.size()
	u.label(panel, "%d objet%s" % [count, "s" if count > 1 else ""],
		Rect2(202, 10, 192, 36), 18, Kit.MUTED, Kit.RIGHT)
	for i in FILTERS.size():
		var tab := u.button(panel, FILTERS[i], Rect2(12 + i * 132, 54, 126, 40),
			_set_filter.bind(i), "selected" if i == _filter else "ghost")
		tab.add_theme_font_size_override("font_size", u.font_size(17))
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	u.place(panel, _scroll, Rect2(12, 104, 390, 366))
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	_scroll.add_child(list)
	for target in [panel, _scroll, list]:
		target.set_drag_forwarding(Callable(), _can_drop.bind(""), _drop.bind(""))

	# Conserver l'index réel du premier exemplaire malgré le filtre et les piles.
	var stacks := {}
	for index in state.inventory.size():
		var id: String = state.inventory[index]
		if not stacks.has(id):
			stacks[id] = {"index": index, "quantity": 0}
		stacks[id].quantity += 1
	for id in stacks:
		var data := Items.item(id)
		if (_filter == 1 and data.type == "Treasure") or (_filter == 2 and data.type != "Treasure"):
			continue
		var button := u.button(list, "", Rect2(), Callable(), "ghost")
		button.custom_minimum_size.y = 56
		_bag_buttons[id] = button
		_row(button, id, stacks[id].index, "", data.type, Items.TYPES[data.type], 366)
		if stacks[id].quantity > 1:
			u.label(button, "×%d" % stacks[id].quantity, Rect2(272, 4, 84, 22), 16, Kit.GOLD, Kit.RIGHT)
	if _bag_buttons.is_empty():
		var message := "Votre sac est vide.\nVainquez des ennemis pour trouver du butin." if count == 0 else "Aucun objet dans cette catégorie."
		u.paragraph(panel, message, Rect2(38, 210, 338, 126), 20, Kit.MUTED, Kit.CENTER)


func _set_filter(index: int) -> void:
	_filter = index
	_scroll.scroll_vertical = 0
	_refresh()


func _build_slots(panel: Panel) -> void:
	u.label(panel, "Équipement", Rect2(18, 8, 374, 40), 24, Kit.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	var y := 55
	for slot in Items.SLOTS:
		var id: String = state.equipment.get(slot, "")
		var button := u.button(panel, "", Rect2(12, y, 396, 62), Callable(), "ghost")
		_slots[slot] = button
		_row(button, id, -1, slot, SLOT_TYPES[slot], Items.SLOTS[slot], 396)
		y += 69


func _row(button: Button, id: String, index: int, slot: String, type: String, subtitle: String, width: int) -> void:
	var empty := id.is_empty()
	var tint: Color = Kit.MUTED if empty else COLORS[type]
	var glyph := GearGlyph.new()
	glyph.kind = type
	glyph.modulate = tint
	glyph.mouse_filter = MOUSE_FILTER_IGNORE
	u.place(button, glyph, Rect2(14, 14, 30, 30))
	u.label(button, subtitle, Rect2(56, 4, width - 72, 22), 16, tint)
	var text := "Emplacement libre" if empty else str(Items.item(id).name)
	u.label(button, text, Rect2(56, 24, width - 66, 30), 19, Kit.MUTED if empty else Kit.IVORY)
	button.tooltip_text = "Déposez un objet ici" if empty else Items.tooltip(id)
	button.pressed.connect(_select.bind(button, id, index, slot))
	button.set_drag_forwarding(_drag.bind(button, id, index, slot), _can_drop.bind(slot), _drop.bind(slot))


func _select(button: Button, id: String, index: int, slot: String) -> void:
	if is_instance_valid(_selected):
		u.style_button(_selected, "ghost")
	_selected = button
	u.style_button(button, "selected")
	u.clear(_details)
	if id.is_empty():
		u.label(_details, Items.SLOTS[slot], Rect2(20, 16, 808, 44), 24, Kit.GOLD)
		u.paragraph(_details, "Déposez un objet compatible ici ou sélectionnez-le dans votre sac pour l’équiper.",
			Rect2(20, 64, 808, 100), 20, Kit.MUTED)
		return
	var data := Items.item(id)
	u.label(_details, data.name, Rect2(20, 9, 580, 42), 24, Kit.GOLD)
	u.label(_details, "Valeur %d" % data.value, Rect2(604, 9, 224, 42), 18, Kit.MUTED, Kit.RIGHT)
	var effects: String = data.description
	if data.type == "Weapon":
		effects = "Dégâts %s en main principale  ·  %s" % [Items.DAMAGE[data.damage_type], effects]
	u.paragraph(_details, effects, Rect2(20, 51, 808, 92), 18, Kit.IVORY).vertical_alignment = VERTICAL_ALIGNMENT_TOP
	if not slot.is_empty():
		u.button(_details, "Retirer", Rect2(20, 150, 210, 46), _remove.bind(slot))
	elif data.type == "Treasure":
		u.label(_details, "Ce trésor compte déjà dans le score.", Rect2(20, 150, 808, 46), 18, Kit.SEA)
	else:
		var positions := Items.slots_for(id)
		for i in positions.size():
			var target: String = positions[i]
			var label: String = "Équiper" if positions.size() == 1 else "Équiper  ·  " + Items.SLOTS[target]
			var action := u.button(_details, label, Rect2(20 + i * 410, 150, 398, 46),
				_equip.bind(index, target), "primary" if i == 0 else "normal")
			if target in state.equipment:
				action.tooltip_text = "Remplace " + Items.item(state.equipment[target]).name


func _equip(index: int, slot: String) -> void:
	if Items.equip(state, index, slot):
		_refresh(slot)
		changed.emit()


func _remove(slot: String) -> void:
	if Items.unequip(state, slot):
		_filter = 0
		_refresh("", state.inventory.back())
		changed.emit()


func _drag(_point: Vector2, button: Button, id: String, index: int, slot: String) -> Variant:
	if Items.slots_for(id).is_empty():
		return null
	var preview := Panel.new()
	preview.theme = u.theme
	preview.size = Vector2(372, 52)
	u.label(preview, Items.item(id).name, Rect2(12, 4, 348, 44), 18, Kit.GOLD, Kit.CENTER)
	button.set_drag_preview(preview)
	return {"id": id, "index": index, "slot": slot}


func _can_drop(_point: Vector2, data: Variant, target: String) -> bool:
	if not data is Dictionary or not data.has_all(["id", "index", "slot"]):
		return false
	if target.is_empty():
		return not data.slot.is_empty()
	return data.slot.is_empty() and (target in Items.slots_for(data.id) or u.access.get("EasyDragDrop", false))


func _drop(_point: Vector2, data: Variant, target: String) -> void:
	if target.is_empty():
		_remove(data.slot)
	else:
		_equip(data.index, target if target in Items.slots_for(data.id) else "")


func _build_stats(panel: Panel) -> void:
	var hero: Dictionary = adventure.stats()
	u.label(panel, hero.name, Rect2(18, 8, 398, 42), 24, Kit.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	var identity := "%s  ·  %s" % [Kit.CLASS_NAMES[hero.kind], Kit.TRAITS[hero.personality]]
	u.label(panel, identity, Rect2(18, 49, 252, 28), 17, Kit.MUTED)
	u.label(panel, "Score %d" % state.score, Rect2(270, 49, 146, 28), 17, Kit.GOLD, Kit.RIGHT)
	u.color_rect(panel, Rect2(18, 88, 398, 7), Color("36242a"))
	u.color_rect(panel, Rect2(18, 88, 398.0 * hero.hp / hero.max_hp, 7), Kit.RED)
	var minimum := maxi(0, hero.damage_min)
	var maximum := maxi(minimum, hero.damage_max)
	var rows := {
		"Points de vie": "%d / %d" % [hero.hp, hero.max_hp],
		"Régénération": "%d PV  ·  %s" % [maxi(0, hero.regen_value), _rate(hero.regen_chance)],
		"Vol de vie": _rate(hero.life_drain),
		"Dégâts": "%d – %d  ·  %s" % [minimum, maximum, Items.DAMAGE[hero.damage_type]],
		"Précision": _rate(hero.accuracy),
		"Coup critique": _rate(hero.crit_chance),
		"Étourdissement": _rate(hero.stun),
		"Agilité": _rate(hero.agility),
		"Vitesse": _rate(hero.speed),
		"Esquive": _rate(hero.dodge),
		"Absorption": "%d" % hero.soak,
	}
	var y := 104
	for key in rows:
		u.label(panel, key, Rect2(18, y, 180, 32), 18, Kit.MUTED)
		u.label(panel, rows[key], Rect2(176, y, 240, 32), 18, Kit.IVORY, Kit.RIGHT)
		y += 34
	u.color_rect(panel, Rect2(18, 490, 398, 1), Color("665035"))
	u.label(panel, "Dégâts reçus", Rect2(18, 500, 398, 36), 21, Kit.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	var i := 0
	for kind in Items.DAMAGE:
		var amount := roundi((maxf(0.0, hero.modifiers.get(kind, 1.0)) - 1.0) * 100)
		var color := Kit.SEA if amount < 0 else (Kit.RED if amount > 0 else Kit.MUTED)
		var value := "%+d %%" % amount if amount != 0 else "0 %"
		var x := 18 + (i % 2) * 208
		y = 542 + floori(i / 2.0) * 37
		u.label(panel, Items.DAMAGE[kind].capitalize(), Rect2(x, y, 128, 34), 16, Kit.IVORY)
		u.label(panel, value, Rect2(x + 124, y, 66, 34), 16, color, Kit.RIGHT)
		i += 1


static func _rate(value: float) -> String:
	return "%d %%" % roundi(value * 100)


class GearGlyph extends Control:
	var kind: String

	func _draw() -> void:
		match kind:
			"Weapon":
				_outline([Vector2(9, 18), Vector2(23, 4), Vector2(28, 2), Vector2(26, 7), Vector2(12, 21)])
				_outline([Vector2(5, 14), Vector2(16, 25)])
				_outline([Vector2(11, 19), Vector2(3, 27)])
			"Armor":
				_outline([Vector2(15, 2), Vector2(26, 6), Vector2(24, 20), Vector2(15, 28),
					Vector2(6, 20), Vector2(4, 6), Vector2(15, 2), Vector2(15, 22)])
			"Apparel":
				_outline([Vector2(10, 4), Vector2(15, 9), Vector2(20, 4), Vector2(28, 10),
					Vector2(24, 15), Vector2(21, 13), Vector2(21, 26), Vector2(9, 26),
					Vector2(9, 13), Vector2(6, 15), Vector2(2, 10), Vector2(10, 4)])
			"Artifact":
				draw_arc(Vector2(15, 17), 10, -1.08, 4.22, 32, Color.WHITE, 2, true)
				_outline([Vector2(15, 1), Vector2(20, 7), Vector2(15, 13), Vector2(10, 7), Vector2(15, 1)])
			"Treasure":
				_outline([Vector2(2, 12), Vector2(8, 5), Vector2(22, 5), Vector2(28, 12),
					Vector2(15, 27), Vector2(2, 12), Vector2(28, 12)])
				_outline([Vector2(9, 12), Vector2(15, 27), Vector2(21, 12)])

	func _outline(points: PackedVector2Array) -> void:
		draw_polyline(points, Color.WHITE, 1.8, true)
