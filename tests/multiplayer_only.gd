extends SceneTree

const Main = preload("res://main.tscn")
const AccountStore = preload("res://core/account_store.gd")
const Store = preload("res://core/store.gd")
const Expedition = preload("res://core/expedition_v3.gd")


class FakeClient extends Node:
	signal message_received(message: Dictionary)
	signal disconnected(reason: String)
	signal failed(reason: String)
	var logins := []
	var messages := []

	func login(email: String, password: String, nickname: String, register: bool, starters: Dictionary, link_itch := false) -> void:
		logins.append({"email": email, "password": password, "nickname": nickname,
			"register": register, "starters": starters, "link_itch": link_itch})

	func send(message: Dictionary) -> void:
		messages.append(message.duplicate(true))


class FakeTransport extends Node:
	signal packet_received(packet: Dictionary)
	var uid := "player-0"
	var adventure_request_cid := ""
	var adventure_request_counter := 0
	var writes: Array = []
	var available := true

	func is_socket_ready() -> bool:
		return available

	func write(packet: Dictionary) -> void:
		writes.append(packet.duplicate(true))


class FakeRewardSession extends RefCounted:
	signal finish_save
	var username := "Joueur"
	var profile: Dictionary
	var adventures := {}
	var saves := 0
	var fail_save := false
	var wait_for_save := false

	func save_profile(_batch: Dictionary) -> bool:
		saves += 1
		if wait_for_save:
			await finish_save
		return not fail_save

	func accept_profile_conflict() -> String:
		return ""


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
	var online = app.overlay.get_child(0)
	assert(online.email != null and not online.local)
	assert(not online.panel.find_children("*", "Button", true, false).any(
		func(button): return button.text == "Serveur local"))
	online._disconnect_signals()
	var client := FakeClient.new()
	root.add_child(client)
	online.client = client
	var signup: Array = online.panel.find_children("*", "Button", true, false).filter(
		func(button): return button.text == "Créer un compte")
	assert(signup.size() == 1)
	signup[0].pressed.emit()
	assert(online.username.visible and online.panel.find_children("*", "OptionButton", true, false).is_empty())
	online.email.text = "joueur@example.invalid"
	online.password.text = "fixture-password"
	online.username.text = "Joueur"
	online._authenticate(true)
	assert(client.logins.size() == 1 and client.logins[0].register)
	assert(client.logins[0].starters == Store.DEFAULT_STARTERS)
	assert(online.password.text.is_empty())
	var login_tab: Array = online.panel.find_children("*", "Button", true, false).filter(
		func(button): return button.text == "Connexion")
	assert(login_tab.size() == 1)
	login_tab[0].pressed.emit()
	online.password.text = "fixture-password"
	online._authenticate(false)
	assert(client.logins.size() == 2 and not client.logins[1].register)
	assert(client.logins[1].starters.is_empty())
	app.itch_link_pending = true
	online.password.text = "fixture-password"
	online._authenticate(false)
	assert(client.logins.size() == 3 and client.logins[2].link_itch)
	app.itch_link_pending = false

	online.local = true
	online._local_login()
	assert(online.panel.find_children("*", "OptionButton", true, false).is_empty())
	online.username.text = "Joueur"
	online.password.text = "fixture-password"
	online.login_mode = "register"
	online._connected()
	assert(client.messages.size() == 1 and client.messages[0].starters == Store.DEFAULT_STARTERS)
	assert(online.password.text.is_empty())
	online.password.text = "fixture-password"
	online.login_mode = "login"
	online._connected()
	assert(client.messages.size() == 2 and not client.messages[1].has("starters"))

	online.local = false
	online.client = null
	client.free()
	online._use_server(false)
	app.nakama.username = "Joueur"
	app.nakama.uid = account_id
	app.nakama.profile = {"wallet": 0, "best_floor": 0, "run": {}, "solo": {}}
	app.nakama.authenticated.emit()
	app.nakama._welcome()
	assert(app.screen.name == "Lobby" and not app.overlay.visible)
	var reward_session := FakeRewardSession.new()
	reward_session.profile = app.nakama.profile
	app.store.attach(reward_session)
	for id in ["Blacksmith", "BlackMarket", "Merchant"]:
		assert(not app.screen.find_child(id, true, false).disabled)
		app.screen.find_child(id, true, false).pressed.emit()
		assert(app.screen.shop == id)
		var resource: String = {"Blacksmith": "IronIngot", "BlackMarket": "SoulFragment", "Merchant": "Cloth"}[id]
		app.screen._select_item(resource)
		assert(not app.screen.find_child("Buy", true, false).disabled)
		if id == "Blacksmith":
			app.screen._select_item("MilitiaSword")
			assert(app.screen.find_child("Buy", true, false).disabled)
			reward_session.profile.wallet = 20
			reward_session.profile.merchant_inventory = {"IronIngot": 2}
			app.screen._select_item("MilitiaSword")
			var craft: Button = app.screen.find_child("Buy", true, false)
			assert(not craft.disabled and craft.text == "Fabriquer")
			craft.pressed.emit()
			assert(reward_session.profile.wallet == 0)
			app.screen._toggle_owned()
			app.screen._select_item("MilitiaSword")
			app.screen.find_child("Equip", true, false).pressed.emit()
			assert(reward_session.profile.equipment.Weapon == "MilitiaSword")
			app.screen.find_child("Equip", true, false).pressed.emit()
			assert(reward_session.profile.equipment.is_empty())
			reward_session.saves = 0
		app.screen.back()
	assert(not app.screen.find_child("Tavern", true, false).disabled)
	app.screen.find_child("Tavern", true, false).pressed.emit()
	assert(app.screen.name == "Adventure" and not app.overlay.visible)
	assert(not app.screen.find_children("*", "Label", true, false).any(
		func(label): return "V3" in label.text))
	assert(app.screen._progress_summary().crafted.weapon == 1)
	assert(app.screen.dungeon_choice.item_count == 11)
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
	assert(transport.writes[-1].match_create.name == "bas-lobby2-dungeon_01-0")
	transport.packet_received.emit({"cid": "adventure:1", "error": {}})
	assert("refusé" in app.screen.get_node("Status").text and not app.screen.search_button.disabled)
	app.screen.search_button.pressed.emit()
	var selection_players := []
	for index in range(4):
		selection_players.append({"userId": account_id if index == 0 else "other-%d" % index,
			"username": "Joueur %d" % index, "hero": "ADVENTURER",
			"ready": index == 1})
	relay.state_received.emit({"room": 0, "dungeon": "dungeon_01", "players": selection_players,
		"enemies": [], "log": [], "phase": "selection", "currentTurn": "", "selectionRemainingMs": 19000})
	assert(not app.screen.dungeon_choice.visible and not app.screen.search_button.visible
		and not app.screen.cancel_button.visible)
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
	relay._started = true
	relay._host_id = "other-1"
	relay._sessions = {"other-1": {"user_id": "other-1", "session_id": "host-session"}}
	relay.match_id = "test-match"
	app.screen.dynamic.get_node("HeroADVENTURER").pressed.emit()
	var action: Variant = JSON.parse_string(Marshalls.base64_to_utf8(transport.writes[-1].match_data_send.data))
	assert(action.actor == account_id and action.action.type == "select" and action.action.hero == "ADVENTURER")
	app.screen.dynamic.get_node("Ready").pressed.emit()
	action = JSON.parse_string(Marshalls.base64_to_utf8(transport.writes[-1].match_data_send.data))
	assert(action.action.type == "ready")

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
	assert(hero.sprite.texture.resource_path.ends_with("Warrior.png"))
	assert(ally.sprite.texture.resource_path.ends_with("Sorcerer.png"))
	assert("Portrait provisoire" in hero.target.tooltip_text)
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
	action = JSON.parse_string(Marshalls.base64_to_utf8(transport.writes[-1].match_data_send.data))
	assert(action.action.type == "attack" and action.action.target == combat.enemies[0].id)
	app.screen.dynamic.get_node("Enemy1").target.pressed.emit()
	action = JSON.parse_string(Marshalls.base64_to_utf8(transport.writes[-1].match_data_send.data))
	assert(action.action.type == "attack" and action.action.target == combat.enemies[1].id)
	app.screen.shortcut(KEY_1)
	action = JSON.parse_string(Marshalls.base64_to_utf8(transport.writes[-1].match_data_send.data))
	assert(action.action.type == "attack" and action.action.target == combat.enemies[0].id)
	var own_index := 0 if combat.players[0].userId == account_id else 1
	var ally_index := 1 - own_index
	combat.players[own_index].ability = "healing_potion"
	combat.players[ally_index].hp -= 1
	relay.state_received.emit(combat)
	await _wait_for_battle_state(app.screen)
	var buttons: Array = app.screen.dynamic.find_children("*", "Button", true, false)
	buttons.filter(func(button): return button.text == "Soigner Allié")[0].pressed.emit()
	action = JSON.parse_string(Marshalls.base64_to_utf8(transport.writes[-1].match_data_send.data))
	assert(action.action.type == "potion" and action.action.target == "other-1")
	combat.players[own_index].ability = "bodyguard"
	relay.state_received.emit(combat)
	buttons = app.screen.dynamic.find_children("*", "Button", true, false)
	buttons.filter(func(button): return button.text == "Protéger Allié")[0].pressed.emit()
	action = JSON.parse_string(Marshalls.base64_to_utf8(transport.writes[-1].match_data_send.data))
	assert(action.action.type == "bodyguard" and action.action.target == "other-1")
	combat.players[own_index].bodyguardUsed = true
	relay.state_received.emit(combat)
	assert(not app.screen.dynamic.find_children("*", "Button", true, false).any(
		func(button): return button.text == "Protéger Allié"))
	combat.players[own_index].ability = "reanimate"
	relay.state_received.emit(combat)
	buttons = app.screen.dynamic.find_children("*", "Button", true, false)
	buttons.filter(func(button): return button.text == "Réanimer")[0].pressed.emit()
	action = JSON.parse_string(Marshalls.base64_to_utf8(transport.writes[-1].match_data_send.data))
	assert(action.action.type == "reanimate")
	app.screen.shortcut(KEY_I)
	assert(app.overlay.visible)
	var inventory = app.overlay.get_node("TreasureInventory")
	var inventory_labels: Array = inventory.find_children("*", "Label", true, false).map(func(label): return label.text)
	assert(inventory_labels.has("Aucun trésor pour le moment.") and not inventory_labels.has("12 or"))
	combat.runLoot.append({"type": "Treasure", "id": "treasure_1", "value": 30, "room": 1})
	relay.state_received.emit(combat)
	inventory = app.overlay.get_node("TreasureInventory")
	inventory_labels = inventory.find_children("*", "Label", true, false).map(func(label): return label.text)
	assert(inventory_labels.has("Trésor · salle 1") and inventory_labels.has("30 or"))
	assert(not inventory_labels.any(func(text): return "resource" in text.to_lower() or "12 or" in text))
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
	var write_count: int = transport.writes.size()
	app.screen.shortcut(KEY_1)
	assert(transport.writes.size() == write_count)
	combat.phase = "reward"
	combat.leader = account_id
	combat.escapeVotes = {"other-1": true}
	relay.state_received.emit(combat)
	assert(app.screen.dynamic.get_node("Enemy0").target.disabled)
	app.screen.dynamic.get_node("NextRoom").pressed.emit()
	action = JSON.parse_string(Marshalls.base64_to_utf8(transport.writes[-1].match_data_send.data))
	assert(action.action.type == "next_room")
	app.screen.dynamic.get_node("ContinueVote").pressed.emit()
	action = JSON.parse_string(Marshalls.base64_to_utf8(transport.writes[-1].match_data_send.data))
	assert(action.action.type == "continue")
	app.screen.dynamic.get_node("EscapeVote").pressed.emit()
	action = JSON.parse_string(Marshalls.base64_to_utf8(transport.writes[-1].match_data_send.data))
	assert(action.action.type == "escape")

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
	var progress_path: String = app.screen.progress.path
	app.screen.progress.path = ""
	reward_session.fail_save = true
	reward_session.wait_for_save = true
	relay.state_received.emit({"runId": "test-run", "room": 8, "dungeon": "dungeon_01", "players": participants,
		"enemies": [], "log": [], "phase": "ended", "currentTurn": "", "endReason": "victory",
		"runLoot": [{"type": "Treasure", "room": 1, "value": 70}]})
	assert(app.screen._reward_pending)
	app.screen.leave()
	assert(app.screen.name == "Adventure" and not app.overlay.visible)
	reward_session.wait_for_save = false
	reward_session.finish_save.emit()
	assert(reward_session.profile.wallet == 0 and not reward_session.profile.has("expedition_rewards"))
	assert(app.screen.dynamic.has_node("RetryReward"))
	app.screen.leave()
	assert(app.overlay.visible and app.screen.name == "Adventure")
	app.close_modal()
	reward_session.fail_save = false
	app.screen.dynamic.get_node("RetryReward").pressed.emit()
	assert(reward_session.profile.wallet == 17 and reward_session.profile.expedition_rewards["test-run"] == 17)
	assert(reward_session.saves == 2)
	assert(not app.screen.progress_error.is_empty())
	app.screen.dynamic.get_node("Inventory").pressed.emit()
	assert(app.overlay.visible and app.overlay.has_node("TreasureInventory"))
	app.close_modal()
	app.screen._connection_lost()
	assert("Connexion perdue" in app.screen.get_node("Status").text)
	app.screen.progress.path = progress_path
	var retry: Button = app.screen.dynamic.get_node("RetrySave")
	assert(not retry.disabled)
	retry.pressed.emit()
	assert(app.screen.progress_error.is_empty())
	assert(app.screen.progress.summary().treasureGold == 17 and reward_session.saves == 2)
	assert(app.screen.dynamic.find_children("*", "Button", true, false).all(
		func(button): return button.disabled))
	app.screen.leave()
	assert(transport.writes[-1].match_leave.match_id == "test-match")
	assert(not transport.packet_received.is_connected(relay._packet))
	assert(app.screen.name == "Adventure" and "Taverne" in app.screen.get_node("Title").text)
	assert(not app.store.is_guest())
	assert(not app.screen.dungeon_choice.is_item_disabled(1))
	assert(app.screen.dungeon_choice.is_item_disabled(2))
	relay = app.screen.client
	relay.stop()
	relay.start(transport)
	relay.match_id = "selection-match"
	relay.state_received.emit({"room": 0, "dungeon": "dungeon_01", "players": selection_players,
		"enemies": [], "log": [], "phase": "selection", "currentTurn": "", "selectionRemainingMs": 19000})
	app.screen.back()
	assert(transport.writes[-1].match_leave.match_id == "selection-match")
	assert(app.screen.name == "Adventure" and app.screen.dungeon_choice.visible)
	relay = app.screen.client
	relay.stop()
	relay.start(transport)
	relay.match_id = "combat-match"
	combat.phase = "combat"
	combat.currentTurn = "P:" + account_id
	relay.state_received.emit(combat)
	app.screen.leave()
	assert(transport.writes[-1].match_leave.match_id == "combat-match")
	assert(app.screen.name == "Adventure" and app.screen.dungeon_choice.visible)
	transport.free()
	app.screen.back()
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
	app.nakama._welcome()
	assert(app.screen.name == "Lobby" and not app.overlay.visible)
	var file: String = app.dungeon_progress_directory.path_join(account_id + ".json")
	app.free()
	assert(DirAccess.remove_absolute(ProjectSettings.globalize_path(file)) == OK)
	print("OK — connexion, lobby et accès à l'expédition")
	quit(0)


func _wait_for_battle_state(screen) -> void:
	var frames := 0
	while screen._processing_state_queue:
		frames += 1
		assert(frames < 180)
		await process_frame


func _assert_multiplayer_menu(home: Control) -> void:
	assert(home.get_node("Multiplayer").visible)
	assert(home.get_node("Multiplayer").text == "Enter in the univers")
	for name in ["NewGame", "History", "Tutorial"]:
		var button: Button = home.get_node(name)
		assert(not button.visible and button.pressed.get_connections().is_empty())
