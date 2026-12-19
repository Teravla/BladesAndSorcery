extends SceneTree

const StorageCodec = preload("res://network/nakama_storage_codec.gd")
const NakamaApi = preload("res://network/nakama_api.gd")
const AccountStore = preload("res://core/account_store.gd")
const Merchants = preload("res://core/merchant_catalog.gd")
const Loader = preload("res://models/v3_loader.gd")


class FakeApi extends NakamaApi:
	var remote: Dictionary = {}
	var remote_version := ""
	var responses_lost := 0
	var writes := 0

	func _valid_session() -> bool:
		return true

	func _http(method: int, path: String, body: Dictionary = {}, _basic_auth := false) -> Dictionary:
		assert(path == "storage")
		if method == HTTPClient.METHOD_PUT:
			writes += 1
			var object: Dictionary = body.objects[0]
			if (remote_version.is_empty() and object.version != "*") \
					or (not remote_version.is_empty() and object.version != remote_version):
				if responses_lost > 0:
					responses_lost -= 1
					return {"status": 0}
				return {"status": 409}
			remote = JSON.parse_string(object.value)
			remote_version = "v%d" % writes
			if responses_lost > 0:
				responses_lost -= 1
				return {"status": 0}
			return {"status": 200, "acks": [{"key": "profile", "version": remote_version}]}
		if remote_version.is_empty():
			return {"status": 200, "objects": []}
		return {"status": 200, "objects": [{"key": "profile", "version": remote_version,
			"value": JSON.stringify(remote)}]}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(25.0).timeout.connect(func(): quit(1))
	var serialized := JSON.stringify({"wallet": 12, "run": {}})
	var parsed: Variant = StorageCodec.decode_storage_value(serialized)
	var native: Variant = StorageCodec.decode_storage_value({"wallet": 15, "run": {}})
	assert(parsed is Dictionary and parsed.wallet == 12 and parsed.run is Dictionary)
	assert(native is Dictionary and native.wallet == 15 and native.run is Dictionary)
	var api := FakeApi.new()
	root.add_child(api)
	api.uid = "player"
	api.username = "Joueur"
	api.profile = {"wallet": 0, "run": {}, "earned": {}}
	var store := AccountStore.new()
	store.attach(api)
	api.responses_lost = 1
	var reward_error := await store.credit_expedition("run-1", 23)
	assert(reward_error.is_empty())
	assert(api.remote.wallet == 23 and api.remote.expedition_rewards["run-1"] == 23)
	assert(api.writes == 2)
	assert((await store.credit_expedition("run-1", 23)).is_empty() and api.writes == 2)
	var reloaded := FakeApi.new()
	root.add_child(reloaded)
	reloaded.uid = "player"
	reloaded.username = "Joueur"
	reloaded.remote = api.remote.duplicate(true)
	reloaded.remote_version = api.remote_version
	assert((await reloaded.read_profile()).is_empty())
	var second := AccountStore.new()
	second.attach(reloaded)
	assert(second.gold() == 23)
	assert((await second.credit_expedition("run-1", 23)).is_empty() and reloaded.writes == 0)
	assert((await second.credit_expedition("run-2", 7)).is_empty())
	assert(reloaded.remote.wallet == 30)
	reloaded.remote.wallet = 100
	reloaded.remote_version = "concurrent-update"
	assert(not (await second.credit_expedition("run-3", 5)).is_empty())
	assert(reloaded.remote.wallet == 100 and not reloaded.remote.expedition_rewards.has("run-3"))
	assert(second.gold() == 30 and not await second.flush())
	assert((await second.credit_expedition("run-3", 5)).is_empty())
	assert(second.gold() == 105 and reloaded.remote.wallet == 105)
	var delayed := FakeApi.new()
	root.add_child(delayed)
	delayed.uid = "player"
	delayed.username = "Joueur"
	delayed.profile = {"wallet": 0, "run": {}, "earned": {}}
	delayed.responses_lost = 3
	var third := AccountStore.new()
	third.attach(delayed)
	assert(not (await third.credit_expedition("run-4", 19)).is_empty())
	assert(delayed.remote.wallet == 19 and third.gold() == 0)
	assert((await third.credit_expedition("run-4", 19)).is_empty())
	assert(delayed.remote.wallet == 19 and third.gold() == 19)
	var catalog := Loader.load_catalog()
	assert(Merchants.items_for(catalog, "Blacksmith").size() == 49)
	assert(Merchants.items_for(catalog, "BlackMarket").size() == 61)
	assert(Merchants.items_for(catalog, "Merchant").size() == 8)
	assert(Merchants.cost(catalog.items.MilitiaSword) == {"gold": 20, "materials": {"IronIngot": 2}})
	var shopper := FakeApi.new()
	root.add_child(shopper)
	shopper.uid = "shopper"
	shopper.username = "Joueur"
	shopper.profile = {"wallet": 30, "run": {}, "earned": {}}
	var shopping := AccountStore.new()
	shopping.attach(shopper)
	assert(not (await shopping.buy_item("Merchant", "IronIngot", "bad")).is_empty())
	assert(not (await shopping.buy_item("Blacksmith", "MilitiaSword", "bad")).is_empty())
	shopper.responses_lost = 1
	assert((await shopping.buy_item("Blacksmith", "IronIngot", "buy-1")).is_empty())
	assert(shopper.remote.wallet == 18 and shopper.remote.merchant_inventory.IronIngot == 1)
	assert((await shopping.buy_item("Blacksmith", "IronIngot", "buy-1")).is_empty())
	assert(shopper.remote.wallet == 18 and shopper.remote.merchant_inventory.IronIngot == 1)
	assert(not (await shopping.buy_item("Merchant", "SlimeBall", "buy-2")).is_empty())
	assert(shopper.remote.wallet == 18)
	shopper.responses_lost = 3
	assert(not (await shopping.buy_item("Blacksmith", "IronIngot", "buy-3")).is_empty())
	assert(shopper.remote.wallet == 6 and shopping.gold() == 18)
	assert(not (await shopping.buy_item("Blacksmith", "IronIngot", "other")).is_empty())
	assert((await shopping.buy_item("Blacksmith", "IronIngot", "buy-3")).is_empty())
	assert(shopper.remote.wallet == 6 and shopping.gold() == 6)
	assert(shopper.remote.merchant_inventory.IronIngot == 2)
	assert(not (await shopping.set_equipped("BronzeArmor", true)).is_empty())
	shopper.profile.wallet = 100
	shopper.profile.merchant_inventory.BronzeIngot = 3
	assert(not (await shopping.buy_item("Blacksmith", "BronzeArmor", "armor")).is_empty())
	assert(shopping.gold() == 100 and shopping.merchant_inventory().BronzeIngot == 3)
	shopper.profile.merchant_inventory.BronzeIngot = 4
	shopper.responses_lost = 3
	assert(not (await shopping.buy_item("Blacksmith", "BronzeArmor", "armor")).is_empty())
	assert(shopping.gold() == 100 and shopping.merchant_inventory().BronzeIngot == 4)
	assert(shopper.remote.wallet == 60 and shopper.remote.merchant_inventory.BronzeIngot == 0)
	assert((await shopping.buy_item("Blacksmith", "BronzeArmor", "armor")).is_empty())
	assert((await shopping.buy_item("Blacksmith", "BronzeArmor", "armor")).is_empty())
	assert(shopper.remote.wallet == 60 and shopper.remote.merchant_inventory.BronzeIngot == 0)
	assert(not (await shopping.buy_item("Blacksmith", "BronzeArmor", "duplicate")).is_empty())
	assert((await shopping.buy_item("Blacksmith", "MilitiaSword", "sword")).is_empty())
	assert(shopper.remote.wallet == 40 and shopper.remote.merchant_inventory.IronIngot == 0)
	assert((await shopping.set_equipped("BronzeArmor", true)).is_empty())
	assert((await shopping.set_equipped("MilitiaSword", true)).is_empty())
	assert(Merchants.equipped(shopper.remote) == {"Armor": "BronzeArmor", "Weapon": "MilitiaSword"})
	assert((await shopping.set_equipped("MilitiaSword", false)).is_empty())
	assert(Merchants.equipped(shopper.remote) == {"Armor": "BronzeArmor"})
	assert(shopper.remote.merchant_inventory.MilitiaSword == 1)
	api.free()
	reloaded.free()
	delayed.free()
	shopper.free()
	print("OK — stockage Nakama, accusé perdu et crédit unique")
	quit(0)
