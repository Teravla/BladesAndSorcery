extends "res://core/store.gd"
## Les préférences restent locales. Seul un compte authentifié possède des aventures.

signal sync_changed
var session
var syncing := false
var sync_failed := false
var _pending := {}
var _dirty := false
var _local_name := ""
var merchant_pending := {}
const Skills = preload("res://core/skills.gd")
const MerchantCatalog = preload("res://core/merchant_catalog.gd")
const MerchantLoader = preload("res://models/v3_loader.gd")


func load_settings() -> void:
	super.load_settings()
	_local_name = player_name
	player_name = "Invité"


func attach(client) -> void:
	session = client
	player_name = client.profile.get("display_name", client.username)
	client.profile.get_or_add("solo", {})
	_pending = {}
	merchant_pending = {}
	_dirty = false
	sync_failed = false
	sync_changed.emit()


func detach() -> void:
	session = null
	player_name = "Invité"
	_pending = {}
	merchant_pending = {}
	_dirty = false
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
	if ok and not is_guest() and session.profile.get("display_name", session.username) != display:
		session.profile.display_name = display
		_queue_sync()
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


func set_equipped(item_id: String, wear: bool) -> String:
	if is_guest() or not merchant_pending.is_empty() or syncing:
		return "Terminez la transaction en cours."
	var current = session
	if sync_failed and not _dirty:
		var error: String = current.accept_profile_conflict()
		if not error.is_empty():
			return error
		sync_failed = false
	if not await flush() or current != session:
		return "Impossible de synchroniser le profil."
	var profile: Dictionary = current.profile
	var item: Dictionary = MerchantLoader.load_catalog().get("items", {}).get(item_id, {})
	var slot: String = item.get("attributes", {}).get("type", "")
	var inventory := merchant_inventory()
	if slot not in ["Weapon", "Armor"] or not MerchantCatalog.valid_count(inventory.get(item_id)) or inventory[item_id] < 1:
		return "Équipement non possédé."
	var slots := MerchantCatalog.equipped(profile)
	if wear:
		slots[slot] = item_id
	elif slots.get(slot) == item_id:
		slots.erase(slot)
	else:
		return "Objet non équipé."
	var previous: Variant = profile.get("equipment")
	profile.equipment = slots
	syncing = true
	sync_changed.emit()
	var saved: bool = await current.save_profile({})
	if not saved:
		if previous == null:
			profile.erase("equipment")
		else:
			profile.equipment = previous
	syncing = false
	sync_failed = not saved
	sync_changed.emit()
	if saved and _dirty and session == current:
		flush()
	return "" if saved and current == session else "Équipement non confirmé. Réessayez."


