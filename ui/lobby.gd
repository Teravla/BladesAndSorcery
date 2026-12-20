extends Control

const Loader = preload("res://models/v3_loader.gd")
const Merchants = preload("res://core/merchant_catalog.gd")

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
var page := 0
var selected := ""
var purchasing := false
var owned_only := false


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
	$Background.texture = lobby_view
	$Tint.color = lobby_tint
	shop_shade.hide()
	u.clear(content)
	u.label(content, "Blades & Sorcery · Lobby", Rect2(220, 95, 1000, 60), 32, u.GOLD, u.CENTER, true)
	u.label(content, "Choisissez une destination", Rect2(300, 165, 840, 40), 19, u.SEA, u.CENTER)
	var balance: Label = u.label(content, "%d or" % app.store.gold(), Rect2(1100, 35, 250, 45), 21, u.GOLD, u.RIGHT)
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
	var enter: Button = u.button(tavern, "Auberge", Rect2(22, 24, 356, 52),
		func(): app.navigate("adventure", "start_menu"), "primary")
	enter.name = "Tavern"
	u.label(tavern, "Choisir un donjon et rechercher un groupe.", Rect2(420, 20, 790, 60), 19, u.IVORY)
	u.button(content, "Retour", Rect2(1180, 835, 180, 45), back, "ghost")


func _open_shop(vendor: String) -> void:
	catalog = Loader.load_catalog()
	if catalog.is_empty():
		app.message("Catalogue indisponible", "Impossible de charger le catalogue des objets.")
		return
	owned_only = false
	shop = vendor
	$Background.texture = load(INTERIORS[vendor])
	$Tint.color = Color("060a1220")
	shop_shade.show()
	page = 0
	selected = ""
	_show_shop()


