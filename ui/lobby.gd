extends Control

const Loader = preload("res://models/v3_loader.gd")
const Merchants = preload("res://core/merchant_catalog.gd")

const Battle = preload("res://ui/v3_battle.gd")
const SHOP_GAP := 12.0
const SHOP_MARGIN := 52.0
const KINDS := {"Weapon": "Arme", "Armor": "Armure", "Artifact": "Artefact", "Apparel": "Tenue",
	"Resource": "Ressource", "Unknown": "Objet inconnu"}
const SLOTS := {"Weapon": "Arme", "Armor": "Armure", "Apparel": "Tenue",
	"Artifact1": "Artefact I", "Artifact2": "Artefact II", "Artifact3": "Artefact III"}
const STATS := {"DamageMin": "Dégâts minimum", "DamageMax": "Dégâts maximum", "Soak": "Protection",
	"MaxHP": "PV maximum", "RegenChance": "Régénération (chance)", "RegenValue": "PV régénérés",
	"Speed": "Vitesse", "CritChance": "Coup critique", "Accuracy": "Précision", "Stun": "Étourdissement",
	"Dodge": "Esquive", "LifeDrain": "Vol de vie"}
const DAMAGE := {"Blunt": "Contondants", "Cut": "Tranchants", "Standard": "Standard",
	"Magical": "Magiques", "Toxic": "Toxiques", "Dark": "Ténèbres", "Light": "Lumière"}

const PORTRAITS := {
	"Blacksmith": "res://assets/merchants/forge.png",
	"BlackMarket": "res://assets/merchants/market.png",
	"Merchant": "res://assets/merchants/merchant.png",
}

const INTERIORS := {
	"Blacksmith": "res://assets/merchants/forge_interior.png",
	"BlackMarket": "res://assets/merchants/market_interior.png",
	"Merchant": "res://assets/merchants/merchant_interior.png",
}

@onready var lobby_view: Texture2D = $Background.texture
@onready var lobby_tint: Color = $Tint.color
var shop_shade: TextureRect
var app
var u
var content: Control
var catalog: Dictionary
var shop := ""
var rows := {}
var balance: Label
var detail: Panel
var hero := "ADVENTURER"
var selected := ""
var purchasing := false
var shop_filter := ""
var shop_sort := 0
var shop_search := ""
var acquired_only := false
var stats_collapsed := false
var shop_list: VBoxContainer
var shop_count: Label
var filter_picker: OptionButton
var search_input: LineEdit
var stats_panel: Panel
var equipment_slots := {}
var drag_item := ""
var drag_hero := ""
var drag_session
var preview_slot := ""
var drag_source_slot := ""
var shop_scroll: ScrollContainer
var item_history: Array[Dictionary] = []


func setup(root) -> void:
	app = root
	u = app.u
	shop_shade = u.shade($Tint, Rect2(), [
		Color("060a12ee"), Color("060a1277"), Color.TRANSPARENT,
		Color.TRANSPARENT, Color.TRANSPARENT, Color("060a1240"), Color("060a12ef"), Color("060a12ff")
	], true)
	shop_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content = Control.new()
	add_child(content)
	_show_lobby()


func _portrait(parent: Control, vendor: String, rect: Rect2) -> TextureRect:
	var portrait: TextureRect = u.picture(parent, PORTRAITS[vendor], rect)
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return portrait


func _show_lobby() -> void:
	shop = ""
	rows.clear()
	$Background.texture = lobby_view
	$Tint.color = lobby_tint
	shop_shade.hide()
	u.clear(content)
	u.label(content, "Blades & Sorcery · Lobby", Rect2(220, 95, 1000, 60), 32, u.GOLD, u.CENTER, true)
	u.label(content, "Choisissez une destination", Rect2(300, 165, 840, 40), 19, u.SEA, u.CENTER)
	balance = u.label(content, "%d or" % app.store.gold(), Rect2(1100, 35, 250, 45), 21, u.GOLD, u.RIGHT)
	balance.name = "Balance"
	var destinations := [
		{"id": "Blacksmith", "name": "Forgeron", "description": "Armes, armures, tenue et matériaux."},
		{"id": "BlackMarket", "name": "Marché noir", "description": "Vêtements, artefacts et matériaux."},
		{"id": "Merchant", "name": "Marchand", "description": "Ressources et tenue de moine."},
	]
	for i in destinations.size():
		var destination: Dictionary = destinations[i]
		var card: Panel = u.panel(content, Rect2(95 + i * 425, 222, 400, 440))
		var portrait: TextureRect = _portrait(card, destination.id, Rect2(55, 16, 290, 290))
		portrait.name = "Portrait" + destination.id
		portrait.mouse_filter = Control.MOUSE_FILTER_STOP
		portrait.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		portrait.gui_input.connect(func(event: InputEvent):
			if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
				_open_shop(destination.id)
		)
		var button: Button = u.button(card, destination.name, Rect2(22, 319, 356, 52),
			_open_shop.bind(destination.id), "primary")
		button.name = destination.id
		u.paragraph(card, destination.description, Rect2(14, 376, 372, 56), 16, u.MUTED, u.CENTER)
	var tavern: Panel = u.panel(content, Rect2(95, 690, 1250, 100))
	var enter: Button = u.button(tavern, "Auberge", Rect2(22, 24, 235, 52),
		func(): app.navigate("adventure", "start_menu"), "primary")
	enter.name = "Tavern"
	u.button(tavern, "Profil", Rect2(270, 24, 200, 52), _open_shop.bind("Profile"), "multiplayer").name = "OpenProfile"
	u.label(tavern, "Préparez votre héros ou partez en expédition.", Rect2(500, 20, 700, 60), 19, u.IVORY)
	u.button(content, "Retour", Rect2(1180, 835, 180, 45), back, "ghost")