func buy_item(vendor: String, item_id: String, transaction_id: String) -> String:
	if is_guest() or transaction_id.is_empty():
		return "Compte ou transaction invalide."
	if not merchant_pending.is_empty() and (merchant_pending.id != transaction_id \
			or merchant_pending.item != item_id or merchant_pending.vendor != vendor):
		return "Terminez d'abord l'achat non confirmé de %s." % merchant_pending.item
	if sync_failed and not _dirty and not syncing:
		var conflict_error: String = session.accept_profile_conflict()
		if not conflict_error.is_empty():
			return conflict_error
		sync_failed = false
	if not await flush():
		return "Impossible de synchroniser le profil avant l'achat."
	var current = session
	if current == null:
		return "Compte déconnecté avant l'achat."
	var profile: Dictionary = current.profile
	var receipts: Variant = profile.get("merchant_receipts", {})
	var inventory: Variant = profile.get("merchant_inventory", {})
	if not receipts is Dictionary or not inventory is Dictionary:
		return "Inventaire ou historique des achats illisible."
	if receipts.has(transaction_id):
		if receipts[transaction_id] != item_id:
			return "Transaction déjà utilisée pour un autre objet."
		merchant_pending = {}
		return ""
	var catalog := MerchantLoader.load_catalog()
	if catalog.is_empty() or not catalog.items.has(item_id):
		return "Objet introuvable dans le catalogue."
	var item: Dictionary = catalog.items[item_id]
	var kind: String = item.attributes.type
	if kind not in ["Weapon", "Armor", "Resource"] or MerchantCatalog.vendor_for(item) != vendor:
		return "Cet achat n'est pas disponible chez ce marchand."
	var price := MerchantCatalog.cost(item)
	if price.is_empty() or (kind == "Resource" and not price.materials.is_empty()):
		return "Prix invalide."
	var balance: Variant = profile.get("wallet")
	var owned: Variant = inventory.get(item_id, 0)
	if not MerchantCatalog.valid_count(balance) or not MerchantCatalog.valid_count(owned) or owned >= 9007199254740991:
		return "Solde ou inventaire invalide."
	if kind != "Resource" and owned > 0:
		return "Équipement déjà possédé."
	var missing := MerchantCatalog.missing_cost(price, int(balance), inventory)
	if not missing.is_empty():
		return missing
	var had_inventory := profile.has("merchant_inventory")
	var had_receipts := profile.has("merchant_receipts")
	var next_inventory: Dictionary = inventory.duplicate(true)
	var next_receipts: Dictionary = receipts.duplicate(true)
	for material in price.materials:
		next_inventory[material] = int(inventory[material]) - price.materials[material]
	next_inventory[item_id] = int(owned) + 1
	next_receipts[transaction_id] = item_id
	merchant_pending = {"id": transaction_id, "item": item_id, "vendor": vendor}
	profile.merchant_inventory = next_inventory
	profile.merchant_receipts = next_receipts
	profile.wallet = int(balance) - price.gold
	syncing = true
	sync_failed = false
	sync_changed.emit()
	var saved: bool = await current.save_profile({})
	if not saved:
		profile.wallet = balance
		if had_inventory:
			profile.merchant_inventory = inventory
		else:
			profile.erase("merchant_inventory")
		if had_receipts:
			profile.merchant_receipts = receipts
		else:
			profile.erase("merchant_receipts")
		sync_failed = true
	syncing = false
	sync_changed.emit()
	if _dirty and session == current and saved:
		flush()
	if not saved:
		return "Achat non confirmé par Nakama. Réessayez sans changer d'objet."
	if session != current:
		return "Le compte a changé pendant l'achat."
	merchant_pending = {}
	return ""


func credit_expedition(run_id: String, amount: int) -> String:
	if is_guest() or run_id.is_empty() or amount < 0:
		return "Récompense ou compte invalide."
	if sync_failed and not _dirty and not syncing:
		var conflict_error: String = session.accept_profile_conflict()
		if not conflict_error.is_empty():
			return conflict_error
		sync_failed = false
	if not await flush():
		return "Impossible de synchroniser le profil avant la récompense."
	var current = session
	if current == null:
		return "Compte déconnecté avant l'enregistrement de la récompense."
	var profile: Dictionary = current.profile
	var existing: Variant = profile.get("expedition_rewards", {})
	if not existing is Dictionary:
		return "Historique des récompenses illisible."
	if existing.has(run_id):
		if not existing[run_id] is int and not existing[run_id] is float:
			return "Récompense enregistrée illisible."
		return "" if existing[run_id] == amount else "Récompense déjà enregistrée avec un montant différent."
	var balance: Variant = profile.get("wallet")
	if not (balance is int or balance is float) or not is_finite(float(balance)) \
			or float(balance) < 0 or float(balance) != floorf(float(balance)) \
			or float(balance) > 9007199254740991.0 - amount:
		return "Solde du compte invalide ou trop élevé."
	var had_rewards := profile.has("expedition_rewards")
	var rewards: Dictionary = existing.duplicate(true)
	rewards[run_id] = amount
	profile.expedition_rewards = rewards
	profile.wallet = int(balance) + amount
	syncing = true
	sync_failed = false
	sync_changed.emit()
	var saved: bool = await current.save_profile({})
	if not saved:
		profile.wallet = balance
		if had_rewards:
			profile.expedition_rewards = existing
		else:
			profile.erase("expedition_rewards")
		sync_failed = true
	syncing = false
	sync_changed.emit()
	if _dirty and session == current and saved:
		flush()
	if not saved:
		return "Impossible d'enregistrer la récompense sur Nakama. Réessayez."
	if session != current:
		return "Le compte a changé pendant l'enregistrement de la récompense."
	return ""


