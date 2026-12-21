extends Control
## Panneau de l'aventure. Les clics et le glisser-déposer empruntent
## les mêmes opérations, qui valident les emplacements dans Items.

signal changed
signal closed

const Items = preload("res://core/items.gd")
const Kit = preload("res://ui/kit.gd")
const SLOT_TYPES := {
	"MainWeapon": "Weapon", "SideWeapon": "Weapon", "Armor": "Armor",
	"Apparel": "Apparel", "Artifact1": "Artifact", "Artifact2": "Artifact", "Artifact3": "Artifact",
}
const FILTERS := ["Tout", "À équiper", "Trésors"]
const SORTS := ["Type puis rareté", "Rareté", "Nom", "Type puis nom"]
const GOOD := Color("65e27d")
const COLORS := {
	"Weapon": Kit.GOLD, "Apparel": Color("a1bde8"), "Armor": Kit.SEA,
	"Artifact": Color("d6abea"), "Treasure": Color("efab68"),
}

var u: Kit
var state: Dictionary
var _filter := 1
var _sort := 0
var _options: Dictionary
var _scroll: ScrollContainer
var _details: Panel
var _comparison: Panel
var _selected: Button
var _slots := {}
var _slot_names := {}
var _bag_buttons := {}
var _stats_panel: Panel
var _refreshing := false
var _drag_source := ""
var _preview_source := ""
var _preview_target := ""
var _gold_balance := Callable()
var _sell_item := Callable()
var _command := Callable()
var _group: Dictionary
var _shared := false
var _header: Label
var _deferred_refresh := false
var _notice := ""
var _notice_error := false


func setup(kit: Kit, game, options: Dictionary = {}, preferred_item := "", economy: Dictionary = {}) -> void:
	u = kit
	state = game.state
	_gold_balance = economy.get("balance", Callable())
	_command = economy.get("command", Callable())
	if _command.is_valid():
		_group = game.state
		_shared = true
	_sell_item = economy.get("sell", Callable())
	_options = options
	_filter = 1
	_sort = clampi(int(_options.get("sort", 0)), 0, SORTS.size() - 1)
	var preferred_slot := ""
	if not preferred_item.is_empty():
		var preferred_bag: Array = state.shared if _command.is_valid() else state.inventory
		if preferred_item in preferred_bag:
			var treasure: bool = Items.item(preferred_item).type == "Treasure"
			if (_filter == 1 and treasure) or (_filter == 2 and not treasure):
				_filter = 0
				_options["filter"] = _filter
		else:
			for slot in state.equipment:
				if state.equipment[slot] == preferred_item:
					preferred_slot = slot
					break
	size = Vector2(1440, 900)
	_refresh(preferred_slot, preferred_item)


func sync_group(snapshot: Dictionary) -> void:
	var refresh: bool = _group.inventory_revision != snapshot.inventory_revision \
			or _group.shared_revision != snapshot.shared_revision or _group.phase != snapshot.phase \
			or _group.hero.hp != snapshot.hero.hp or _group.loot.size() != snapshot.loot.size() \
			or _group.common_gold != snapshot.common_gold
	_group = snapshot
	if not refresh:
		return
	if get_viewport().gui_is_dragging():
		_deferred_refresh = true
	else:
		_refresh()


func notice(text: String) -> void:
	if is_instance_valid(_header):
		_header.text = text
		_header.add_theme_color_override("font_color", Kit.RED)


func _editable() -> bool:
	return state.phase == "cleared" and state.loot.is_empty() and state.hero.hp > 0