func _show_shop() -> void:
	u.clear(content)
	var title: String = {"Blacksmith": "Forgeron", "BlackMarket": "Marché noir", "Merchant": "Marchand"}[shop]
	u.label(content, title, Rect2(110, 40, 390, 64), 29, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	u.label(content, "%d or" % app.store.gold(), Rect2(1050, 50, 280, 50), 22, u.GOLD, u.RIGHT)
	var gear := Merchants.equipped(app.nakama.profile)
	var items := Merchants.items_for(catalog, shop)
	var inventory: Dictionary = app.store.merchant_inventory()
	u.button(content, "Tout afficher" if owned_only else "Mon équipement",
		Rect2(405, 48, 265, 48), _toggle_owned, "normal")
	if owned_only:
		items = items.filter(func(entry): return entry.attributes.type != "Resource" and inventory.get(entry.attributes.id, 0) > 0)
		if items.is_empty():
			u.label(content, "Aucun équipement acheté ici.", Rect2(110, 135, 560, 56), 18, u.MUTED)
	var start := page * 8
	for index in range(start, mini(start + 8, items.size())):
		var item: Dictionary = items[index]
		var id: String = item.attributes.id
		var price := Merchants.cost(item)
		var text := "%s  ·  %s or" % [id, str(price.get("gold", "?"))]
		if gear.values().has(id):
			text += "  ·  Équipé"
		u.button(content, text, Rect2(110, 135 + (index - start) * 68, 560, 56),
			_select_item.bind(id), "selected" if selected == id else "normal")
	if page > 0:
		u.button(content, "Précédent", Rect2(110, 695, 220, 50), _change_page.bind(-1))
	if start + 8 < items.size():
		u.button(content, "Suivant", Rect2(450, 695, 220, 50), _change_page.bind(1))
	if not selected.is_empty():
		_show_item(catalog.items[selected])
	var summary := "Arme : %s     ·     Armure : %s     ·     Tenue : %s" % [
		gear.get("Weapon", "aucune"), gear.get("Armor", "aucune"), gear.get("Apparel", "aucune")]
	var artifacts := PackedStringArray()
	for slot in Merchants.ARTIFACT_SLOTS:
		if gear.has(slot):
			artifacts.append(gear[slot])
	summary += "\nArtefacts : " + ("aucun" if artifacts.is_empty() else "  ·  ".join(artifacts))
	u.paragraph(content, summary, Rect2(110, 760, 1240, 68), 16, u.MUTED)
	u.button(content, "Lobby", Rect2(1180, 835, 180, 45), back, "ghost")


func _toggle_owned() -> void:
	if not purchasing:
		owned_only = not owned_only
		_change_page(-page)


func _show_item(item: Dictionary) -> void:
	var panel: Panel = u.panel(content, Rect2(720, 135, 600, 570))
	var id: String = item.attributes.id
	var price := Merchants.cost(item)
	u.label(panel, id, Rect2(25, 20, 420, 45), 23, u.GOLD)
	var close: Button = u.button(panel, "Fermer", Rect2(455, 20, 125, 45), _select_item.bind(""), "ghost")
	close.name = "CloseItem"
	close.disabled = purchasing
	var kind: String = item.attributes.type
	var inventory: Dictionary = app.store.merchant_inventory()
	var owned := int(inventory.get(id, 0))
	var gear := kind in Merchants.GEAR_TYPES
	var equipped := Merchants.equipped(app.nakama.profile)
	var lines := PackedStringArray()
	if kind == "Artifact":
		var slot: Variant = equipped.find_key(id)
		if slot != null:
			lines.append("Équipé en position %s" % str(slot).right(1))
		lines.append("Le guerrier, le voleur et l’alchimiste utilisent les deux premiers artefacts. Les autres héros en utilisent trois.")
	elif gear:
		var current: String = equipped.get(kind, "")
		lines.append("Équipé : " + ("aucun" if current.is_empty() else current))
		if kind == "Weapon":
			lines.append("Type de dégâts : " + str(item.attributes.damageType))
	elif kind == "Resource":
		lines.append("Possédés : %d" % owned)
	if not gear or owned == 0:
		lines.append("Prix : %s or" % str(price.get("gold", "?")))
		for material in price.get("materials", {}):
			lines.append("%s : %d / %d" % [material, inventory.get(material, 0), price.materials[material]])
	for effects in Loader.children(item, "Effects"):
		for effect in effects.children:
			if effect.tag in ["DamageMin", "DamageMax", "Soak", "MaxHP", "RegenValue"]:
				lines.append("%s : %+d" % [effect.tag, effect.value])
			else:
				lines.append("%s : %+d %%" % [effect.tag, roundi(effect.value * 100)])
	var resistances := PackedStringArray()
	for modifiers in Loader.children(item, "Modifiers"):
		for modifier in modifiers.children:
			resistances.append("%s %+d %%" % [modifier.attributes.damageType, roundi(modifier.attributes.value * 100)])
	if not resistances.is_empty():
		lines.append("Dégâts reçus : " + ", ".join(resistances))
	u.paragraph(panel, "\n".join(lines), Rect2(25, 70, 550, 335), 16, u.IVORY)

	var pending: Dictionary = app.store.merchant_pending
	var retry: bool = pending.get("item") == id
	var reason := ""
	var caption := "Acheter"
	var action := _buy.bind(id)
	var equipping := gear and owned > 0 and not retry
	if equipping:
		var wear := not equipped.values().has(id)
		if wear and kind == "Artifact" and equipped.has("Artifact3"):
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
	var button: Button = u.button(panel, caption, Rect2(115, 475, 370, 55), action, "primary")
	button.name = "Equip" if equipping else "Buy"
	button.disabled = purchasing or not reason.is_empty()
	button.tooltip_text = reason
	u.paragraph(panel, reason, Rect2(25, 410, 550, 60), 16, u.GOLD)


func _equip(id: String, wear: bool) -> void:
	if purchasing:
		return
	purchasing = true
	_show_shop()
	var error: String = await app.store.set_equipped(id, wear)
	purchasing = false
	if is_inside_tree():
		_show_shop()
		if not error.is_empty():
			app.message("Équipement impossible", error)


func _select_item(id: String) -> void:
	if not purchasing:
		selected = id
		_show_shop()


func _change_page(delta: int) -> void:
	if not purchasing:
		page += delta
		selected = ""
		_show_shop()


func _buy(id: String) -> void:
	if purchasing:
		return
	purchasing = true
	_show_shop()
	var pending: Dictionary = app.store.merchant_pending
	var transaction := str(pending.id) if not pending.is_empty() and pending.item == id \
		else Crypto.new().generate_random_bytes(16).hex_encode()
	var error: String = await app.store.buy_item(shop, id, transaction)
	purchasing = false
	if not is_inside_tree():
		return
	_show_shop()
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
