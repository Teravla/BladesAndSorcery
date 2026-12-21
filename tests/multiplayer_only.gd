extends SceneTree

const Main = preload("res://main.tscn")
const AccountStore = preload("res://core/account_store.gd")
const Expedition = preload("res://core/expedition_v3.gd")

class FakeTransport extends Node:
	signal packet_received(packet: Dictionary)
	var uid := "player-0"
	var adventure_request_cid := ""
	var adventure_request_counter := 0
	var writes: Array = []
	var available := true

	func is_socket_ready() -> bool:
		return available

	func game_command(packet: Dictionary) -> Dictionary:
		writes.append(packet.duplicate(true))
		return {"status": 200, "error": "Salon refusé."} if packet.type == "join" else {"status": 200}


class FakeRewardSession extends RefCounted:
	var username := "Joueur"
	var profile: Dictionary
	var last_command := {}

	func game_command(command: Dictionary) -> Dictionary:
		last_command = command.duplicate(true)
		match command.type:
			"buy":
				if command.item == "MilitiaSword":
					profile.wallet = 0
					profile.merchant_inventory = {"MilitiaSword": 1}
					profile.crafted = {"weapon": 1}
				else:
					var quantity: int = command.quantity
					var item: Dictionary = preload("res://models/v3_loader.gd").load_catalog().items[command.item]
					var price: Dictionary = preload("res://core/merchant_catalog.gd").cost(item)
					profile.wallet -= price.gold * quantity
					if not profile.has("merchant_inventory"):
						profile.merchant_inventory = {}
					profile.merchant_inventory[command.item] = int(profile.merchant_inventory.get(command.item, 0)) + quantity
			"equip":
				var item: Dictionary = preload("res://models/v3_loader.gd").load_catalog().items[command.item]
				var kind: String = item.attributes.type
				var slots: Dictionary = profile.equipmentByHero[command.hero]
				var slot: String = command.get("slot", kind)
				if slot == "Artifact":
					for artifact in ["Artifact1", "Artifact2", "Artifact3"]:
						if not slots.has(artifact):
							slot = artifact
							break
				for existing in slots.keys():
					if slots[existing] == command.item:
						slots.erase(existing)
				slots[slot] = command.item
			"unequip":
				var slots: Dictionary = profile.equipmentByHero[command.hero]
				for slot in slots.keys():
					if slots[slot] == command.item:
						slots.erase(slot)
			"sell":
				var item: Dictionary = preload("res://models/v3_loader.gd").load_catalog().items[command.item]
				profile.wallet += int(item.attributes.value)
				profile.merchant_inventory.erase(command.item)
				for slots in profile.equipmentByHero.values():
					for slot in slots.keys():
						if slots[slot] == command.item:
							slots.erase(slot)
			"shop_hero":
				profile.selectedHero = command.hero
		return {"status": 200, "profile": profile}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(20.0).timeout.connect(func(): quit(1))
	var app = Main.instantiate()
	app.store = AccountStore.new("res://.godot/test-multiplayer-only")
	app.dungeon_progress_directory = "res://.godot/test-dungeon-menu"
	var account_id := "menu-test-%d" % Time.get_ticks_usec()
	root.add_child(app)
	await process_frame
	assert(app.store.is_guest())
	assert(app.screen.get_node("Profile").text == "Connexion requise")
	_assert_multiplayer_menu(app.screen)
	app.screen.get_node("Multiplayer").pressed.emit()
	await process_frame
	assert(app.overlay.visible)
	assert(app.overlay.find_children("*", "LineEdit", true, false).is_empty())
	app.close_modal()
	app.nakama.username = "Joueur"
	app.nakama.uid = account_id
	app.nakama.profile = {"display_name": "Ancien alias", "wallet": 0, "best_floor": 0, "run": {}, "solo": {}}
	app.nakama.profile.heroes = {"ADVENTURER": true, "WARRIOR": true}
	app.nakama.profile.equipmentByHero = {"ADVENTURER": {}, "WARRIOR": {}}
	app.nakama.authenticated.emit()
	app.screen.get_node("Multiplayer").pressed.emit()
	assert(app.screen.name == "Lobby" and not app.overlay.visible)
	assert(app.store.player_name == "Joueur")
	var lobby_view: Texture2D = app.screen.get_node("Background").texture
	var interiors := []
	var portraits := []
	for vendor in ["Blacksmith", "BlackMarket", "Merchant"]:
		var art: TextureRect = app.screen.find_child("Portrait" + vendor, true, false)
		assert(art.texture != null and art.texture.resource_path not in portraits)
		portraits.append(art.texture.resource_path)
	var reward_session := FakeRewardSession.new()
	reward_session.profile = app.nakama.profile
	app.store.attach(reward_session)
	for id in ["Blacksmith", "BlackMarket", "Merchant"]:
		assert(not app.screen.find_child(id, true, false).disabled)
		app.screen.find_child(id, true, false).pressed.emit()
		assert(app.screen.shop == id)
		assert(app.screen.find_child("Equipment", true, false))
		var weapon: Button = app.screen.find_child("Weapon", true, false)
		assert("Valeur 0" in weapon.tooltip_text and "Dégâts" in weapon.tooltip_text
			and "non vendable" in weapon.tooltip_text)
		assert(weapon.find_children("*", "Label", true, false).any(
			func(label): return label.text.begins_with("Valeur ")))
		assert(weapon.get_theme_stylebox("normal") != weapon.get_theme_stylebox("hover"))
		for hero_id in app.screen.catalog.heroes:
			app.screen.hero = hero_id
			var starter: Dictionary = app.screen._equipment_item(app.screen._starting_weapon())
			assert(starter.attributes.has("value"))
		app.screen.hero = "ADVENTURER"
		var scroll: ScrollContainer = app.screen.find_child("ShopList", true, false)
		await process_frame
		await process_frame
		var left: Rect2 = scroll.get_parent().get_global_rect()
		var right: Rect2 = app.screen.detail.get_global_rect()
		var stats: Rect2 = app.screen.stats_panel.get_global_rect()
		var search_rect: Rect2 = app.screen.find_child("ShopSearch", true, false).get_global_rect()
		var filter_rect: Rect2 = app.screen.find_child("ShopFilter", true, false).get_global_rect()
		assert(filter_rect.position.y - search_rect.end.y >= 10)
		assert(right.position.x - left.end.x == 12 and right.position.y == left.position.y and right.size.y == left.size.y)
		assert(left.size == right.size)
		assert(stats.position.x - right.end.x == 12 and stats.size.x < right.size.x)
		assert(stats.end.x == app.screen.balance.get_global_rect().end.x)
		assert(stats.end.x == app.screen.find_child("ShopBack", true, false).get_global_rect().end.x)
		assert(is_equal_approx(left.position.x + stats.end.x, app.size.x))
		assert(app.screen.find_child("StatMaxHP", true, false))
		scroll.scroll_vertical = 65
		assert(scroll.scroll_vertical == 65)
		app.screen.find_child("ToggleStats", true, false).pressed.emit()
		assert(app.screen.stats_panel.size.x == 58 and not app.screen.find_child("StatMaxHP", true, false))
		app.screen.find_child("ToggleStats", true, false).pressed.emit()
		scroll = app.screen.find_child("ShopList", true, false)
		await process_frame
		await process_frame
		scroll.scroll_vertical = 100000
		await process_frame
		var last_row: Control = app.screen.shop_list.get_child(app.screen.shop_list.get_child_count() - 2)
		assert(last_row.get_global_rect().end.y <= scroll.get_global_rect().end.y)
		assert(scroll.get_v_scroll_bar().get_global_rect().position.x - last_row.get_global_rect().end.x >= 10)
		var interior: Texture2D = app.screen.get_node("Background").texture
		assert(interior != lobby_view and interior.resource_path not in portraits and interior.resource_path not in interiors)
		interiors.append(interior.resource_path)
		var outfit: String = {"Merchant": "BattleMonkAttire", "Blacksmith": "CelestialGarment",
			"BlackMarket": "ShadowWeaverCloak"}[id]
		var vendor_items := preload("res://core/merchant_catalog.gd").items_for(app.screen.catalog, id)
		assert(vendor_items.any(func(entry): return entry.attributes.id == outfit))
		var filter: OptionButton = app.screen.find_child("ShopFilter", true, false)
		filter.select(5)
		filter.item_selected.emit(5)
		assert(not app.screen.rows.is_empty())
		for item_id in app.screen.rows:
			assert(app.screen.catalog.items[item_id].attributes.type == "Resource")
		var sort: OptionButton = app.screen.find_child("ShopSort", true, false)
		sort.select(4)
		sort.item_selected.emit(4)
		var values := []
		for item_id in app.screen.rows:
			values.append(int(app.screen.catalog.items[item_id].attributes.value))
		for index in range(1, values.size()):
			assert(values[index - 1] >= values[index])
		sort.select(3)
		sort.item_selected.emit(3)
		values.clear()
		for item_id in app.screen.rows:
			values.append(int(app.screen.catalog.items[item_id].attributes.value))
		for index in range(1, values.size()):
			assert(values[index - 1] <= values[index])
		filter.select(0)
		filter.item_selected.emit(0)
		sort.select(2)
		sort.item_selected.emit(2)
		var kinds := []
		for item_id in app.screen.rows:
			kinds.append(app.screen.KINDS[app.screen.catalog.items[item_id].attributes.type])
		for index in range(1, kinds.size()):
			assert(kinds[index - 1].naturalnocasecmp_to(kinds[index]) <= 0)
		sort.select(1)
		sort.item_selected.emit(1)
		var names := []
		for item_id in app.screen.rows:
			names.append(item_id.capitalize())
		for index in range(1, names.size()):
			assert(names[index - 1].naturalnocasecmp_to(names[index]) >= 0)
		sort.select(0)
		sort.item_selected.emit(0)
		await process_frame
		scroll.scroll_vertical = 65
		var resource: String = {"Blacksmith": "IronIngot", "BlackMarket": "SoulFragment", "Merchant": "Cloth"}[id]
		var search: LineEdit = app.screen.find_child("ShopSearch", true, false)
		search.text = resource.to_lower()
		search.text_changed.emit(search.text)
		assert(app.screen.rows.size() == 1 and app.screen.rows.has(resource))
		search.text = "inexistant"
		search.text_changed.emit(search.text)
		assert(app.screen.rows.is_empty())
		search.text = ""
		search.text_changed.emit("")
		await process_frame
		scroll.scroll_vertical = 65
		app.screen.rows[resource].button.pressed.emit()
		assert(app.screen.find_child("Buy", true, false).disabled)
		var close: Button = app.screen.find_child("CloseItem", true, false)
		var buy: Button = app.screen.find_child("Buy", true, false)
		assert(close.position.x < buy.position.x and close.position.y == buy.position.y)
		app.screen.rows[resource].button.pressed.emit()
		assert(app.screen.selected.is_empty() and app.screen.find_child("Equipment", true, false))
		assert(scroll.scroll_vertical == 65)
		reward_session.profile.wallet = 100
		app.screen.rows[resource].button.pressed.emit()
		assert(not app.screen.find_child("Buy", true, false).disabled)
		assert(app.screen.find_child("Buy5", true, false) and app.screen.find_child("Buy10", true, false))
		if id == "Merchant":
			reward_session.profile.wallet = 10000
			app.screen._refresh_shop()
			var before: int = int(reward_session.profile.get("merchant_inventory", {}).get(resource, 0))
			app.screen.find_child("Buy5", true, false).pressed.emit()
			assert(reward_session.profile.merchant_inventory[resource] == before + 5)
			app.screen.find_child("Buy10", true, false).pressed.emit()
			assert(reward_session.profile.merchant_inventory[resource] == before + 15)
		reward_session.profile.wallet = 0
		if id == "BlackMarket":
			reward_session.profile.wallet = 100
			for item in ["ApprenticeRobe", "AshBomb"]:
				app.screen._select_item(item)
				assert(not app.screen.find_child("Buy", true, false).disabled)
			app.screen._select_item("Heartstone")
			assert(app.screen.find_child("Buy", true, false).disabled)
			reward_session.profile.merchant_inventory.merge({"ArcaneDust": 1, "SlimeBall": 1})
			app.screen._refresh_shop()
			assert(app.screen.find_child("Buy", true, false).text == "Fabriquer")
			assert(not app.screen.find_child("Buy", true, false).disabled)
			reward_session.profile.merchant_inventory.merge({"AshBomb": 1, "ApprenticeRobe": 1,
				"CharmOfFocus": 1, "HeavyRing": 1, "Heartstone": 1})
			reward_session.profile.equipmentByHero.ADVENTURER = {"Artifact1": "AshBomb", "Artifact2": "CharmOfFocus",
				"Artifact3": "HeavyRing", "Apparel": "ApprenticeRobe"}
			for item in ["AshBomb", "ApprenticeRobe"]:
				app.screen._select_item(item)
				assert(app.screen.find_child("Equip", true, false).text == "Retirer")
			app.screen._select_item("Heartstone")
			assert(app.screen.find_child("Equip", true, false).disabled)
			reward_session.profile.equipmentByHero.ADVENTURER = {}
			reward_session.profile.wallet = 0
		if id == "Blacksmith":
			app.screen._select_item("MilitiaSword")
			assert(app.screen.find_child("Buy", true, false).disabled)
			reward_session.profile.wallet = 20
			reward_session.profile.merchant_inventory = {"IronIngot": 2}
			app.screen._refresh_shop()
			var craft: Button = app.screen.find_child("Buy", true, false)
			assert(not craft.disabled and craft.text == "Fabriquer")
			craft.pressed.emit()
			assert(reward_session.profile.wallet == 0)
			app.screen.find_child("Equip", true, false).pressed.emit()
			assert(reward_session.profile.equipmentByHero.ADVENTURER.Weapon == "MilitiaSword")
			app.screen._select_item("MilitiaSword")
			await app.screen._choose_hero("WARRIOR")
			assert(not app.screen.find_child("Artifact3", true, false))
			app.screen._select_item("MilitiaSword")
			assert(app.screen.find_child("Equip", true, false).text == "Équiper")
			await app.screen._choose_hero("ADVENTURER")
			app.screen.find_child("Equip", true, false).pressed.emit()
			assert(reward_session.profile.equipmentByHero.ADVENTURER.is_empty())
		app.screen.find_child("CloseItem", true, false).pressed.emit()
		assert(app.screen.selected.is_empty() and app.screen.get_node("Background").texture == interior)
		app.screen.find_child("Weapon", true, false).pressed.emit()
		assert(app.screen.shop_filter == "Weapon")
		for item_id in app.screen.rows:
			assert(app.screen.catalog.items[item_id].attributes.type == "Weapon")
		app.screen.back()
		assert(app.screen.get_node("Background").texture == lobby_view)
	reward_session.profile.merchant_inventory = {"Heartstone": 1, "SlimeBall": 2}
	app.screen.find_child("BlackMarket", true, false).pressed.emit()
	var acquired: CheckBox = app.screen.find_child("AcquiredFilter", true, false)
	acquired.set_pressed_no_signal(true)
	acquired.toggled.emit(true)
	assert(app.screen.rows.size() == 1 and app.screen.rows.has("Heartstone"))
	acquired.set_pressed_no_signal(false)
	acquired.toggled.emit(false)
	app.screen.rows.Heartstone.button.pressed.emit()
	app.screen.find_child("LinkSlimeBall", true, false).pressed.emit()
	assert(app.screen.shop == "Merchant" and app.screen.selected == "SlimeBall")
	assert(app.screen.find_child("CloseItem", true, false).text == "Retour")
	app.screen.find_child("CloseItem", true, false).pressed.emit()
	assert(app.screen.shop == "BlackMarket" and app.screen.selected == "Heartstone")
	app.screen.find_child("LinkSlimeBall", true, false).pressed.emit()
	app.screen.find_child("LinkHeartstone", true, false).pressed.emit()
	assert(app.screen.shop == "BlackMarket" and app.screen.selected == "Heartstone")
	app.screen.find_child("CloseItem", true, false).pressed.emit()
	assert(app.screen.shop == "Merchant" and app.screen.selected == "SlimeBall")
	app.screen.find_child("CloseItem", true, false).pressed.emit()
	assert(app.screen.shop == "BlackMarket" and app.screen.selected == "Heartstone")
	app.screen.find_child("CloseItem", true, false).pressed.emit()
	reward_session.profile.equipmentByHero.ADVENTURER = {"Artifact1": "Heartstone"}
	reward_session.profile.equipmentByHero.WARRIOR = {"Artifact1": "Heartstone"}
	app.screen._refresh_shop()
	var sale_value: int = app.screen.catalog.items.Heartstone.attributes.value
	var gold_before_sale: int = reward_session.profile.wallet
	var right_click := InputEventMouseButton.new()
	right_click.button_index = MOUSE_BUTTON_RIGHT
	right_click.pressed = true
	app.screen.find_child("Artifact1", true, false).gui_input.emit(right_click)
	assert(app.overlay.visible)
	var sell_buttons: Array = app.overlay.find_children("*", "Button", true, false).filter(func(button): return button.text == "Vendre")
	assert(sell_buttons.size() == 1)
	sell_buttons[0].pressed.emit()
	assert(not reward_session.profile.merchant_inventory.has("Heartstone"))
	assert(reward_session.profile.wallet == gold_before_sale + sale_value)
	assert(reward_session.profile.equipmentByHero.ADVENTURER.is_empty())
	assert(reward_session.profile.equipmentByHero.WARRIOR.is_empty())
	reward_session.profile.merchant_inventory.AshBomb = 1
	reward_session.profile.equipmentByHero.ADVENTURER.Artifact1 = "AshBomb"
	app.screen._populate_shop_list()
	await process_frame
	await process_frame
	var merchant_source: Vector2 = app.screen.find_child("Artifact1", true, false).get_global_rect().get_center()
	var merchant_target: Vector2 = app.screen.rows.AshBomb.button.get_global_rect().get_center()
	_begin_drag(merchant_source, merchant_target)
	await process_frame
	assert(app.screen.preview_slot == "Inventory")
	_release_drag(merchant_target)
	await process_frame
	await process_frame
	assert(not reward_session.profile.equipmentByHero.ADVENTURER.has("Artifact1"))
	app.screen.back()
	reward_session.profile.merchant_inventory = {
		"MilitiaSword": 1, "IronIngot": 2, "AshBomb": 1, "HeavyRing": 1, "DragonHeartCore": 1, "AncienObjet": 2}
	app.screen.find_child("OpenProfile", true, false).pressed.emit()
	assert(app.screen.shop == "Profile" and app.screen.rows.size() == 6)
	app.screen.rows.AncienObjet.button.pressed.emit()
	assert(app.screen.detail.find_children("*", "Label", true, false).any(
		func(label): return "absent du catalogue" in label.text))
	app.screen.find_child("CloseItem", true, false).pressed.emit()
	var profile_search: LineEdit = app.screen.find_child("ShopSearch", true, false)
	profile_search.text = "introuvable"
	profile_search.text_changed.emit(profile_search.text)
	assert(app.screen.rows.is_empty())
	app.screen.find_child("Weapon", true, false).pressed.emit()
	assert(profile_search.text.is_empty() and app.screen.shop_filter == "Weapon"
		and app.screen.rows.size() == 1 and app.screen.rows.has("MilitiaSword"))
	await process_frame
	await process_frame
	var source: Vector2 = app.screen.rows.MilitiaSword.button.get_global_rect().get_center()
	var destination: Vector2 = app.screen.find_child("Weapon", true, false).get_global_rect().get_center()
	var base_damage: String = app.screen.find_child("StatDamageMin", true, false).text
	_begin_drag(source, destination)
	await process_frame
	assert(app.screen.preview_slot == "Weapon")
	assert(app.screen.find_child("StatsHeading", true, false).text == "Aperçu")
	assert(app.screen.find_child("StatDamageMin", true, false).text != base_damage)
	var preview_damage: Label = app.screen.find_child("StatDamageMin", true, false)
	var expected_color: Color = Color("64d98a") if int(preview_damage.text) > int(base_damage) else app.u.RED
	assert(preview_damage.get_theme_color("font_color") == expected_color)
	assert(not reward_session.profile.equipmentByHero.ADVENTURER.has("Weapon"))
	var move_away := InputEventMouseMotion.new()
	move_away.position = Vector2(1430, 890)
	move_away.relative = move_away.position - destination
	move_away.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(move_away, true)
	_release_drag(move_away.position)
	await process_frame
	assert(app.screen.find_child("StatDamageMin", true, false).text == base_damage)
	var previous_command: Dictionary = reward_session.last_command.duplicate(true)
	var invalid_target: Vector2 = app.screen.find_child("Armor", true, false).get_global_rect().get_center()
	_begin_drag(source, invalid_target)
	await process_frame
	assert(app.screen.preview_slot.is_empty())
	_release_drag(invalid_target)
	await process_frame
	assert(reward_session.last_command == previous_command)
	assert(not reward_session.profile.equipmentByHero.ADVENTURER.has("Weapon"))
	_begin_drag(source, destination)
	await process_frame
	_release_drag(destination)
	await process_frame
	await process_frame
	assert(reward_session.last_command.slot == "Weapon")
	assert(reward_session.profile.equipmentByHero.ADVENTURER.Weapon == "MilitiaSword")
	assert(app.screen.find_child("StatDamageMin", true, false).text != base_damage)
	source = app.screen.find_child("Weapon", true, false).get_global_rect().get_center()
	destination = app.screen.rows.MilitiaSword.button.get_global_rect().get_center()
	_begin_drag(source, destination)
	await process_frame
	assert(app.screen.preview_slot == "Inventory")
	_release_drag(destination)
	await process_frame
	await process_frame
	assert(reward_session.last_command.type == "unequip")
	assert(not reward_session.profile.equipmentByHero.ADVENTURER.has("Weapon"))
	app.screen.rows.MilitiaSword.button.pressed.emit()
	app.screen.find_child("Equip", true, false).pressed.emit()
	assert(app.screen.find_child("Equip", true, false).text == "Retirer")
	app.screen.find_child("Equip", true, false).pressed.emit()
	assert(not reward_session.profile.equipmentByHero.ADVENTURER.has("Weapon"))
	app.screen.find_child("CloseItem", true, false).pressed.emit()
	reward_session.profile.equipmentByHero.ADVENTURER = {"Artifact3": "AshBomb"}
	app.screen._select_item("HeavyRing")
	assert(not app.screen.find_child("Equip", true, false).disabled)
	app.screen.find_child("CloseItem", true, false).pressed.emit()
	reward_session.profile.equipmentByHero.ADVENTURER = {"Artifact1": "AshBomb"}
	app.screen._refresh_shop()
	app.screen.find_child("Artifact1", true, false).pressed.emit()
	assert(app.screen.shop_filter == "Artifact" and app.screen.rows.has("AshBomb")
		and app.screen.rows.has("DragonHeartCore"))
	await process_frame
	await process_frame
	source = app.screen.rows.HeavyRing.button.get_global_rect().get_center()
	destination = app.screen.find_child("Artifact1", true, false).get_global_rect().get_center()
	var base_dodge: String = app.screen.find_child("StatDodge", true, false).text
	_begin_drag(source, destination)
	await process_frame
	assert(app.screen.preview_slot == "Artifact1")
	assert(app.screen.find_child("StatDodge", true, false).text != base_dodge)
	assert(app.screen.find_child("StatDodge", true, false).get_theme_color("font_color") == app.u.RED)
	assert(app.screen.find_child("StatStun", true, false).get_theme_color("font_color") == Color("64d98a"))
	assert(reward_session.profile.equipmentByHero.ADVENTURER.Artifact1 == "AshBomb")
	_release_drag(destination)
	await process_frame
	await process_frame
	assert(reward_session.last_command.slot == "Artifact1")
	assert(reward_session.profile.equipmentByHero.ADVENTURER.Artifact1 == "HeavyRing")
	assert(reward_session.profile.merchant_inventory.AshBomb == 1)
	app.screen.rows.DragonHeartCore.button.pressed.emit()
	assert(not app.screen.find_child("Equip", true, false))
	app.screen.back()
	app.nakama.profile.heroes.erase("WARRIOR")
	assert(not app.screen.find_child("Tavern", true, false).disabled)
	app.screen.find_child("Tavern", true, false).pressed.emit()
	assert(app.screen.name == "Adventure" and not app.overlay.visible)
	assert(not app.screen.find_children("*", "Button", true, false).any(func(button): return button.text == "Annuler"))
	assert(not app.screen.find_children("*", "Label", true, false).any(
		func(label): return "V3" in label.text))
	assert(app.screen._progress_summary().crafted.weapon == 1)
	assert(app.screen.dungeon_choice.item_count == 11)
	var popup: PopupMenu = app.screen.dungeon_choice.get_popup()
	assert(popup.get_theme_icon("radio_checked") == app.u.DROPDOWN_CHECK)
	assert(popup.get_theme_icon("radio_unchecked_disabled") == app.u.DROPDOWN_LOCK)
	assert(popup.get_theme_icon("radio_unchecked").get_width() == 1)
	var dropdown: OptionButton = app.screen.dungeon_choice
	var hover: StyleBox = dropdown.get_theme_stylebox("hover")
	var hover_pressed: StyleBox = dropdown.get_theme_stylebox("hover_pressed")
	assert(hover.get_margin(SIDE_LEFT) == hover_pressed.get_margin(SIDE_LEFT))
	assert(hover.get_margin(SIDE_RIGHT) == hover_pressed.get_margin(SIDE_RIGHT))
	assert(not app.screen.dungeon_choice.is_item_disabled(0))
	for index in range(1, 11):
		assert(app.screen.dungeon_choice.is_item_disabled(index))
	var tooltip: String = app.screen.dungeon_choice.get_popup().get_item_tooltip(1)
	assert("Complete D01" in tooltip and "20 Slimes" in tooltip)

	var transport := FakeTransport.new()
	transport.uid = account_id
	root.add_child(transport)
	var relay = app.screen.client
	relay.stop()
	relay.start(transport)
	app.screen.dungeon_choice.select(1)
	if app.screen.dungeon_choice.selected == 1:
		app.screen.search_button.pressed.emit()
		assert(transport.writes.is_empty() and "verrouillé" in app.screen.get_node("Status").text)
	app.screen.dungeon_choice.select(0)
	transport.available = false
	app.screen.search_button.pressed.emit()
	assert(transport.writes.is_empty() and "indisponible" in app.screen.get_node("Status").text)
	transport.available = true
	app.screen.search_button.pressed.emit()
	assert(transport.writes[-1] == {"type": "join", "dungeon": "dungeon_01"})
	assert("refusé" in app.screen.get_node("Status").text and not app.screen.search_button.disabled)
	app.screen.search_button.pressed.emit()
	var selection_players := []
	for index in range(4):
		selection_players.append({"userId": account_id if index == 0 else "other-%d" % index,
			"username": "Joueur %d" % index, "hero": "ADVENTURER",
			"ready": index == 1})
	relay.match_id = "test-match"
	relay.state_received.emit({"room": 0, "dungeon": "dungeon_01", "players": [selection_players[0]],
		"leader": account_id, "phase": "selection", "selectionRemainingMs": 19000})
	assert(app.screen.dynamic.find_children("*", "Label", true, false).any(
		func(label): return label.text == "Chef du groupe"))
	app.screen.dynamic.get_node("StartSolo").pressed.emit()
	assert(_sent(relay, transport).type == "start_solo")
	relay.state_received.emit({"room": 0, "dungeon": "dungeon_01", "players": selection_players,
		"enemies": [], "log": [], "phase": "selection", "currentTurn": "", "selectionRemainingMs": 19000})
	assert(not app.screen.dungeon_choice.visible and not app.screen.search_button.visible)
	assert(app.screen.dynamic.find_children("*", "Label", true, false).any(
		func(label): return label.text == "Choisissez votre héros"))
	var labels: Array = app.screen.dynamic.find_children("*", "Label", true, false)
	assert(labels.any(func(label): return label.text == "Équipe · 4/4"))
	assert(labels.any(func(label): return label.text == "Joueur 0 (vous)"))
	assert(labels.any(func(label): return label.text == "Joueur 1"))
	assert(labels.any(func(label): return label.text == "Aventurier"))
	assert(labels.any(func(label): return label.text == "Ready"))
	assert(not app.screen.dynamic.get_node("HeroADVENTURER").disabled)
	assert(app.screen.dynamic.get_node("HeroWARRIOR").disabled)
	assert(app.screen.dynamic.get_node("HeroMAGE").disabled)
	assert(app.screen.dynamic.get_node("SelectionCountdown").text == "Temps restant : 19 s")
	assert(not app.screen.dynamic.has_node("StartSolo"))
	app.screen.dynamic.get_node("HeroADVENTURER").pressed.emit()
	var action: Variant = _sent(relay, transport)
	assert(not action.has("actor") and action.type == "select" and action.hero == "ADVENTURER")
	app.screen.dynamic.get_node("Ready").pressed.emit()
	action = _sent(relay, transport)
	assert(action.type == "ready")

	var engine := Expedition.new()
	assert(engine.start([{"userId": account_id, "username": "Joueur"},
		{"userId": "other-1", "username": "Allié"}], "dungeon_01", 123))
	assert(engine.choose_hero("other-1", "MAGE"))
	engine.finish_selection()
	var combat: Dictionary = engine.snapshot()
	combat.currentTurn = "P:" + account_id
	if combat.enemies.size() == 1:
		var second: Dictionary = combat.enemies[0].duplicate(true)
		second.id = "test-enemy-2"
		combat.enemies.append(second)
	combat.runLoot = [{"type": "Resource", "id": "resource_1", "value": 12, "room": 1}]
	relay.state_received.emit(combat)
	assert(app.screen.get_node("Background").texture != null)
	var hero = app.screen.dynamic.get_node("Hero0") if combat.players[0].userId == account_id \
		else app.screen.dynamic.get_node("Hero1")
	var ally = app.screen.dynamic.get_node("Hero1") if combat.players[0].userId == account_id \
		else app.screen.dynamic.get_node("Hero0")
	assert(hero.sprite.texture.resource_path.ends_with("Adventurer.png"))
	assert(ally.sprite.texture.resource_path.ends_with("Sorcerer.png"))
	assert("Portrait provisoire" not in hero.target.tooltip_text)
	assert("Vitesse : %d" % int(combat.players[0].stats.Speed) in
		app.screen.dynamic.get_node("Hero0").target.tooltip_text)
	assert(hero.hp_caption.text == "%d / %d PV" % [hero.max_hp, hero.max_hp])
	assert(is_equal_approx(hero.sprite.position.y + hero.sprite.size.y,
		hero.size.y - 60.0 - 6.0))
	hero.target.pressed.emit()
	assert(hero.target.disabled and not app.overlay.visible)
	app.screen.dynamic.get_node("Inventory").pressed.emit()
	assert(app.overlay.visible and app.overlay.has_node("TreasureInventory"))
	app.close_modal()
	var enemy = app.screen.dynamic.get_node("Enemy0")
	assert(enemy.sprite.texture != null and not enemy.target.disabled)
	enemy.target.pressed.emit()
	action = _sent(relay, transport)
	assert(action.type == "attack" and action.target == combat.enemies[0].id)
	app.screen.dynamic.get_node("Enemy1").target.pressed.emit()
	action = _sent(relay, transport)
	assert(action.type == "attack" and action.target == combat.enemies[1].id)
	app.screen.shortcut(KEY_1)
	action = _sent(relay, transport)
	assert(action.type == "attack" and action.target == combat.enemies[0].id)
	var own_index := 0 if combat.players[0].userId == account_id else 1
	var ally_index := 1 - own_index
	combat.players[own_index].ability = "healing_potion"
	combat.players[ally_index].hp -= 1
	relay.state_received.emit(combat)
	await _wait_for_battle_state(app.screen)
	var buttons: Array = app.screen.dynamic.find_children("*", "Button", true, false)
	buttons.filter(func(button): return button.text == "Soigner Allié")[0].pressed.emit()
	action = _sent(relay, transport)
	assert(action.type == "potion" and action.target == "other-1")
	combat.players[own_index].ability = "bodyguard"
	relay.state_received.emit(combat)
	buttons = app.screen.dynamic.find_children("*", "Button", true, false)
	buttons.filter(func(button): return button.text == "Protéger Allié")[0].pressed.emit()
	action = _sent(relay, transport)
	assert(action.type == "bodyguard" and action.target == "other-1")
	combat.players[own_index].bodyguardUsed = true
	relay.state_received.emit(combat)
	assert(not app.screen.dynamic.find_children("*", "Button", true, false).any(
		func(button): return button.text == "Protéger Allié"))
	combat.players[own_index].ability = "reanimate"
	relay.state_received.emit(combat)
	buttons = app.screen.dynamic.find_children("*", "Button", true, false)
	buttons.filter(func(button): return button.text == "Réanimer")[0].pressed.emit()
	action = _sent(relay, transport)
	assert(action.type == "reanimate")
	app.screen.shortcut(KEY_I)
	assert(app.overlay.visible)
	var inventory = app.overlay.get_node("TreasureInventory")
	var inventory_labels: Array = inventory.find_children("*", "Label", true, false).map(func(label): return label.text)
	assert(inventory_labels.has("Resource 1 · salle 1") and inventory_labels.has("Ressource × 1")
		and not inventory_labels.has("12 or"))
	combat.runLoot.append({"type": "Treasure", "id": "treasure_1", "value": 30, "room": 1})
	relay.state_received.emit(combat)
	inventory = app.overlay.get_node("TreasureInventory")
	inventory_labels = inventory.find_children("*", "Label", true, false).map(func(label): return label.text)
	assert(inventory_labels.has("Trésor · salle 1") and inventory_labels.has("30 or"))
	assert(inventory_labels.has("Resource 1 · salle 1") and not inventory_labels.has("12 or"))
	combat.runLoot.append({"type": "Treasure", "id": "treasure_2", "value": 35, "room": 2})
	relay.state_received.emit(combat)
	inventory = app.overlay.get_node("TreasureInventory")
	inventory_labels = inventory.find_children("*", "Label", true, false).map(func(label): return label.text)
	assert(inventory_labels.has("Trésor · salle 2") and inventory_labels.has("35 or"))
	app.close_modal()
	combat.currentTurn = "P:other-1"
	combat.enemies[1].hp = 0
	relay.state_received.emit(combat)
	await _wait_for_battle_state(app.screen)
	assert(app.screen.dynamic.get_node("Enemy0").target.disabled)
	assert(app.screen.dynamic.get_node("Enemy1").target.disabled
		and app.screen.dynamic.get_node("Enemy1").hp_caption.text == "Vaincu")
	assert(app.screen.dynamic.find_children("*", "Label", true, false).any(
		func(label): return label.text == "En attente de Allié"))
	var event_state: Dictionary = combat.duplicate(true)
	event_state.players[ally_index].stunEvents = 1
	event_state.players[ally_index].pendingStun = false
	relay.state_received.emit(event_state)
	await _wait_for_battle_state(app.screen)
	assert(app.screen.event_layer.find_children("StunNotice", "Label", false, false).size() == 1)
	relay.state_received.emit(event_state)
	await _wait_for_battle_state(app.screen)
	assert(app.screen.event_layer.find_children("StunNotice", "Label", false, false).size() == 1)
	var animated: bool = app.u.animated
	app.u.animated = false
	event_state.players[own_index].dead = true
	event_state.players[own_index].hp = 0
	relay.state_received.emit(event_state)
	await _wait_for_battle_state(app.screen)
	assert(app.screen.event_layer.has_node("DeathBanner"))
	await create_timer(2.8).timeout
	assert(not app.screen.event_layer.has_node("DeathBanner"))
	app.u.animated = animated
	var write_count: int = transport.writes.size()
	app.screen.shortcut(KEY_1)
	assert(transport.writes.size() == write_count)
	combat.phase = "reward"
	combat.leader = account_id
	combat.escapeVotes = {"other-1": true}
	relay.state_received.emit(combat)
	assert(app.screen.dynamic.get_node("Enemy0").target.disabled)
	app.screen.dynamic.get_node("NextRoom").pressed.emit()
	action = _sent(relay, transport)
	assert(action.type == "next_room")
	app.screen.dynamic.get_node("ContinueVote").pressed.emit()
	action = _sent(relay, transport)
	assert(action.type == "continue")
	app.screen.dynamic.get_node("EscapeVote").pressed.emit()
	action = _sent(relay, transport)
	assert(action.type == "escape")

	var mapped: Dictionary = combat.duplicate(true)
	mapped.map = [
		{"id": 0.0, "x": 0, "y": 0, "width": 5, "height": 4, "neighbors": [1.0], "cleared": true},
		{"id": 1.0, "x": 10, "y": 0, "width": 5, "height": 4, "neighbors": [0.0, 2.0], "cleared": false,
			"difficulty": "faible", "density": "peu nombreux", "treasure": "ordinaire"},
		{"id": 2.0, "x": 20, "y": 0, "width": 5, "height": 4, "neighbors": [1.0], "cleared": false,
			"difficulty": "élevée", "density": "nombreux", "treasure": "rare"},
	]
	mapped.currentRoom = 0.0
	mapped.bossRoom = 2.0
	mapped.escapeVotes = {}
	relay.state_received.emit(mapped)
	await _wait_for_battle_state(app.screen)
	app.screen.shortcut(KEY_M)
	await process_frame
	var dungeon_map = app.overlay.get_node("DungeonMapPanel/Map")
	assert(dungeon_map.is_locked(2))
	dungeon_map.room_selected.emit(1)
	var move: Button = app.overlay.get_node("DungeonMapPanel").find_children("*", "Button", false, false).filter(
		func(button): return button.text == "Aller dans cette salle")[0]
	assert(not move.disabled)
	move.pressed.emit()
	assert(_sent(relay, transport).target == "1")
	mapped.currentRoom = 1.0
	mapped.room += 1
	mapped.phase = "combat"
	relay.state_received.emit(mapped)
	await _wait_for_battle_state(app.screen)
	app.screen.shortcut(KEY_M)
	await process_frame
	mapped.phase = "reward"
	mapped.map[1].cleared = true
	relay.state_received.emit(mapped)
	await _wait_for_battle_state(app.screen)
	await process_frame
	dungeon_map = app.overlay.get_node("DungeonMapPanel/Map")
	assert(not dungeon_map.is_locked(2))
	dungeon_map.room_selected.emit(2)
	move = app.overlay.get_node("DungeonMapPanel").find_children("*", "Button", false, false).filter(
		func(button): return button.text == "Aller dans cette salle")[0]
	assert(not move.disabled)
	move.pressed.emit()
	assert(_sent(relay, transport).target == "2")

	var four := Expedition.new()
	assert(four.start([{"userId": account_id}, {"userId": "other-1"},
		{"userId": "other-2"}, {"userId": "other-3"}], "dungeon_01", 456))
	four.finish_selection()
	relay.state_received.emit(four.snapshot())
	for index in range(4):
		var member = app.screen.dynamic.get_node("Hero%d" % index)
		assert(member.sprite.texture != null and member.sprite.position.y >= 0)
		assert(is_equal_approx(member.sprite.position.y + member.sprite.size.y,
			member.size.y - 60.0 - 6.0))
	assert(app.screen.dynamic.get_node("Hero0").position.y < app.screen.dynamic.get_node("Hero2").position.y)

	var participants := []
	for index in range(4):
		participants.append({"userId": account_id if index == 0 else "other-%d" % index,
			"hero": "WARRIOR", "hp": 10, "maxHp": 10, "dead": false,
			"kills": {"SLIME": 20} if index == 0 else {}})
	relay.match_id = "test-match"
	reward_session.profile.merge({"wallet": 17, "completed": {"D01": true}, "kills": {"SLIME": 20}}, true)
	relay.state_received.emit({"runId": "test-run", "room": 8, "dungeon": "dungeon_01", "players": participants,
		"enemies": [], "log": [], "phase": "ended", "leader": account_id, "currentTurn": "", "endReason": "victory",
		"rewards": {account_id: 17}, "runLoot": [{"type": "Treasure", "room": 1, "value": 70}]})
	assert(app.screen._reward_amount == 17 and app.store.gold() == 17)
	app.screen.dynamic.get_node("Inventory").pressed.emit()
	assert(app.overlay.visible and app.overlay.has_node("TreasureInventory"))
	app.close_modal()
	for party_size in [1, 4]:
		var fallen := participants.slice(0, party_size, 1, true)
		for player in fallen:
			player.dead = true
			player.hp = 0
		relay.state_received.emit({"runId": "defeat-%d" % party_size, "room": 1, "dungeon": "dungeon_01",
			"players": fallen, "enemies": [], "log": [], "phase": "ended", "leader": account_id, "currentTurn": "",
			"endReason": "team_wipe", "rewards": {account_id: 0}})
		var expected := "You have fallen." if party_size == 1 else "Your party has fallen."
		assert(app.screen.dynamic.find_children("*", "Label", true, false).any(
			func(label): return label.text == expected))
	app.screen.leave()
	transport.free()
	assert(app.screen.name == "Lobby")
	assert(app.screen.find_child("Balance", true, false).text == "17 or")
	app.screen.back()
	_assert_multiplayer_menu(app.screen)
	app.screen.get_node("Multiplayer").pressed.emit()
	await process_frame
	assert(app.screen.name == "Lobby" and not app.overlay.visible)
	app.screen.find_child("Tavern", true, false).pressed.emit()
	assert(app.screen.name == "Adventure" and not app.overlay.visible)
	assert(not app.screen.dungeon_choice.is_item_disabled(1))
	assert(app.screen.dungeon_choice.is_item_disabled(2))
	app.screen.leave()
	app.store.detach()
	app.home()
	assert(app.screen.get_node("Profile").text == "Connexion requise")
	_assert_multiplayer_menu(app.screen)
	app.screen.get_node("Profile").pressed.emit()
	await process_frame
	assert(app.overlay.visible)
	app.nakama.authenticated.emit()
	app.close_modal()
	app.screen.get_node("Multiplayer").pressed.emit()
	assert(app.screen.name == "Lobby" and not app.overlay.visible)
	var file: String = app.dungeon_progress_directory.path_join(account_id + ".json")
	app.free()
	assert(not FileAccess.file_exists(file))
	print("OK — connexion, lobby et accès à l'expédition")
	quit(0)


func _wait_for_battle_state(screen) -> void:
	var frames := 0
	while screen._processing_state_queue:
		frames += 1
		assert(frames < 180)
		await process_frame


func _begin_drag(source: Vector2, target: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.position = source
	press.button_index = MOUSE_BUTTON_LEFT
	press.button_mask = MOUSE_BUTTON_MASK_LEFT
	press.pressed = true
	root.push_input(press, true)
	for step in [0.5, 1.0]:
		var move := InputEventMouseMotion.new()
		move.position = source.lerp(target, step)
		move.relative = (target - source) * 0.5
		move.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(move, true)


func _release_drag(target: Vector2) -> void:
	var release := InputEventMouseButton.new()
	release.position = target
	release.button_index = MOUSE_BUTTON_LEFT
	root.push_input(release, true)


func _assert_multiplayer_menu(home: Control) -> void:
	assert(home.get_node("Multiplayer").visible)
	assert(home.get_node("Multiplayer").text == "Enter in the univers")
	for name in ["NewGame", "History", "Tutorial"]:
		var button: Button = home.get_node(name)
		assert(not button.visible and button.pressed.get_connections().is_empty())


func _sent(client, transport) -> Dictionary:
	client._process(0.0)
	return transport.writes[-1]
