extends SceneTree

const Client = preload("res://network/client.gd")
const PASSWORD := "TestPassword123"

var clients := {}
var inbox := {}
var url := ""


func _initialize() -> void:
	_run.call_deferred()


func _client(id: String) -> void:
	var client := Client.new()
	clients[id] = client
	inbox[id] = []
	root.add_child(client)
	client.message_received.connect(func(message): inbox[id].append(message))
	assert(client.connect_to_server(url))


func _open(id: String) -> void:
	var until := Time.get_ticks_msec() + 5000
	while clients[id].socket != null and clients[id].socket.get_ready_state() != WebSocketPeer.STATE_OPEN \
			and Time.get_ticks_msec() < until:
		await create_timer(0.02).timeout
	assert(clients[id].socket != null and clients[id].socket.get_ready_state() == WebSocketPeer.STATE_OPEN)


func _next(id: String, type: String) -> Dictionary:
	var until := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < until:
		for message in inbox[id]:
			if message.type == type:
				inbox[id].erase(message)
				return message
		await create_timer(0.02).timeout
	push_error("Réponse %s absente pour %s." % [type, id])
	return {}


func _run() -> void:
	create_timer(120.0).timeout.connect(func(): quit(1))
	var verify_account := ""
	var verify_wallet := -1
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--url="):
			url = argument.trim_prefix("--url=")
		elif argument.begins_with("--verify-account="):
			verify_account = argument.trim_prefix("--verify-account=")
		elif argument.begins_with("--verify-wallet="):
			verify_wallet = int(argument.trim_prefix("--verify-wallet="))
	assert(url.begins_with("ws://127.0.0.1:"))
	if not verify_account.is_empty():
		_client("verify")
		await _open("verify")
		assert(clients.verify.send({"type": "login", "username": verify_account, "password": PASSWORD}))
		var verified := await _next("verify", "welcome")
		assert(verified.wallet == verify_wallet)
		clients.verify.close()
		clients.verify.queue_free()
		print("OK — portefeuille après redémarrage : %d pièces" % verified.wallet)
		quit(0)
		return
	var suffix := Crypto.new().generate_random_bytes(4).hex_encode()
	var alice := "Alice_" + suffix
	var bob := "Bob_" + suffix
	_client("a")
	_client("b")
	await _open("a")
	await _open("b")
	assert(clients.a.send({"type": "register", "username": alice, "password": PASSWORD}))
	var welcome_a := await _next("a", "welcome")
	assert(welcome_a.username == alice and welcome_a.best_room == 0 and welcome_a.wallet == 0)
	await create_timer(3.1).timeout
	var starters := {"kind": "Necromancer", "personality": "Impulsive", "artifact": "OakLeafTalisman"}
	assert(clients.b.send({"type": "register", "username": bob, "password": PASSWORD, "starters": starters}))
	var welcome_b := await _next("b", "welcome")
	assert(welcome_b.username == bob and welcome_b.best_room == 0 and welcome_b.wallet == 0)
	assert(welcome_b.progress.starters == starters)
	var hero := {"name": "Guerrier", "kind": "Warrior", "personality": "Standard", "artifact": "RingOfVigor"}
	var bob_hero := {"name": "Nécromancien", "kind": "Necromancer", "personality": "Impulsive", "artifact": "OakLeafTalisman"}
	assert(clients.a.send({"type": "create", "hero": hero}))
	var created := await _next("a", "lobby")
	assert(created.code.length() == 32 and created.players.size() == 1)
	assert(clients.b.send({"type": "join", "code": created.code, "hero": bob_hero}))
	var joined_a := await _next("a", "lobby")
	var joined_b := await _next("b", "lobby")
	assert(joined_a.players.size() == 2 and joined_b.players.size() == 2)
	assert(clients.b.send({"type": "start"}))
	var denial := await _next("b", "error")
	assert(not denial.message.is_empty())
	assert(clients.a.send({"type": "start"}))
	var started_a := await _next("a", "state")
	var started_b := await _next("b", "state")
	assert(not started_a.paused and started_a.game == started_b.game)
	assert(started_a.game.heroes.size() == 2 and started_a.game.active_id == alice)
	assert(clients.b.send({"type": "act", "command": {"type": "attack", "index": 0}}))
	denial = await _next("b", "error")
	assert(not denial.message.is_empty())
	assert(clients.a.send({"type": "act", "command": {"type": "attack", "index": 0}}))
	var acted_a := await _next("a", "state")
	var acted_b := await _next("b", "state")
	assert(acted_a.game == acted_b.game and acted_a.game.turn == 1)
	clients.b.close()
	var paused := await _next("a", "state")
	assert(paused.paused and paused.game == acted_a.game)
	assert(clients.a.send({"type": "act", "command": {"type": "attack", "index": 0}}))
	denial = await _next("a", "error")
	assert(not denial.message.is_empty())
	while clients.b.socket != null:
		await create_timer(0.02).timeout
	await create_timer(3.1).timeout
	assert(clients.b.connect_to_server(url))
	await _open("b")
	assert(clients.b.send({"type": "login", "username": bob, "password": PASSWORD}))
	var restored := await _next("b", "welcome")
	assert(restored.username == bob)
	var resumed_a := await _next("a", "state")
	var resumed_b := await _next("b", "state")
	assert(not resumed_a.paused and resumed_a.game == paused.game and resumed_a.game == resumed_b.game)
	var state: Dictionary = resumed_a.game
	var last_wallet_a := 0
	var last_wallet_b := 0
	var sold := false
	var checked_ready := false
	for step in 300:
		if state.phase in ["dead", "victory"]:
			break
		var acting := "a" if state.active_id == alice else "b"
		var command := {"type": "attack", "index": 0}
		if state.phase == "cleared":
			acting = "a"
			command = {"type": "next_room"}
			if state.room < state.max_rooms:
				if not checked_ready:
					assert(clients.a.send({"type": "act", "command": command}))
					assert(not (await _next("a", "error")).message.is_empty())
					checked_ready = true
				for member in state.heroes:
					if member.hero.hp > 0 and member.id not in state.ready_votes:
						acting = "a" if member.id == alice else "b"
						command = {"type": "ready"}
						break
		assert(clients[acting].send({"type": "act", "command": command}))
		var update_a := await _next("a", "state")
		var update_b := await _next("b", "state")
		while update_a.get("money_pending", false) \
				or (update_a.game.phase == "cleared" and update_a.get("recording", false)):
			update_a = await _next("a", "state")
			update_b = await _next("b", "state")
		assert(update_a.game == update_b.game)
		state = update_a.game
		if state.phase == "cleared":
			assert(update_a.wallet == 0 and update_b.wallet == 0 and state.loot.is_empty())
			if not sold and state.heroes[0].hero.hp > 0 and not state.shared.is_empty():
				var bag: Array = state.shared
				var item_id: String = bag.back()
				var sale := {"type": "sell", "index": bag.size() - 1,
					"revision": state.shared_revision, "game": created.code,
					"amount": 999999, "username": bob}
				assert(clients.a.send({"type": "act", "command": sale}))
				var sold_a := await _next("a", "state")
				var sold_b := await _next("b", "state")
				assert(not sold_a.money_pending and sold_a.game == sold_b.game)
				assert(sold_a.game.common_gold == state.common_gold + int(preload("res://core/items.gd").item(item_id).value))
				assert(sold_a.wallet == 0 and sold_b.wallet == 0)
				assert(clients.a.send({"type": "act", "command": sale}))
				assert(not (await _next("a", "error")).message.is_empty())
				state = sold_a.game
				sold = true
		elif state.phase in ["dead", "victory"]:
			last_wallet_a = int(state.gold_shares[alice])
			last_wallet_b = int(state.gold_shares[bob])
			assert(update_a.wallet == last_wallet_a and update_b.wallet == last_wallet_b)
		await create_timer(0.06).timeout
	assert(state.phase in ["dead", "victory"])
	var saved := false
	for attempt in 8:
		var final_state := await _next("a", "state")
		if not final_state.recording:
			assert(str(final_state.record_error).is_empty())
			saved = true
			break
	assert(saved)
	clients.b.close()
	while clients.b.socket != null:
		await create_timer(0.02).timeout
	await create_timer(3.1).timeout
	assert(clients.b.connect_to_server(url))
	await _open("b")
	assert(clients.b.send({"type": "login", "username": bob, "password": PASSWORD}))
	var progress_b := await _next("b", "welcome")
	assert(progress_b.progress.games == 1 and progress_b.best_room == state.room and progress_b.wallet == last_wallet_b)
	assert(clients.a.send({"type": "leave"}))
	assert(clients.a.send({"type": "matchmake", "hero": hero}))
	var public_a := await _next("a", "lobby")
	assert(clients.b.send({"type": "matchmake", "hero": bob_hero}))
	var matched_a := await _next("a", "lobby")
	var matched_b := await _next("b", "lobby")
	assert(public_a.code == matched_a.code and matched_a.code == matched_b.code)
	assert(matched_a.players.size() == 2 and matched_b.players.size() == 2)
	inbox.a.clear()
	inbox.b.clear()
	assert(clients.a.send({"type": "start"}))
	assert((await _next("a", "state")).code == matched_a.code)
	assert((await _next("b", "state")).code == matched_a.code)
	assert(clients.a.send({"type": "abandon"}))
	assert(not (await _next("a", "abandoned")).is_empty())
	assert(not (await _next("b", "abandoned")).is_empty())
	assert(clients.b.send({"type": "create", "hero": bob_hero}))
	assert((await _next("b", "lobby")).owner == bob)
	clients.b.close()
	clients.a.close()
	for client in clients.values():
		client.queue_free()
	print("OK — comptes, invitation, synchronisation, reconnexion, progression et matchmaking ; pièces A=%d B=%d, vente=%s" \
		% [last_wallet_a, last_wallet_b, sold])
	quit(0)