func starting_choice(category: String) -> String:
	return DEFAULT_STARTERS[category] if is_guest() else session.profile.get("starters", DEFAULT_STARTERS).get(category, DEFAULT_STARTERS[category])


func skill_record(kind: String) -> int:
	return 0 if is_guest() else int(session.profile.get("skill_records", {}).get(kind, 0))


func skill_tree(kind: String) -> Dictionary:
	return {} if is_guest() else session.profile.get("skill_trees", {}).get(kind, {}).duplicate(true)


func learn_skill(kind: String, id: String) -> bool:
	if is_guest() or sync_failed or syncing:
		return false
	var tree := skill_tree(kind)
	if not Skills.can_learn(kind, tree, skill_record(kind), id):
		return false
	tree[id] = int(tree.get(id, 0)) + 1
	session.profile.get_or_add("skill_trees", {})[kind] = tree
	_queue_sync()
	return true


func unlock_progress(category: String, id: String) -> int:
	var order: Array = UNLOCK_ORDER[category]
	var index := order.find(id)
	if is_guest() or index < 0 or id == starting_choice(category):
		return 0
	return mini(2, int(session.profile.earned.get(category + "_" + order[posmod(index - 1, order.size())], 0)))


func saves() -> Array:
	if is_guest():
		return []
	var games: Array = session.adventures.values().duplicate(true)
	games.sort_custom(func(a, b): return a.updated_unix > b.updated_unix)
	return games


func save(state: Dictionary) -> bool:
	_game_written = false
	if is_guest() or not Adventure.is_valid(state):
		return false
	var id: String = state.get("id", "")
	if id.is_empty():
		id = Crypto.new().generate_random_bytes(16).hex_encode()
	elif not session.adventures.has(id):
		return false
	var now := Time.get_datetime_string_from_system(false, true)
	state.merge({"id": id, "created_at": state.get("created_at", now), "updated_at": now,
		"updated_unix": Time.get_unix_time_from_system()}, true)
	var profile: Dictionary = session.profile
	var previous: Dictionary = session.adventures.get(id, {})
	if not state.get("creative", false):
		profile.best_floor = maxi(int(profile.best_floor), int(state.room))
		if state.phase in ["cleared", "victory"]:
			var records: Dictionary = profile.get_or_add("skill_records", {})
			records[state.hero.kind] = maxi(int(records.get(state.hero.kind, 0)), int(state.room))
		var delta := int(state.get("gold_earned", 0)) - int(previous.get("gold_earned", 0))
		profile.wallet = int(profile.wallet) + maxi(0, delta)
		if state.room >= 30 and previous.get("room", 0) < 30:
			for category in UNLOCK_ORDER:
				var choice: String = state.starting_artifact if category == "artifact" else state.hero[category]
				var key := str(category) + "_" + choice
				profile.earned[key] = int(profile.earned.get(key, 0)) + 1
		if state.phase in ["dead", "victory"] and previous.get("phase") not in ["dead", "victory"]:
			profile.games += 1
			profile.wins += int(state.phase == "victory")
	session.adventures[id] = state.duplicate(true)
	profile.solo[id] = state.updated_unix
	_pending[id] = session.adventures[id]
	_game_written = true
	_queue_sync()
	return true


func erase(game: Dictionary) -> bool:
	if is_guest() or not session.adventures.erase(game.id):
		return false
	session.profile.solo.erase(game.id)
	_pending[game.id] = {}
	_queue_sync()
	return true


func _queue_sync() -> void:
	_dirty = true
	if not syncing:
		flush()


func flush() -> bool:
	while syncing:
		await sync_changed
	if not _dirty:
		return not sync_failed
	syncing = true
	sync_failed = false
	sync_changed.emit()
	while _dirty:
		_dirty = false
		var batch := _pending
		_pending = {}
		# La révision change même si deux tours ont les mêmes statistiques.
		session.profile.revision = Crypto.new().generate_random_bytes(12).hex_encode()
		if not await session.save_profile(batch):
			_pending.merge(batch, false)
			_dirty = true
			sync_failed = true
			break
	syncing = false
	sync_changed.emit()
	return not sync_failed