func _open_shop(vendor: String, item_id := "", keep_history := false) -> void:
	if not keep_history:
		item_history.clear()
	catalog = Loader.load_catalog()
	if catalog.is_empty():
		app.message("Catalogue indisponible", "Impossible de charger le catalogue des objets.")
		return
	if vendor == "Profile":
		for root in catalog.item_models.values():
			for item in Loader.children(root, "RetiredItem"):
				catalog.items[item.attributes.id] = item
		for id in app.store.merchant_inventory():
			if not catalog.items.has(id):
				catalog.items[id] = {"tag": "Unknown", "attributes": {"id": id, "type": "Unknown", "value": 0}, "children": []}
	shop = vendor
	$Background.texture = lobby_view if vendor == "Profile" else load(INTERIORS[vendor])
	$Tint.color = Color("102b35a0") if vendor == "Profile" else Color("060a1220")
	shop_shade.show()
	selected = item_id
	shop_filter = ""
	shop_sort = 0
	shop_search = ""
	acquired_only = false
	stats_collapsed = false
	_show_shop()


func _show_shop() -> void:
	u.clear(content)
	var right := size.x - SHOP_MARGIN
	var stats_width := 58.0 if stats_collapsed and shop != "Profile" else 280.0
	var width := (right - SHOP_MARGIN - SHOP_GAP * 2 - stats_width) / 2.0
	var title: String = {"Blacksmith": "Forgeron", "BlackMarket": "Marché noir", "Merchant": "Marchand", "Profile": "Profil · Inventaire"}[shop]
	u.label(content, title, Rect2(SHOP_MARGIN, 26, width, 60), 32, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	balance = u.label(content, "", Rect2(right - 318, 29, 318, 52), 24, u.GOLD, u.RIGHT)
	var left: Panel = u.panel(content, Rect2(SHOP_MARGIN, 104, width, 692))
	if shop == "Profile":
		left.add_theme_stylebox_override("panel", u.box(Color("10242aee"), u.SEA, 1))
	u.label(left, "Vos objets" if shop == "Profile" else "En vente", Rect2(22, 10, 185, 46), 21, u.IVORY)
	shop_count = u.label(left, "", Rect2(width - 130, 10, 108, 46), 15, u.MUTED, u.RIGHT)
	if shop != "Profile":
		var acquired := CheckBox.new()
		acquired.name = "AcquiredFilter"
		acquired.text = "Acquis"
		acquired.button_pressed = acquired_only
		acquired.toggled.connect(func(enabled):
			acquired_only = enabled
			_populate_shop_list())
		u.place(left, acquired, Rect2(width - 250, 10, 115, 46))
	var search := LineEdit.new()
	search_input = search
	search.name = "ShopSearch"
	search.placeholder_text = "Rechercher un objet…"
	search.clear_button_enabled = true
	search.text = shop_search
	search.text_changed.connect(func(text):
		shop_search = text.strip_edges()
		_populate_shop_list())
	u.place(left, search, Rect2(12, 59, width - 24, 42))
	var filter := OptionButton.new()
	filter_picker = filter
	filter.name = "ShopFilter"
	filter.add_item("Tous les types")
	filter.set_item_metadata(0, "")
	for kind in KINDS:
		if kind == "Unknown":
			continue
		filter.add_item(KINDS[kind])
		filter.set_item_metadata(filter.item_count - 1, kind)
	filter.item_selected.connect(func(index):
		shop_filter = filter.get_item_metadata(index)
		_populate_shop_list())
	for index in filter.item_count:
		if filter.get_item_metadata(index) == shop_filter:
			filter.select(index)
			break
	u.place(left, filter, Rect2(12, 124, (width - 30) / 2, 42))
	var sort := OptionButton.new()
	sort.name = "ShopSort"
	for caption in ["Nom A–Z", "Nom Z–A", "Type", "Valeur croissante", "Valeur décroissante"]:
		sort.add_item(caption)
	sort.select(shop_sort)
	sort.item_selected.connect(func(index):
		shop_sort = index
		_populate_shop_list())
	u.place(left, sort, Rect2(18 + (width - 30) / 2, 124, (width - 30) / 2, 42))
	var scroll := ScrollContainer.new()
	shop_scroll = scroll
	scroll.name = "ShopList"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	u.place(left, scroll, Rect2(12, 177, width - 24, 497))
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_right", 12)
	scroll.add_child(margin)
	shop_list = VBoxContainer.new()
	shop_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shop_list.add_theme_constant_override("separation", 6)
	margin.add_child(shop_list)
	for target in [scroll, margin, shop_list]:
		target.set_drag_forwarding(Callable(), _can_unequip_drop, _unequip_drop)
	detail = u.panel(content, Rect2(left.get_rect().end.x + SHOP_GAP, left.position.y, width, left.size.y))
	if shop == "Profile":
		detail.add_theme_stylebox_override("panel", u.box(Color("10242aee"), u.SEA, 1))
	stats_panel = u.panel(content, Rect2(detail.get_rect().end.x + SHOP_GAP, left.position.y, stats_width, left.size.y))
	stats_panel.name = "StatsPanel"
	if shop != "Profile":
		var toggle: Button = u.button(stats_panel, "‹" if not stats_collapsed else "›",
			Rect2(stats_width - 48, 10, 38, 40), _toggle_stats, "ghost")
		toggle.name = "ToggleStats"
		toggle.tooltip_text = "Développer les statistiques" if stats_collapsed else "Réduire les statistiques"
	u.button(content, "Retour au lobby", Rect2(right - 240, 820, 240, 52), back, "normal").name = "ShopBack"
	var pending: Dictionary = app.store.merchant_pending
	if pending.get("type") == "sell":
		var retry: Button = u.button(content, "Réessayer la vente", Rect2(SHOP_MARGIN, 820, 280, 52), _retry_sale, "primary")
		retry.name = "RetrySale"
		retry.disabled = purchasing
	_populate_shop_list()


func _toggle_stats() -> void:
	if purchasing or not drag_item.is_empty():
		return
	stats_collapsed = not stats_collapsed
	_show_shop()


func _populate_shop_list() -> void:
	u.clear(shop_list)
	rows.clear()
	var inventory: Dictionary = app.store.merchant_inventory()
	var items: Array = catalog.items.values() if shop == "Profile" else Merchants.items_for(catalog, shop)
	items = items.filter(func(item):
		var id: String = item.attributes.id
		return (shop != "Profile" or int(inventory.get(id, 0)) > 0) \
			and (not acquired_only or int(inventory.get(id, 0)) > 0) \
			and (shop_filter.is_empty() or item.attributes.type == shop_filter) \
			and (shop_search.is_empty() or id.to_lower().contains(shop_search.to_lower()) \
				or id.capitalize().to_lower().contains(shop_search.to_lower())))
	items.sort_custom(_shop_item_less)
	shop_count.text = "%d objets" % items.size()
	var width := detail.size.x
	for item in items:
		var id: String = item.attributes.id
		var kind: String = item.attributes.type
		var row: Button = u.button(shop_list, "", Rect2(), _select_item.bind(id))
		row.name = id
		row.custom_minimum_size.y = 70
		row.mouse_force_pass_scroll_events = true
		if int(inventory.get(id, 0)) > 0 and kind in Merchants.GEAR_TYPES and item.tag == "Item":
			row.set_drag_forwarding(_drag.bind(row, id), _can_unequip_drop, _unequip_drop)
		else:
			row.set_drag_forwarding(Callable(), _can_unequip_drop, _unequip_drop)
		if shop != "Profile" and kind in Merchants.GEAR_TYPES and item.tag == "Item":
			row.gui_input.connect(_sale_input.bind(id))
		var name_label: Label = u.label(row, id.capitalize(), Rect2(16, 5, width - 191, 32), 18, u.IVORY)
		u.label(row, KINDS[kind], Rect2(16, 36, width - 191, 27), 14, u.MUTED)
		var status: Label = u.label(row, "", Rect2(width - 177, 9, 118, 52), 16, u.GOLD, u.RIGHT)
		rows[id] = {"button": row, "title": name_label, "status": status, "price": Merchants.cost(item).get("gold", 0)}
		row.tooltip_text = _item_tooltip(item)
		if shop != "Profile" and kind in Merchants.GEAR_TYPES and int(inventory.get(id, 0)) > 0:
			row.tooltip_text += "\nClic droit : vendre"
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 22
	shop_list.add_child(spacer)
	_refresh_shop()


func _shop_item_less(a: Dictionary, b: Dictionary) -> bool:
	if shop_sort == 2:
		var type_order := str(KINDS[a.attributes.type]).naturalnocasecmp_to(KINDS[b.attributes.type])
		if type_order != 0:
			return type_order < 0
	elif shop_sort in [3, 4]:
		var left := int(a.attributes.value)
		var right := int(b.attributes.value)
		if left != right:
			return left < right if shop_sort == 3 else left > right
	var order := str(a.attributes.id).capitalize().naturalnocasecmp_to(str(b.attributes.id).capitalize())
	return order > 0 if shop_sort == 1 else order < 0


func _item_tooltip(item: Dictionary) -> String:
	var attributes: Dictionary = item.attributes
	if item.get("tag") == "Unknown":
		return "%s\nObjet absent du catalogue." % str(attributes.id).capitalize()
	var lines := PackedStringArray([str(attributes.id).capitalize(),
		"%s · Valeur %d" % [KINDS[attributes.type], int(attributes.value)]])
	if attributes.type == "Weapon":
		lines.append("Dégâts : " + str(DAMAGE.get(attributes.damageType, attributes.damageType)))
	for effects in Loader.children(item, "Effects"):
		for effect in effects.children:
			var absolute: bool = effect.tag in ["DamageMin", "DamageMax", "Soak", "MaxHP", "RegenValue"]
			var value := "%+d" % effect.value if absolute else "%+d %%" % roundi(effect.value * 100)
			lines.append("%s : %s" % [STATS.get(effect.tag, effect.tag), value])
	for modifiers in Loader.children(item, "Modifiers"):
		for modifier in modifiers.children:
			var damage: String = modifier.attributes.damageType
			lines.append("Dégâts reçus · %s : %+d %%" % [
				DAMAGE.get(damage, damage), roundi(float(modifier.attributes.value) * 100)])
	return "\n".join(lines)


func _refresh_shop() -> void:
	var profile: Dictionary = app.nakama.profile
	hero = profile.get("selectedHero", "ADVENTURER")
	var gear := Merchants.equipped(profile, hero)
	var inventory: Dictionary = app.store.merchant_inventory()
	balance.text = "%d or" % app.store.gold()
	for id in rows:
		var row: Dictionary = rows[id]
		var worn := gear.values().has(id)
		var owned: bool = inventory.get(id, 0) > 0 and catalog.items[id].attributes.type in Merchants.GEAR_TYPES
		row.button.disabled = purchasing
		u.style_button(row.button, "selected" if selected == id else "normal")
		row.title.add_theme_color_override("font_color", u.GOLD if selected == id else u.IVORY)
		row.status.text = ("Équipé" if worn else "× %d" % int(inventory.get(id, 0))) if shop == "Profile" \
			else (("Équipé" if worn else "Acquis") if owned else "%d or" % row.price)
		row.status.add_theme_color_override("font_color", u.SEA if owned else u.GOLD)
	u.clear(detail)
	equipment_slots.clear()
	_hero_selector(profile)
	if selected.is_empty():
		_show_equipment(gear)
	else:
		_show_item(catalog.items[selected], gear, inventory)
	_show_stats(gear)


func _hero_selector(profile: Dictionary) -> void:
	var art: String = Battle.HERO_ART[hero]
	var portrait: TextureRect = u.picture(detail, "res://assets/characters/%s.png" % art, Rect2(19, 12, 84, 84))
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	u.label(detail, "HÉROS", Rect2(115, 11, 315, 26), 14, u.MUTED)
	var picker := OptionButton.new()
	picker.name = "ShopHero"
	picker.clip_text = true
	picker.fit_to_longest_item = false
	u.place(detail, picker, Rect2(115, 41, detail.size.x - 140, 46))
	var unlocked: Dictionary = profile.get("heroes", {"ADVENTURER": true})
	for id in Battle.HERO_NAMES:
		if unlocked.get(id, false):
			picker.add_item(Battle.HERO_NAMES[id])
			picker.set_item_metadata(picker.item_count - 1, id)
			if id == hero:
				picker.select(picker.item_count - 1)
	picker.disabled = purchasing or not app.store.merchant_pending.is_empty()
	picker.item_selected.connect(func(index): _choose_hero(picker.get_item_metadata(index)))
	u.color_rect(detail, Rect2(22, 105, detail.size.x - 44, 1), Color("524739"))


func _choose_hero(id: String) -> void:
	if purchasing or hero == id:
		return
	purchasing = true
	_refresh_shop()
	var error: String = await app.store.select_shop_hero(id)
	purchasing = false
	if is_inside_tree():
		_refresh_shop()
		if not error.is_empty():
			app.message("Sélection impossible", error)


func _artifact_limit() -> int:
	return 3 if catalog.heroes[hero].model.attributes.equipmentProfile in ["FLEXIBLE", "SINGLE_WEAPON"] else 2


func _starting_weapon() -> String:
	for initial in Loader.children(catalog.heroes[hero].model, "StartingEquipment"):
		for entry in Loader.children(initial, "Item"):
			return str(entry.attributes.ref)
	return ""


func _equipment_item(id: String) -> Dictionary:
	if catalog.items.has(id):
		return catalog.items[id]
	for initial in Loader.children(catalog.heroes[hero].model, "StartingEquipment"):
		for entry in Loader.children(initial, "Item"):
			if entry.attributes.ref == id and entry.attributes.has("value"):
				return {"attributes": {"id": id, "type": "Weapon", "value": entry.attributes.value,
					"damageType": catalog.heroes[hero].model.attributes.damageType}, "children": []}
	push_error("Objet d'équipement introuvable : " + id)
	return {}


func _show_equipment(gear: Dictionary) -> void:
	var heading: Label = u.label(detail, "Équipement", Rect2(23, 117, detail.size.x - 46, 44), 23, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	heading.name = "Equipment"
	var y := 174
	for slot in Merchants.EQUIPMENT_SLOTS:
		if slot == "Artifact3" and _artifact_limit() < 3:
			continue
		var id: String = gear.get(slot, "")
		var starter: bool = slot == "Weapon" and id.is_empty()
		var value := _starting_weapon() if starter else id
		var row: Button = u.button(detail, "", Rect2(20, y, detail.size.x - 40, 74), _filter_slot.bind(slot))
		row.name = slot
		row.set_drag_forwarding(_drag_equipped.bind(row, id, slot), _can_drop.bind(slot), _drop.bind(slot))
		equipment_slots[slot] = row
		if shop != "Profile" and not id.is_empty():
			row.gui_input.connect(_sale_input.bind(id))
		u.label(row, SLOTS[slot], Rect2(15, 5, 280, 26), 14, u.SEA)
		u.label(row, "Libre" if value.is_empty() else value.capitalize(), Rect2(15, 30, row.size.x - 141, 36),
			18, u.MUTED if value.is_empty() else u.IVORY)
		if not value.is_empty():
			var item := _equipment_item(value)
			if not item.is_empty():
				row.tooltip_text = _item_tooltip(item)
				if starter:
					row.tooltip_text += "\nArme de départ non vendable"
				elif shop != "Profile":
					row.tooltip_text += "\nClic droit : vendre"
				u.label(row, "Valeur %d" % int(item.attributes.value),
					Rect2(row.size.x - 136, 5, 121, 26), 15, u.GOLD, u.RIGHT)
			u.label(row, "De base" if starter else "Filtrer",
				Rect2(row.size.x - 136, 31, 121, 31), 15, u.MUTED, u.RIGHT)
		row.disabled = purchasing
		y += 83


func _filter_slot(slot: String) -> void:
	shop_filter = "Artifact" if slot.begins_with("Artifact") else slot
	selected = ""
	shop_search = ""
	search_input.text = ""
	for index in filter_picker.item_count:
		if filter_picker.get_item_metadata(index) == shop_filter:
			filter_picker.select(index)
			break
	_populate_shop_list()


func _show_stats(gear: Dictionary, preview := false) -> void:
	var old := stats_panel.get_node_or_null("StatsContent")
	if old != null:
		stats_panel.remove_child(old)
		old.queue_free()
	if stats_collapsed and shop != "Profile":
		return
	var body := Control.new()
	body.name = "StatsContent"
	body.mouse_filter = MOUSE_FILTER_IGNORE
	u.place(stats_panel, body, Rect2(Vector2.ZERO, stats_panel.size))
	var heading: Label = u.label(body, "Aperçu" if preview else "Statistiques", Rect2(14, 10, 190, 40),
		19, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	heading.name = "StatsHeading"
	var scroll := ScrollContainer.new()
	scroll.name = "StatsScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	u.place(body, scroll, Rect2(10, 58, stats_panel.size.x - 20, stats_panel.size.y - 72))
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 3)
	scroll.add_child(list)
	var computed := Merchants.hero_combat_stats(catalog, hero, gear)
	var current := Merchants.hero_combat_stats(catalog, hero, Merchants.equipped(app.nakama.profile, hero))
	var values: Dictionary = computed.stats
	for row in [
		["MaxHP", "PV"], ["DamageMin", "Dégâts min."], ["DamageMax", "Dégâts max."],
		["Accuracy", "Précision"], ["Speed", "Vitesse"], ["Soak", "Protection"],
		["Dodge", "Esquive"], ["CritChance", "Critique"], ["Stun", "Étourdissement"],
		["BaseStunResistance", "Rés. étourdissement"], ["RegenChance", "Régénération"],
		["RegenValue", "PV régénérés"], ["LifeDrain", "Vol de vie"],
	]:
		var key: String = row[0]
		if not values.has(key):
			continue
		var suffix := " %" if key in ["Accuracy", "Dodge", "CritChance", "Stun", "BaseStunResistance", "RegenChance", "LifeDrain"] else ""
		var number := roundi(float(values[key]) * 100.0) if key == "LifeDrain" else roundi(float(values[key]))
		var shown := str(number) + suffix
		if key == "Speed":
			shown = ("%0.2f" % float(values[key])).trim_suffix("0").trim_suffix("0").trim_suffix(".")
		var line := Control.new()
		line.custom_minimum_size.y = 31
		list.add_child(line)
		u.label(line, row[1], Rect2(2, 0, stats_panel.size.x - 115, 31), 14, u.IVORY)
		var color: Color = u.GOLD
		if preview and float(values[key]) != float(current.stats.get(key, 0)):
			color = Color("64d98a") if float(values[key]) > float(current.stats.get(key, 0)) else u.RED
		var value: Label = u.label(line, shown, Rect2(stats_panel.size.x - 109, 0, 76, 31),
			14, color, u.RIGHT)
		value.name = "Stat" + key
	var line := Control.new()
	line.custom_minimum_size.y = 35
	list.add_child(line)
	u.label(line, "Dégâts", Rect2(2, 0, stats_panel.size.x - 115, 31), 14, u.IVORY)
	u.label(line, str(DAMAGE.get(computed.damageType, computed.damageType)),
		Rect2(stats_panel.size.x - 109, 0, 76, 31), 13, u.GOLD, u.RIGHT)
	for kind in computed.modifiers:
		var resistance := roundi((float(computed.modifiers[kind]) - 1.0) * 100)
		var resistance_line := Control.new()
		resistance_line.custom_minimum_size.y = 31
		list.add_child(resistance_line)
		u.label(resistance_line, "Reçus · " + str(DAMAGE.get(kind, kind)),
			Rect2(2, 0, stats_panel.size.x - 115, 31), 13, u.IVORY)
		var color: Color = u.GOLD
		if preview and float(computed.modifiers[kind]) != float(current.modifiers.get(kind, 1.0)):
			color = Color("64d98a") if float(computed.modifiers[kind]) < float(current.modifiers.get(kind, 1.0)) else u.RED
		u.label(resistance_line, "%+d %%" % resistance,
			Rect2(stats_panel.size.x - 109, 0, 76, 31), 14, color, u.RIGHT)


func _drag(_point: Vector2, button: Button, id: String) -> Variant:
	if purchasing or not app.store.merchant_pending.is_empty() \
			or int(app.store.merchant_inventory().get(id, 0)) <= 0:
		return null
	drag_item = id
	drag_source_slot = ""
	drag_hero = hero
	drag_session = app.store.session
	preview_slot = ""
	selected = ""
	_refresh_shop()
	var preview := Panel.new()
	preview.theme = u.theme
	preview.size = Vector2(220, 46)
	u.label(preview, id.capitalize(), Rect2(8, 2, 204, 42), 16, u.GOLD, u.CENTER)
	button.set_drag_preview(preview)
	return {"item": id, "hero": drag_hero}


func _drag_equipped(_point: Vector2, button: Button, id: String, slot: String) -> Variant:
	if id.is_empty() or purchasing or not app.store.merchant_pending.is_empty():
		return null
	drag_item = id
	drag_source_slot = slot
	drag_hero = hero
	drag_session = app.store.session
	preview_slot = ""
	var preview := Panel.new()
	preview.theme = u.theme
	preview.size = Vector2(220, 46)
	u.label(preview, id.capitalize(), Rect2(8, 2, 204, 42), 16, u.GOLD, u.CENTER)
	button.set_drag_preview(preview)
	return {"item": id, "hero": drag_hero}


func _can_unequip_drop(_point: Vector2, data: Variant) -> bool:
	return not drag_source_slot.is_empty() and _can_drop(Vector2.ZERO, data, drag_source_slot)


func _unequip_drop(point: Vector2, data: Variant) -> void:
	if _can_unequip_drop(point, data):
		_commit_unequip.call_deferred(drag_item, drag_source_slot, drag_hero, drag_session)


func _commit_unequip(id: String, slot: String, expected_hero: String, expected_session) -> void:
	if app.store.session != expected_session or hero != expected_hero or \
			Merchants.equipped(app.nakama.profile, hero).get(slot) != id:
		app.message("Équipement impossible", "Le compte ou l’équipement a changé pendant le déplacement.")
		return
	_equip(id, false)


func _can_drop(_point: Vector2, data: Variant, slot: String) -> bool:
	if purchasing or not app.store.merchant_pending.is_empty() \
			or app.store.session != drag_session or not data is Dictionary \
			or data.get("item") != drag_item or data.get("hero") != hero or hero != drag_hero \
			or not catalog.items.has(drag_item) or int(app.store.merchant_inventory().get(drag_item, 0)) <= 0:
		return false
	var kind: String = catalog.items[drag_item].attributes.type
	return (slot == kind and kind in ["Weapon", "Armor", "Apparel"]) \
		or (kind == "Artifact" and slot in Merchants.ARTIFACT_SLOTS \
			and (slot != "Artifact3" or _artifact_limit() == 3))


func _drop(point: Vector2, data: Variant, slot: String) -> void:
	if _can_drop(point, data, slot):
		_commit_drop.call_deferred(str(data.item), slot, drag_hero, drag_session)


func _commit_drop(id: String, slot: String, expected_hero: String, expected_session) -> void:
	if shop.is_empty() or app.store.session != expected_session or hero != expected_hero \
			or app.nakama.profile.get("selectedHero", "ADVENTURER") != expected_hero:
		app.message("Équipement impossible", "Le compte ou le héros a changé pendant le déplacement.")
		return
	_equip(id, true, slot)


func _preview_drag(slot: String) -> void:
	if preview_slot == slot:
		return
	preview_slot = slot
	var gear := Merchants.equipped(app.nakama.profile, hero)
	var removing := slot == "Inventory"
	if removing:
		gear.erase(drag_source_slot)
	elif not slot.is_empty():
		for existing in gear.keys():
			if gear[existing] == drag_item:
				gear.erase(existing)
		gear[slot] = drag_item
	_show_stats(gear, not slot.is_empty())


func _input(event: InputEvent) -> void:
	if drag_item.is_empty() or not event is InputEventMouseMotion:
		return
	var target := ""
	var data := {"item": drag_item, "hero": drag_hero}
	var mouse: Vector2 = get_canvas_transform().affine_inverse() * event.position
	for slot in equipment_slots:
		var button: Button = equipment_slots[slot]
		if is_instance_valid(button) and button.get_global_rect().has_point(mouse) \
				and _can_drop(Vector2.ZERO, data, slot):
			target = slot
			break
	if target.is_empty() and not drag_source_slot.is_empty() and is_instance_valid(shop_scroll) \
			and shop_scroll.get_global_rect().has_point(mouse):
		target = "Inventory"
	_preview_drag(target)


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END and not drag_item.is_empty():
		drag_item = ""
		drag_hero = ""
		drag_session = null
		drag_source_slot = ""
		preview_slot = ""
		if is_instance_valid(stats_panel) and not shop.is_empty():
			_show_stats(Merchants.equipped(app.nakama.profile, hero))


func _detail_line(box: VBoxContainer, title: String, value: String, color: Color) -> void:
	var row := Control.new()
	row.custom_minimum_size.y = 33
	box.add_child(row)
	u.label(row, title, Rect2(3, 0, detail.size.x - 206, 33), 16, u.IVORY)
	u.label(row, value, Rect2(detail.size.x - 201, 0, 130, 33), 16, color, u.RIGHT)


func _detail_link(box: VBoxContainer, id: String, value: String, color: Color) -> void:
	var row: Button = u.button(box, "", Rect2(), _open_catalog_item.bind(id), "ghost")
	row.name = "Link" + id
	row.custom_minimum_size.y = 36
	row.disabled = purchasing
	row.tooltip_text = "Voir chez le marchand"
	u.label(row, id.capitalize() + "  ›", Rect2(3, 0, detail.size.x - 206, 36), 16, u.SEA)
	u.label(row, value, Rect2(detail.size.x - 201, 0, 130, 36), 16, color, u.RIGHT)


func _open_catalog_item(id: String) -> void:
	if purchasing or not catalog.items.has(id):
		return
	var vendor := Merchants.vendor_for(catalog.items[id])
	if vendor.is_empty():
		push_error("Marchand introuvable pour : " + id)
		app.message("Objet indisponible", "Aucun marchand ne propose cet objet.")
		return
	item_history.append({"shop": shop, "item": selected})
	if vendor != shop:
		_open_shop(vendor, id, true)
		return
	shop_filter = ""
	shop_search = ""
	acquired_only = false
	selected = id
	_show_shop()


func _close_item() -> void:
	if purchasing:
		return
	if item_history.is_empty():
		_select_item("")
		return
	var previous: Dictionary = item_history.pop_back()
	_open_shop(previous.shop, previous.item, true)


func _section(box: VBoxContainer, title: String) -> void:
	var label: Label = u.label(box, title, Rect2(), 15, u.GOLD)
	label.custom_minimum_size.y = 34
	var line := ColorRect.new()
	line.color = Color("473f35")
	line.custom_minimum_size.y = 1
	box.add_child(line)


func _show_item(item: Dictionary, equipped: Dictionary, inventory: Dictionary) -> void:
	var id: String = item.attributes.id
	var kind: String = item.attributes.type
	if item.tag == "Unknown":
		u.label(detail, "OBJET INCONNU", Rect2(24, 119, detail.size.x - 48, 30), 15, u.SEA)
		u.button(detail, "Fermer" if item_history.is_empty() else "Retour", Rect2(22, 609, (detail.size.x - 52) / 2, 59),
			_close_item, "ghost").name = "CloseItem"
		u.label(detail, id.capitalize(), Rect2(23, 155, detail.size.x - 46, 44), 23, u.IVORY)
		u.label(detail, "Quantité : %d · Objet absent du catalogue." % int(inventory.get(id, 0)),
			Rect2(23, 211, detail.size.x - 46, 58), 16, u.MUTED)
		return
	var price := Merchants.cost(item)
	var owned := int(inventory.get(id, 0))
	var gear := kind in Merchants.GEAR_TYPES
	var worn := equipped.values().has(id)
	var category: String = KINDS[kind]
	if kind == "Weapon":
		category += "   ·   " + str(DAMAGE.get(item.attributes.damageType, item.attributes.damageType))
	u.label(detail, category.to_upper(), Rect2(24, 119, detail.size.x - 48, 30), 15, u.SEA)
	var close_width := (detail.size.x - 52) / 2
	if kind == "Resource" and shop != "Profile":
		close_width = (detail.size.x - 68) / 4
	var close: Button = u.button(detail, "Fermer" if item_history.is_empty() else "Retour", Rect2(22, 609, close_width, 59), _close_item, "ghost")
	close.name = "CloseItem"
	close.disabled = purchasing
	u.label(detail, id.capitalize(), Rect2(23, 155, detail.size.x - 46, 44), 23, u.IVORY)
	var banner: Panel = u.panel(detail, Rect2(22, 211, detail.size.x - 44, 58), "inset")
	u.label(banner, "Possédé" if shop == "Profile" else ("Équipement" if gear and owned else "Prix"),
		Rect2(14, 4, 195, 50), 17, u.MUTED)
	var amount := ("Équipé" if worn else "× %d" % owned) if shop == "Profile" \
		else (("Équipé" if worn else "Acquis") if gear and owned else "%d or" % price.gold)
	u.label(banner, amount, Rect2(banner.size.x - 227, 4, 210, 50), 20,
		u.SEA if shop == "Profile" or gear and owned else (u.RED if app.store.gold() < price.gold else u.GOLD), u.RIGHT)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	u.place(detail, scroll, Rect2(23, 280, detail.size.x - 46, 241))
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 1)
	scroll.add_child(box)
	if not gear:
		_detail_line(box, "Dans le sac", str(owned), u.SEA)
		_section(box, "UTILISÉ POUR FABRIQUER")
		var recipes := {}
		for recipe in catalog.items.values():
			if recipe.tag != "Item":
				continue
			var costs: Dictionary = Merchants.cost(recipe).get("materials", {})
			if costs.has(id):
				recipes[recipe.attributes.id] = costs[id]
		recipes.sort()
		if recipes.is_empty():
			_detail_line(box, "Aucune recette connue", "", u.MUTED)
		for product in recipes:
			_detail_link(box, product, "× %d" % recipes[product], u.MUTED)
	if gear and not price.get("materials", {}).is_empty():
		_section(box, "MATÉRIAUX   ·   STOCK / REQUIS")
		for material in price.materials:
			var have := int(inventory.get(material, 0))
			var need := int(price.materials[material])
			_detail_link(box, material, "%d / %d" % [have, need], u.SEA if have >= need else u.RED)
	for effects in Loader.children(item, "Effects"):
		_section(box, "EFFETS")
		for effect in effects.children:
			var absolute: bool = effect.tag in ["DamageMin", "DamageMax", "Soak", "MaxHP", "RegenValue"]
			var value := "%+d" % effect.value if absolute else "%+d %%" % roundi(effect.value * 100)
			_detail_line(box, STATS.get(effect.tag, effect.tag), value, u.SEA if effect.value >= 0 else u.RED)
	for modifiers in Loader.children(item, "Modifiers"):
		_section(box, "DÉGÂTS REÇUS")
		for modifier in modifiers.children:
			var damage: String = modifier.attributes.damageType
			var value: float = modifier.attributes.value
			_detail_line(box, DAMAGE.get(damage, damage), "%+d %%" % roundi(value * 100), u.SEA if value <= 0 else u.RED)

	var pending: Dictionary = app.store.merchant_pending
	var retry: bool = pending.get("item") == id and pending.get("type", "buy") == "buy"
	if shop == "Profile" and item.tag == "RetiredItem":
		u.label(detail, "Objet retiré du catalogue : équipement indisponible.",
			Rect2(22, 535, detail.size.x - 44, 59), 16, u.MUTED, u.CENTER)
		return
	if shop == "Profile" and not pending.is_empty():
		u.label(detail, "Terminez l’achat en cours dans la boutique.", Rect2(22, 535, detail.size.x - 44, 59),
			16, u.MUTED, u.CENTER)
		return
	if shop == "Profile" and not gear:
		u.label(detail, "Ressource disponible dans votre inventaire.", Rect2(22, 535, detail.size.x - 44, 59),
			16, u.MUTED, u.CENTER)
		return
	if kind == "Resource":
		var quantities := [1, 5, 10]
		var gap := 8.0
		var button_width := close_width
		for i in quantities.size():
			var quantity: int = quantities[i]
			var matching_retry: bool = retry and int(pending.get("quantity", 1)) == quantity
			var scaled := {"gold": int(price.gold) * quantity, "materials": {}}
			for material in price.materials:
				scaled.materials[material] = int(price.materials[material]) * quantity
			var unavailable := Merchants.missing_cost(scaled, app.store.gold(), inventory)
			if not pending.is_empty():
				unavailable = "" if matching_retry else "Terminez l’achat en cours."
			var caption := ("Réessayer ×%d" if matching_retry else "Acheter ×%d") % quantity
			var buy: Button = u.button(detail, caption,
				Rect2(22 + (i + 1) * (button_width + gap), 609, button_width, 59), _buy.bind(id, quantity), "primary")
			buy.name = "Buy" if quantity == 1 else "Buy%d" % quantity
			buy.add_theme_font_size_override("font_size", u.font_size(14))
			buy.disabled = purchasing or not unavailable.is_empty()
			buy.tooltip_text = "%d or" % scaled.gold if unavailable.is_empty() else unavailable
		return
	var reason := ""
	var caption := "Acheter"
	var action := _buy.bind(id)
	var equipping := gear and owned > 0 and not retry
	if equipping:
		var wear := not worn
		if wear and kind == "Artifact":
			var full := true
			for index in range(1, _artifact_limit() + 1):
				if not equipped.has("Artifact%d" % index):
					full = false
					break
			if full:
				reason = "Retirez un artefact pour libérer un emplacement."
		caption = "Équiper" if wear else "Retirer"
		action = _equip.bind(id, wear)
	elif retry:
		caption = "Réessayer"
	else:
		if not price.get("materials", {}).is_empty():
			caption = "Fabriquer"
		reason = Merchants.missing_cost(price, app.store.gold(), inventory)
	if not pending.is_empty() and not retry:
		reason = "Terminez l’achat de %s." % pending.item
	var button: Button = u.button(detail, caption, Rect2(30 + close_width, 609, close_width, 59), action, "primary")
	button.name = "Equip" if equipping else "Buy"
	button.disabled = purchasing or not reason.is_empty()
	button.tooltip_text = reason
	if reason.is_empty() and equipping and not worn:
		var replaced := str(equipped.get(kind, _starting_weapon() if kind == "Weapon" else ""))
		if not replaced.is_empty():
			reason = "Remplace " + replaced.capitalize()
	elif not reason.is_empty() and pending.is_empty() and not equipping and not price.get("materials", {}).is_empty():
		reason = "Or ou matériaux insuffisants."
	u.paragraph(detail, reason, Rect2(22, 535, detail.size.x - 44, 70), 15, u.MUTED, u.CENTER)


func _equip(id: String, wear: bool, slot := "") -> void:
	if purchasing:
		return
	purchasing = true
	_refresh_shop()
	var error: String = await app.store.set_equipped(id, wear, hero, slot)
	purchasing = false
	if is_inside_tree():
		_refresh_shop()
		if not error.is_empty():
			app.message("Équipement impossible", error)


func _select_item(id: String) -> void:
	if not purchasing:
		item_history.clear()
		selected = "" if id == selected else id
		_refresh_shop()


func _sale_input(event: InputEvent, id: String) -> void:
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_RIGHT or not event.pressed \
			or purchasing or shop == "Profile" or int(app.store.merchant_inventory().get(id, 0)) <= 0:
		return
	var pending: Dictionary = app.store.merchant_pending
	if not pending.is_empty() and (pending.get("type") != "sell" or pending.item != id or pending.vendor != shop):
		app.message("Transaction en attente", "Terminez la transaction précédente avant de vendre.")
		return
	var value := int(catalog.items[id].attributes.value)
	app.message("Vendre l’objet", "Vendre %s pour %d or ? Il sera retiré de tous les héros." % [id.capitalize(), value],
		_sell.bind(id), "Vendre")


func _sell(id: String) -> void:
	if purchasing or shop == "Profile":
		return
	var pending: Dictionary = app.store.merchant_pending
	var transaction := str(pending.id) if pending.get("type") == "sell" and pending.get("item") == id \
		else Crypto.new().generate_random_bytes(16).hex_encode()
	purchasing = true
	_refresh_shop()
	var error: String = await app.store.sell_item(shop, id, transaction)
	purchasing = false
	if not is_inside_tree():
		return
	_show_shop()
	if not error.is_empty():
		app.message("Vente impossible", error)


func _retry_sale() -> void:
	var pending: Dictionary = app.store.merchant_pending
	if pending.get("type") != "sell" or purchasing:
		return
	purchasing = true
	_refresh_shop()
	var error: String = await app.store.sell_item(pending.vendor, pending.item, pending.id)
	purchasing = false
	if not is_inside_tree():
		return
	_show_shop()
	if not error.is_empty():
		app.message("Vente impossible", error)


func _buy(id: String, quantity := 1) -> void:
	if purchasing:
		return
	purchasing = true
	_refresh_shop()
	var pending: Dictionary = app.store.merchant_pending
	var transaction := str(pending.id) if not pending.is_empty() and pending.item == id \
		and int(pending.get("quantity", 1)) == quantity \
		else Crypto.new().generate_random_bytes(16).hex_encode()
	var error: String = await app.store.buy_item(shop, id, transaction, quantity)
	purchasing = false
	if not is_inside_tree():
		return
	_refresh_shop()
	if not error.is_empty():
		app.message("Achat impossible", error)


func set_background_bounds(bounds: Rect2) -> void:
	$Tint.position = bounds.position
	$Tint.size = bounds.size


func back() -> void:
	if purchasing:
		return
	if not shop.is_empty():
		_show_lobby()
	else:
		app.home()
