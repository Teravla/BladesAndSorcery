extends SceneTree

const Api = preload("res://network/nakama_api.gd")
const Store = preload("res://core/account_store.gd")


class FakeApi extends Api:
	var calls := []
	var response := {}

	func _valid_session() -> bool:
		return true

	func _http(method: int, path: String, body: Dictionary = {}, _basic := false) -> Dictionary:
		assert(method == HTTPClient.METHOD_POST)
		assert(path == "rpc/bas7?unwrap=true")
		assert(body.version == PROTOCOL)
		calls.append(body)
		return response.duplicate(true)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	quit(1)
	var api := FakeApi.new()
	var store := Store.new()
	api.response = {"status": 200, "profile": {"heroes": {"ADVENTURER": true}, "wallet": 45}}
	assert((await api.read_profile()).is_empty())
	store.attach(api)
	assert(store.gold() == 45 and not api.has_method("save_profile"))
	api.response = {"status": 0}
	assert(not (await store.buy_item("Blacksmith", "IronIngot", "receipt")).is_empty())
	assert(store.gold() == 45 and store.sync_failed)
	assert(not (await store.buy_item("Blacksmith", "IronIngot", "different")).is_empty())
	assert(api.calls.size() == 2)
	api.response = {"status": 200, "profile": {"wallet": 33, "heroes": {"ADVENTURER": true},
		"merchant_inventory": {"IronIngot": 1}}}
	assert((await store.buy_item("Blacksmith", "IronIngot", "receipt")).is_empty())
	assert(api.calls[-1] == api.calls[-2] and not api.calls[-1].has("wallet"))
	assert(store.merchant_pending.is_empty() and not store.sync_failed and store.gold() == 33)
	api.response = {"status": 0}
	assert(not (await store.buy_item("Blacksmith", "IronIngot", "bulk-receipt", 5)).is_empty())
	var bulk_call: Dictionary = api.calls[-1].duplicate()
	assert(bulk_call.quantity == 5)
	var count: int = api.calls.size()
	assert(not (await store.buy_item("Blacksmith", "IronIngot", "bulk-receipt", 10)).is_empty())
	assert(api.calls.size() == count)
	api.response = {"status": 200, "profile": {"wallet": 3, "heroes": {"ADVENTURER": true},
		"merchant_inventory": {"IronIngot": 6}}}
	assert((await store.buy_item("Blacksmith", "IronIngot", "bulk-receipt", 5)).is_empty())
	assert(api.calls[-1] == bulk_call and store.merchant_pending.is_empty())
	api.response = {"status": 200, "error": "Refusé"}
	assert(await store.set_equipped("BronzeArmor", true, "ADVENTURER") == "Refusé")
	assert(api.calls[-1] == {"type": "equip", "hero": "ADVENTURER", "item": "BronzeArmor", "version": Api.PROTOCOL})
	assert(not api.profile.has("equipment"))
	store.detach()
	api.free()
	print("OK — profil en lecture et reçus serveur")
	quit(0)