func _refresh(preferred_slot := "", preferred_item := "") -> void:
	var offset := _scroll.scroll_vertical if is_instance_valid(_scroll) else 0
	if _command.is_valid():
		state = _group.duplicate()
		if _shared:
			state.inventory = _group.shared
	_deferred_refresh = false
	_refreshing = true
	_drag_source = ""
	_preview_source = ""
	_preview_target = ""
	_selected = null
	_slots.clear()
	_slot_names.clear()
	_bag_buttons.clear()
	u.clear(self)
	var panel := u.panel(self, Rect2(48, 42, 1344, 816))
	u.label(panel, "Inventaire", Rect2(28, 12, 340, 62), 36, Kit.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	var header := "Cliquez pour voir les actions ; glissez un objet pour le déplacer."
	var header_error := _notice_error
	if _gold_balance.is_valid():
		var balance: int = _gold_balance.call()
		if balance < 0:
			header = "Portefeuille indisponible : vérifiez les données du profil."
			header_error = true
		else:
			header = "Portefeuille : %d pièces d’or  ·  Vente en salle sécurisée" % balance
			if not _notice.is_empty():
				header = "Or : %d  ·  %s" % [balance, _notice]
	if _command.is_valid():
		header = "Cagnotte du groupe : %d or · Glissez un objet pour l’équiper." % _group.common_gold
		if not _editable():
			header = "Cagnotte du groupe : %d or · Équipement modifiable en salle sécurisée." % _group.common_gold
	_header = u.label(panel, header,
		Rect2(330, 18, 812, 50), 18, Kit.RED if header_error else Kit.MUTED)
	u.button(panel, "Retour", Rect2(1164, 19, 156, 48), closed.emit)
	_build_bag(u.panel(panel, Rect2(24, 84, 414, 482), "inset"))
	_build_slots(u.panel(panel, Rect2(452, 84, 420, 482), "inset"))
	_stats_panel = u.panel(panel, Rect2(886, 84, 434, 708), "inset")
	_build_stats(_stats_panel, state)
	_details = u.panel(panel, Rect2(24, 580, 848, 212), "inset")
	_comparison = u.panel(self, Rect2())
	_comparison.mouse_filter = MOUSE_FILTER_IGNORE
	_comparison.hide()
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
	_refreshing = false


func _build_bag(panel: Panel) -> void:
	var count: int = state.inventory.size()
	u.label(panel, "Sac commun" if _command.is_valid() else "Sac", Rect2(18, 8, 220, 40), 24, Kit.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	u.label(panel, "%d objet%s" % [count, "s" if count > 1 else ""],
		Rect2(238, 10, 156, 36), 18, Kit.MUTED, Kit.RIGHT)
	for i in FILTERS.size():
		var tab := u.button(panel, FILTERS[i], Rect2(12 + i * 132, 54, 126, 40),
			_set_filter.bind(i), "selected" if i == _filter else "ghost")
		tab.add_theme_font_size_override("font_size", u.font_size(17))
	var sort := OptionButton.new()
	for caption in SORTS:
		sort.add_item(caption)
	sort.select(_sort)
	sort.tooltip_text = "La rareté est estimée à partir de la valeur de l’objet."
	sort.item_selected.connect(_set_sort)
	u.place(panel, sort, Rect2(12, 102, 390, 40))
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	u.place(panel, _scroll, Rect2(12, 150, 390, 320))
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_right", 12)
	_scroll.add_child(margin)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	margin.add_child(list)
	for target in [panel, _scroll, margin, list]:
		target.set_drag_forwarding(Callable(), _can_drop.bind(""), _drop.bind(""))

	# Conserver l'index réel du premier exemplaire malgré le filtre et les piles.
	var stacks := {}
	for index in state.inventory.size():
		var id: String = state.inventory[index]
		if not stacks.has(id):
			stacks[id] = {"index": index, "quantity": 0}
		stacks[id].quantity += 1
	var ids: Array = stacks.keys()
	ids.sort_custom(_less_item)
	for id in ids:
		var data := Items.item(id)
		if (_filter == 1 and data.type == "Treasure") or (_filter == 2 and data.type != "Treasure"):
			continue
		var button := u.button(list, "", Rect2(), Callable(), "ghost")
		button.custom_minimum_size.y = 56
		_bag_buttons[id] = button
		_row(button, id, stacks[id].index, "", data.type, "%s · valeur %d" % [Items.TYPES[data.type], data.value], 350)
		if stacks[id].quantity > 1:
			u.label(button, "×%d" % stacks[id].quantity, Rect2(256, 4, 84, 22), 16, Kit.GOLD, Kit.RIGHT)
	if _bag_buttons.is_empty():
		var message := "Votre sac est vide.\nVainquez des ennemis pour trouver du butin." if count == 0 else "Aucun objet dans cette catégorie."
		u.paragraph(panel, message, Rect2(38, 240, 338, 126), 20, Kit.MUTED, Kit.CENTER)


func _less_item(left: String, right: String) -> bool:
	var a := Items.item(left)
	var b := Items.item(right)
	if _sort in [0, 3]:
		var type_order := str(Items.TYPES[a.type]).naturalnocasecmp_to(Items.TYPES[b.type])
		if type_order != 0:
			return type_order < 0
	if _sort in [0, 1] and a.value != b.value:
		return a.value > b.value
	var name_order := str(a.name).naturalnocasecmp_to(b.name)
	return left < right if name_order == 0 else name_order < 0


func _set_filter(index: int) -> void:
	_filter = index
	_options["filter"] = index
	_scroll.scroll_vertical = 0
	_refresh()


func _set_sort(index: int) -> void:
	_sort = index
	_options["sort"] = index
	_scroll.scroll_vertical = 0
	_refresh()


func _build_slots(panel: Panel) -> void:
	u.label(panel, "Équipement", Rect2(18, 8, 374, 40), 24, Kit.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	var y := 55
	for slot in Items.class_slots(state.hero.kind):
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
	var name_label := u.label(button, text, Rect2(56, 24, width - 66, 30), 19, Kit.MUTED if empty else Kit.IVORY)
	if not slot.is_empty():
		_slot_names[slot] = name_label
	button.tooltip_text = "Déposez un objet ici" if empty else (Items.tooltip(id) if not slot.is_empty() else "")
	button.pressed.connect(_select.bind(button, id, index, slot))
	button.set_drag_forwarding(_drag.bind(button, id, index, slot), _can_drop.bind(slot), _drop.bind(slot))
	if slot.is_empty() and not empty:
		button.mouse_entered.connect(_show_comparison.bind(id))
		button.mouse_exited.connect(_hide_comparison)
		button.focus_entered.connect(_show_comparison.bind(id))
		button.focus_exited.connect(_hide_comparison)


func _select(button: Button, id: String, index: int, slot: String) -> void:
	if is_instance_valid(_selected):
		u.style_button(_selected, "ghost")
	_selected = button
	u.style_button(button, "selected")
	if not _refreshing:
		if not slot.is_empty() and not id.is_empty():
			_preview_equipment(slot)
		else:
			_clear_preview()
	u.clear(_details)
	if id.is_empty():
		u.label(_details, Items.SLOTS[slot], Rect2(20, 16, 808, 44), 24, Kit.GOLD)
		u.paragraph(_details, "Déposez un objet compatible ici ou sélectionnez-le dans votre sac pour l’équiper.",
			Rect2(20, 64, 808, 100), 20, Kit.MUTED)
		return
	var data := Items.item(id)
	var can_sell: bool = (_sell_item.is_valid() or _command.is_valid()) and _gold_balance.is_valid() and _gold_balance.call() >= 0 \
			and slot.is_empty() and state.phase == "cleared"
	u.label(_details, data.name, Rect2(20, 9, 410 if _command.is_valid() and slot.is_empty() else 580, 42), 24, Kit.GOLD)
	u.label(_details, "Valeur %d" % data.value, Rect2(435 if _command.is_valid() and slot.is_empty() else 604, 9, 175, 42), 18, Kit.MUTED, Kit.RIGHT)
	var effects: String = data.description
	if data.type == "Weapon":
		effects = "Dégâts %s en main principale  ·  %s" % [Items.DAMAGE[data.damage_type], effects]
	u.paragraph(_details, effects, Rect2(20, 51, 808, 92), 18, Kit.IVORY).vertical_alignment = VERTICAL_ALIGNMENT_TOP
	if _command.is_valid() and not _editable():
		u.label(_details, "Équipement modifiable après le partage par les héros en vie.", Rect2(20, 150, 808, 46), 17, Kit.MUTED)
		return
	if not slot.is_empty():
		var targets := []
		for target in Items.slots_for(id, state.hero.kind):
			if Items.can_swap(state, slot, target):
				targets.append(target)
		var action_width := 808.0 / (targets.size() + 1)
		u.button(_details, "Retirer", Rect2(20, 150, action_width - 8, 46), _remove.bind(slot))
		for i in targets.size():
			var target: String = targets[i]
			var caption: String = "Échanger · " + Items.SLOTS[target] if state.equipment.has(target) else "Déplacer · " + Items.SLOTS[target]
			u.button(_details, caption, Rect2(20 + (i + 1) * action_width, 150, action_width - 8, 46), _swap.bind(slot, target))
	elif data.type == "Treasure":
		u.label(_details, "Ce trésor compte déjà dans le score.", Rect2(20, 150, 480 if can_sell else 808, 46), 18, Kit.SEA)
		if can_sell:
			u.button(_details, "Vendre · %d or" % data.value, Rect2(510, 150, 318, 46), _sell.bind(index))
	else:
		var positions := Items.slots_for(id, state.hero.kind)
		var action_width := 808.0 / (positions.size() + int(can_sell))
		for i in positions.size():
			var target: String = positions[i]
			var label: String = "Équiper" if positions.size() == 1 else "Équiper  ·  " + Items.SLOTS[target]
			var action := u.button(_details, label, Rect2(20 + i * action_width, 150, action_width - 8, 46),
				_equip.bind(index, target), "primary" if i == 0 else "normal")
			if target in state.equipment:
				action.tooltip_text = "Remplace " + Items.item(state.equipment[target]).name
		if can_sell:
			u.button(_details, "Vendre · %d or" % data.value,
				Rect2(20 + positions.size() * action_width, 150, action_width - 8, 46), _sell.bind(index))


func _sell(index: int) -> void:
	if _command.is_valid():
		_command.call({"type": "sell", "index": index})
		return
	if not _sell_item.is_valid():
		return
	var result: Dictionary = _sell_item.call(index)
	_notice = str(result.get("message", "Vente impossible."))
	_notice_error = not result.get("ok", false)
	_refresh()


func _equip(index: int, slot: String) -> void:
	if _command.is_valid():
		_command.call({"type": "equip_shared" if _shared else "equip", "index": index, "slot": slot})
		return
	if Items.equip(state, index, slot):
		_refresh(slot)
		changed.emit()


func _remove(slot: String) -> void:
	if _command.is_valid():
		_command.call({"type": "unequip_shared" if _shared else "unequip", "slot": slot})
		return
	if Items.unequip(state, slot):
		_refresh("", state.inventory.back())
		changed.emit()


func _swap(source: String, target: String) -> void:
	if _command.is_valid():
		_command.call({"type": "swap", "slot": source, "target": target})
		return
	if Items.swap(state, source, target):
		_refresh(target)
		changed.emit()


func _drag(_point: Vector2, button: Button, id: String, index: int, slot: String) -> Variant:
	if _command.is_valid() and not _editable():
		return null
	if id.is_empty() or (not _command.is_valid() and Items.slots_for(id, state.hero.kind).is_empty()):
		return null
	if not slot.is_empty():
		if is_instance_valid(_selected) and _selected != button:
			u.style_button(_selected, "ghost")
		_selected = button
		_drag_source = slot
		_preview_equipment(slot)
	elif not _preview_source.is_empty():
		_clear_preview()
	var preview := Panel.new()
	preview.theme = u.theme
	preview.size = Vector2(372, 52)
	u.label(preview, Items.item(id).name, Rect2(12, 4, 348, 44), 18, Kit.GOLD, Kit.CENTER)
	button.set_drag_preview(preview)
	var data := {"id": id, "index": index, "slot": slot}
	if _command.is_valid():
		data.shared = _shared
		data.revision = state.inventory_revision
		data.common_revision = state.shared_revision
	return data


func _current(data: Dictionary) -> bool:
	if not _command.is_valid():
		return true
	if not _editable() or data.get("shared") != _shared or data.get("revision") != _group.inventory_revision:
		return false
	if _shared and data.get("common_revision") != _group.shared_revision:
		return false
	if data.slot != "":
		return _group.equipment.get(data.slot) == data.id
	return data.index >= 0 and data.index < state.inventory.size() and state.inventory[data.index] == data.id


func _can_drop(_point: Vector2, data: Variant, target: String) -> bool:
	if not data is Dictionary or not data.has_all(["id", "index", "slot"]) \
			or not data.id is String or not data.index is int or not data.slot is String:
		return false
	if not _current(data):
		return false
	if target.is_empty():
		if not _drag_source.is_empty() and _drag_source == data.slot:
			_preview_equipment(data.slot)
		return not data.slot.is_empty()
	if not data.slot.is_empty():
		var allowed: bool = state.equipment.get(data.slot) == data.id and Items.can_swap(state, data.slot, target)
		if not _drag_source.is_empty() and _drag_source == data.slot:
			_preview_equipment(data.slot, target if allowed else "")
		return allowed
	return data.slot.is_empty() and (target in Items.slots_for(data.id, state.hero.kind) or \
		(u.access.get("EasyDragDrop", false) and target in Items.class_slots(state.hero.kind)))


func _drop(_point: Vector2, data: Variant, target: String) -> void:
	if not _can_drop(_point, data, target):
		return
	if target.is_empty():
		_remove(data.slot)
	elif not data.slot.is_empty():
		_swap(data.slot, target)
	else:
		_equip(data.index, target if target in Items.slots_for(data.id, state.hero.kind) else "")


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END and _deferred_refresh:
		_refresh.call_deferred()
	if what == NOTIFICATION_DRAG_END and not _drag_source.is_empty():
		_drag_source = ""
		_clear_preview()


func _process(_delta: float) -> void:
	if _drag_source.is_empty():
		return
	var target := ""
	for slot in _slots:
		if _slots[slot].get_global_rect().has_point(get_global_mouse_position()) and Items.can_swap(state, _drag_source, slot):
			target = slot
			break
	_preview_equipment(_drag_source, target)


func _preview_equipment(source: String, target := "") -> void:
	if source == _preview_source and target == _preview_target:
		return
	var draft := state.duplicate(true)
	var valid := Items.unequip(draft, source) if target.is_empty() else Items.swap(draft, source, target)
	if not valid:
		return
	_preview_source = source
	_preview_target = target
	_render_equipment(draft, source)


func _clear_preview() -> void:
	_preview_source = ""
	_preview_target = ""
	_render_equipment(state)


func _render_equipment(display: Dictionary, source := "") -> void:
	for slot in _slots:
		var id: String = display.equipment.get(slot, "")
		if slot == source and id.is_empty():
			_slot_names[slot].text = "Retrait prévu · " + Items.item(state.equipment[slot]).name
		else:
			_slot_names[slot].text = Items.item(id).name if not id.is_empty() else "Emplacement libre"
		_slot_names[slot].tooltip_text = "Aperçu uniquement : confirmez avec Retirer ou déposez l’objet." if slot == source else ""
		var highlighted: bool = _slots[slot] == _selected or (not source.is_empty() and Items.can_swap(state, source, slot))
		u.style_button(_slots[slot], "selected" if highlighted else "ghost")
	u.clear(_stats_panel)
	_build_stats(_stats_panel, display, not source.is_empty())


func _show_comparison(id: String) -> void:
	u.clear(_comparison)
	var candidate := Items.item(id)
	var columns := [{"title": "Dans le sac", "item": candidate}]
	for slot in Items.slots_for(id, state.hero.kind):
		var equipped: String = state.equipment.get(slot, "")
		columns.append({"title": Items.SLOTS[slot], "item": Items.item(equipped) if not equipped.is_empty() else {}})
	var rows := []
	for key in Items.LABELS:
		if columns.any(func(column): return not is_zero_approx(float(column.item.get("effects", {}).get(key, 0)))):
			rows.append({"key": key, "modifier": false, "label": Items.LABELS[key].capitalize()})
	for kind in Items.DAMAGE:
		if columns.any(func(column): return not is_zero_approx(float(column.item.get("modifiers", {}).get(kind, 0)))):
			rows.append({"key": kind, "modifier": true, "label": "Dégâts %s reçus" % Items.DAMAGE[kind]})
	var weapon: bool = candidate.type == "Weapon"
	var treasure: bool = candidate.type == "Treasure"
	var height := 130 + maxi(1, rows.size() + int(weapon) + int(treasure)) * 24
	var column_start := 180.0
	var column_width := 686.0 / columns.size()
	_comparison.position = Vector2(492, 100)
	_comparison.size = Vector2(880, height)
	for i in columns.size():
		var background := u.panel(_comparison, Rect2(column_start + i * column_width - 5, 35, column_width - 3, height - 42), "inset")
		background.mouse_filter = MOUSE_FILTER_IGNORE
		background.add_theme_stylebox_override("panel", u.box(
			Color("37301e") if i == 0 else Color("152e30"),
			Kit.GOLD if i == 0 else Kit.SEA, 2, 0, 3))
	u.label(_comparison, "Comparaison  ·  Δ si l’objet du sac remplace l’objet équipé",
		Rect2(14, 6, 852, 29), 16, Kit.GOLD)
	for i in columns.size():
		var column: Dictionary = columns[i]
		var data: Dictionary = column.item
		var x := column_start + i * column_width
		var title_text: String = column.title
		if not data.is_empty():
			title_text += " · val. %d" % data.value
		u.label(_comparison, title_text, Rect2(x, 38, column_width - 5, 26), 16, Kit.MUTED)
		var name: String = data.get("name", "Emplacement libre")
		var title := u.paragraph(_comparison, name, Rect2(x, 64, column_width - 5, 52), 17, Kit.GOLD)
		title.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	u.label(_comparison, "Bonus / effets", Rect2(14, 92, 160, 29), 16, Kit.MUTED)
	var y := 122
	if weapon:
		u.label(_comparison, Items.STAT_SYMBOLS.damage + " Dégâts principaux", Rect2(14, y, 160, 24), 15, Kit.IVORY)
		for i in columns.size():
			var data: Dictionary = columns[i].item
			var damage: String = Items.DAMAGE.get(data.get("damage_type", ""), "—")
			u.label(_comparison, damage, Rect2(column_start + i * column_width, y, column_width - 5, 24), 15, Kit.IVORY)
		y += 24
	if treasure:
		u.label(_comparison, "Points à la collecte", Rect2(14, y, 198, 24), 15, Kit.IVORY)
		u.label(_comparison, "+%d" % candidate.value, Rect2(column_start, y, column_width - 5, 24), 15, GOOD)
		y += 24
	for row in rows:
		var symbol: String = Items.STAT_SYMBOLS.resistance if row.modifier else Items.STAT_SYMBOLS[row.key]
		u.label(_comparison, symbol + " " + row.label, Rect2(14, y, 160, 24), 15, Kit.IVORY)
		var section := "modifiers" if row.modifier else "effects"
		var value: float = candidate.get(section, {}).get(row.key, 0)
		u.label(_comparison, _bonus_text(value, row.key, row.modifier),
			Rect2(column_start, y, column_width - 5, 24), 15, _bonus_color(value, row.modifier))
		for i in range(1, columns.size()):
			var data: Dictionary = columns[i].item
			var old: float = data.get(section, {}).get(row.key, 0)
			var delta := value - old
			var x := column_start + i * column_width
			u.label(_comparison, _bonus_text(old, row.key, row.modifier), Rect2(x, y, 48, 24), 15, Kit.IVORY)
			u.label(_comparison, "Δ " + _bonus_text(delta, row.key, row.modifier),
				Rect2(x + 50, y, column_width - 55, 24), 15, _bonus_color(delta, row.modifier))
		y += 24
	if rows.is_empty() and not weapon and not treasure:
		u.label(_comparison, "Aucun bonus", Rect2(14, y, 400, 24), 15, Kit.MUTED)
	for child in _comparison.find_children("*", "Control", true, false):
		child.mouse_filter = MOUSE_FILTER_IGNORE
	_comparison.show()


func _hide_comparison() -> void:
	if is_instance_valid(_comparison):
		_comparison.hide()


static func _bonus_text(value: float, key: String, modifier: bool) -> String:
	if is_zero_approx(value):
		return "0"
	if not modifier and key in Items.FLAT_STATS:
		return "%+d" % roundi(value)
	return Items.percent_text(value) + " %"


static func _bonus_color(value: float, modifier: bool) -> Color:
	var benefit := -value if modifier else value
	return Kit.MUTED if is_zero_approx(benefit) else (GOOD if benefit > 0 else Kit.RED)


func _build_stats(panel: Panel, display: Dictionary, preview := false) -> void:
	var hero := Items.stats(display)
	u.label(panel, hero.name, Rect2(18, 8, 398, 42), 24, Kit.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	var identity := "%s  ·  %s" % [Kit.CLASS_NAMES[hero.kind], Kit.TRAITS[hero.personality]]
	u.label(panel, identity, Rect2(18, 49, 252, 28), 17, Kit.MUTED)
	u.label(panel, "APERÇU" if preview else "Score %d" % state.score, Rect2(270, 49, 146, 28), 17, Kit.GOLD, Kit.RIGHT)
	u.color_rect(panel, Rect2(18, 88, 398, 7), Color("36242a"))
	u.color_rect(panel, Rect2(18, 88, 398.0 * hero.hp / hero.max_hp, 7), Kit.RED)
	var rows := Kit.stat_rows(hero)
	var y := 104
	for row in rows:
		if row.key == "resistance":
			continue
		u.label(panel, Items.STAT_SYMBOLS[row.key] + " " + row.label, Rect2(18, y, 180, 32), 18, Kit.MUTED)
		u.label(panel, row.value, Rect2(176, y, 240, 32), 18, Kit.IVORY, Kit.RIGHT)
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
		u.label(panel, Items.STAT_SYMBOLS.resistance + " " + Items.DAMAGE[kind].capitalize(), Rect2(x, y, 128, 34), 16, Kit.IVORY)
		u.label(panel, value, Rect2(x + 124, y, 66, 34), 16, color, Kit.RIGHT)
		i += 1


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
