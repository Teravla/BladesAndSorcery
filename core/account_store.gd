extends "res://core/store.gd"
## Les préférences restent locales. Seul un compte authentifié possède des aventures.

signal sync_changed
var session
var syncing := false
var sync_failed := false
var _local_name := ""
var merchant_pending := {}


func load_settings() -> void:
	super.load_settings()
	_local_name = player_name
	player_name = "Invité"


func attach(client) -> void:
	session = client
	player_name = client.username
	merchant_pending = {}
	sync_failed = false
	sync_changed.emit()


func detach() -> void:
	session = null
	player_name = "Invité"
	merchant_pending = {}
	sync_failed = false
	sync_changed.emit()


func is_guest() -> bool:
	return session == null


func save_settings() -> bool:
	var display := player_name
	if not _local_name.is_empty():
		player_name = _local_name
	var ok := super.save_settings()
	player_name = display
	return ok


func gold() -> int:
	return 0 if is_guest() else int(session.profile.wallet)


func merchant_inventory() -> Dictionary:
	if is_guest():
		return {}
	var inventory: Variant = session.profile.get("merchant_inventory", {})
	if not inventory is Dictionary:
		push_error("Inventaire du marchand illisible.")
		return {}
	return inventory.duplicate(true)


func select_shop_hero(hero: String) -> String:
	if not merchant_pending.is_empty():
		return "Terminez la transaction en cours."
	return await _trade({"type": "shop_hero", "hero": hero})


func set_equipped(item_id: String, wear: bool, hero: String, slot := "") -> String:
	if not merchant_pending.is_empty():
		return "Terminez la transaction en cours."
	var command := {"type": "equip" if wear else "unequip", "item": item_id, "hero": hero}
	if not slot.is_empty():
		command.slot = slot
	return await _trade(command)


func buy_item(vendor: String, item_id: String, transaction_id: String, quantity := 1) -> String:
	var purchase := {"vendor": vendor, "item": item_id, "id": transaction_id, "quantity": quantity}
	if not merchant_pending.is_empty() and merchant_pending != purchase:
		return "Terminez d’abord l’achat de %s." % merchant_pending.item
	if syncing or is_guest():
		return "Transaction indisponible."
	merchant_pending = purchase
	return await _trade({"type": "buy", "vendor": vendor, "item": item_id, "transaction": transaction_id, "quantity": quantity})


func sell_item(vendor: String, item_id: String, transaction_id: String) -> String:
	var sale := {"vendor": vendor, "item": item_id, "id": transaction_id, "quantity": 1, "type": "sell"}
	if not merchant_pending.is_empty() and merchant_pending != sale:
		return "Terminez d’abord la transaction de %s." % merchant_pending.item
	if syncing or is_guest():
		return "Transaction indisponible."
	merchant_pending = sale
	return await _trade({"type": "sell", "vendor": vendor, "item": item_id, "transaction": transaction_id})


func _trade(command: Dictionary) -> String:
	if syncing or is_guest():
		return "Transaction indisponible."
	var current = session
	syncing = true
	sync_changed.emit()
	var result: Dictionary = await current.game_command(command)
	syncing = false
	if current != session:
		return "Le compte a changé."
	sync_failed = result.status == 0 or result.status >= 500
	if not sync_failed:
		merchant_pending = {}
	sync_changed.emit()
	return result.get("error", "")


func starting_choice(category: String) -> String:
	return DEFAULT_STARTERS[category] if is_guest() else session.profile.get("starters", DEFAULT_STARTERS).get(category, DEFAULT_STARTERS[category])


func skill_record(kind: String) -> int:
	return 0 if is_guest() else int(session.profile.get("skill_records", {}).get(kind, 0))


func skill_tree(kind: String) -> Dictionary:
	return {} if is_guest() else session.profile.get("skill_trees", {}).get(kind, {}).duplicate(true)


func learn_skill(_kind: String, _id: String) -> bool:
	return false


func unlock_progress(category: String, id: String) -> int:
	var order: Array = UNLOCK_ORDER[category]
	var index := order.find(id)
	if is_guest() or index < 0 or id == starting_choice(category):
		return 0
	return mini(2, int(session.profile.earned.get(category + "_" + order[posmod(index - 1, order.size())], 0)))


func saves() -> Array:
	return []


func save(_state: Dictionary) -> bool:
	return false


func erase(_game: Dictionary) -> bool:
	return false


func flush() -> bool:
	while syncing:
		await sync_changed
	return true
