extends Control

const Loader = preload("res://models/v3_loader.gd")
const Merchants = preload("res://core/merchant_catalog.gd")

var app
var u
var content: Control
var catalog: Dictionary
var shop := ""
var page := 0
var selected := ""
var purchasing := false


func setup(root) -> void:
	app = root
	u = app.u
	content = Control.new()
	add_child(content)
	_show_lobby()


func _show_lobby() -> void:
	shop = ""
	u.clear(content)
	u.label(content, "Blades & Sorcery · Lobby", Rect2(220, 95, 1000, 60), 32, u.GOLD, u.CENTER, true)
	u.label(content, "Choisissez une destination", Rect2(300, 165, 840, 40), 19, u.SEA, u.CENTER)
	var balance: Label = u.label(content, "%d or" % app.store.gold(), Rect2(1100, 35, 250, 45), 21, u.GOLD, u.RIGHT)
	balance.name = "Balance"
	var destinations := [
		{"id": "Blacksmith", "name": "Forgeron", "description": "Armes, armures et matériaux."},
		{"id": "BlackMarket", "name": "Marché noir", "description": "Vêtements, artefacts et matériaux."},
		{"id": "Merchant", "name": "Marchand", "description": "Ressources et réserves."},
		{"id": "Tavern", "name": "Auberge", "description": "Choisir un donjon et rechercher un groupe."},
	]
	for i in destinations.size():
		var destination: Dictionary = destinations[i]
		var x := 260 + (i % 2) * 470
		var y := 230 + int(i / 2) * 220
		var card: Panel = u.panel(content, Rect2(x, y, 440, 190))
		u.label(card, destination.description, Rect2(25, 82, 390, 40), 16, u.MUTED, u.CENTER)
		var action := _open_shop.bind(destination.id)
		if destination.id == "Tavern":
			action = func(): app.navigate("adventure", "start_menu")
		var button: Button = u.button(card, destination.name, Rect2(35, 20, 370, 55), action, "primary")
		button.name = destination.id
	u.button(content, "Retour", Rect2(1180, 835, 180, 45), back, "ghost")


func _open_shop(vendor: String) -> void:
	catalog = Loader.load_catalog()
	if catalog.is_empty():
		app.message("Catalogue indisponible", "Impossible de charger le catalogue des objets.")
		return
	shop = vendor
	page = 0
	selected = ""
	_show_shop()


func _show_shop() -> void:
	u.clear(content)
	var title: String = {"Blacksmith": "Forgeron", "BlackMarket": "Marché noir", "Merchant": "Marchand"}[shop]
	u.label(content, title, Rect2(100, 50, 900, 60), 32, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	u.label(content, "%d or" % app.store.gold(), Rect2(1050, 50, 280, 50), 22, u.GOLD, u.RIGHT)
	var items := Merchants.items_for(catalog, shop)
	var start := page * 8
	for index in range(start, mini(start + 8, items.size())):
		var item: Dictionary = items[index]
		var id: String = item.attributes.id
		var price := Merchants.cost(item)
		var text := "%s  ·  %s or" % [id, str(price.get("gold", "?"))]
		u.button(content, text, Rect2(110, 135 + (index - start) * 68, 560, 56),
			_select_item.bind(id), "selected" if selected == id else "normal")
	if page > 0:
		u.button(content, "Précédent", Rect2(110, 695, 220, 50), _change_page.bind(-1))
	if start + 8 < items.size():
		u.button(content, "Suivant", Rect2(450, 695, 220, 50), _change_page.bind(1))
	if not selected.is_empty():
		_show_item(catalog.items[selected])
	u.paragraph(content, "Les ressources achetées seront utilisables quand la fabrication sera disponible. Équipements, améliorations et consommables ne sont pas encore disponibles.",
		Rect2(110, 760, 1100, 55), 16, u.MUTED)
	u.button(content, "Lobby", Rect2(1180, 835, 180, 45), back, "ghost")


func _show_item(item: Dictionary) -> void:
	var panel: Panel = u.panel(content, Rect2(720, 135, 600, 570))
	var id: String = item.attributes.id
	var price := Merchants.cost(item)
	u.label(panel, id, Rect2(25, 20, 550, 45), 23, u.GOLD)
	var lines := ["Catégorie : " + str(item.attributes.type), "Prix : %s or" % str(price.get("gold", "?"))]
	for material in price.get("materials", {}):
		lines.append("%s × %d" % [material, price.materials[material]])
	for effects in Loader.children(item, "Effects"):
		for effect in effects.children:
			lines.append("%s : %s" % [effect.tag, str(effect.value)])
	for modifiers in Loader.children(item, "Modifiers"):
		for modifier in modifiers.children:
			lines.append("%s : %s" % [modifier.attributes.damageType, str(modifier.attributes.value)])
	var inventory: Dictionary = app.store.merchant_inventory()
	if item.attributes.type == "Resource":
		lines.append("Possédés : %d" % int(inventory.get(id, 0)))
	u.paragraph(panel, "\n".join(lines), Rect2(25, 75, 550, 360), 17, u.IVORY)
	var button: Button = u.button(panel, "Acheter", Rect2(115, 475, 370, 55), _buy.bind(id), "primary")
	button.name = "Buy"
	if item.attributes.type != "Resource" or price.is_empty() or purchasing:
		button.disabled = true
		button.tooltip_text = "Les achats d'équipement seront activés lorsqu'il sera utilisable en combat."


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
	var error: String = await app.store.buy_resource(shop, id, transaction)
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
