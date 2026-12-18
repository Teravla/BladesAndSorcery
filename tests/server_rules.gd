extends SceneTree

const Server = preload("res://network/server.gd")
const Accounts = preload("res://network/accounts.gd")
const Coop = preload("res://core/coop.gd")


class SwitchableAccounts extends Accounts:
	var fail_save := false

	func _save(data: Dictionary) -> Dictionary:
		if fail_save:
			return {"ok": false, "error": "storage_error"}
		return super._save(data)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(30.0).timeout.connect(func(): quit(1))
	var server = Server.new()
	server.progress = {
		"A": {"best_floor": 10, "earned": {}},
		"B": {"best_floor": 20, "earned": {"kind_Warrior": 1}},
		"C": {"best_floor": 30, "earned": {"kind_Warrior": 2}},
	}
	assert(server._similar_progress({"players": ["A", "B"]}, 20))
	assert(not server._similar_progress({"players": ["A", "B"]}, 21))
	assert(not server._similar_progress({"players": ["A", "B"]}, 30))
	assert(server._unlocked("A", "kind", "Warrior"))
	assert(not server._unlocked("B", "kind", "Rogue"))
	assert(server._unlocked("C", "kind", "Rogue"))
	assert(not server._unlocked("C", "kind", "Sorcerer"))
	server.rooms = {"room": {"players": ["A", "B"], "owner": "A", "heroes": {"A": {}, "B": {}},
		"game": null, "level": 10, "code": "room"}}
	server.memberships = {"A": "room", "B": "room"}
	server._leave_room("A")
	assert(server.rooms.room.owner == "B" and server.rooms.room.level == 20)
	server.rooms.room.players = ["A", "B", "C"]
	server.rooms.room.heroes = {"A": {}, "B": {}, "C": {}}
	server.peers = {1: {"account": "D"}, 2: {"account": "E", "socket": WebSocketPeer.new()}}
	server._join(1, "room", {})
	assert(server.rooms.room.players.size() == 4 and server.memberships.D == "room")
	server._join(2, "room", {})
	assert(server.rooms.room.players.size() == 4 and not server.memberships.has("E"))
	server.free()
	await _transactions()
	print("OK — critères de matchmaking et déblocages multijoueurs")
	quit(0)


func _finish_transaction(server) -> void:
	server._start_money_jobs()
	while not server.money_jobs.is_empty() and server.money_jobs[0].thread.is_alive():
		await create_timer(0.01).timeout
	server._finish_money_jobs()


func _finish_records(server) -> void:
	while not server.rooms.values()[0].pending_records.is_empty() and server.rooms.values()[0].record_error.is_empty():
		server._start_record_jobs()
		while not server.record_jobs.is_empty() and server.record_jobs[0].thread.is_alive():
			await create_timer(0.01).timeout
		server._finish_record_jobs()


func _transactions() -> void:
	var directory := "res://.account-test-" + Crypto.new().generate_random_bytes(8).hex_encode()
	var accounts := SwitchableAccounts.new(directory, 2)
	assert(accounts.register_account("Alice", "long password").ok)
	assert(accounts.register_account("Bob", "long password").ok)
	var server = Server.new()
	server.accounts = accounts
	var game = Coop.new()
	assert(game.start([
		{"id": "Alice", "name": "A", "kind": "Warrior", "personality": "Standard", "artifact": "RingOfVigor"},
		{"id": "Bob", "name": "B", "kind": "Warrior", "personality": "Standard", "artifact": "RingOfVigor"},
	], {}))
	var code := "0123456789abcdef0123456789abcdef"
	server.rooms[code] = {"code": code, "players": ["Alice", "Bob"], "game": game,
		"heroes": {"Alice": {"kind": "Warrior"}, "Bob": {"kind": "Warrior"}}, "record_kind": "",
		"money_pending": {}, "money_working": false, "money_error": "",
		"record_error": "", "pending_records": [], "recording": []}
	server.memberships = {"Alice": code, "Bob": code}
	server.peers = {1: {"account": "Alice", "socket": WebSocketPeer.new()},
		2: {"account": "Bob", "socket": WebSocketPeer.new()}}
	server.connected_accounts = {"Alice": 1, "Bob": 2}
	server._apply_account_result("Alice", {"sequence": 2, "progress": {"games": 1}, "wallet": 10})
	server._apply_account_result("Alice", {"sequence": 1, "progress": {"games": 0}, "wallet": 1})
	assert(server.progress.Alice.games == 1 and server.wallets.Alice == 10)
	server.wallets.clear()
	server.wallet_versions.clear()
	server.account_sequence = 2
	game._state.shared = ["Heartstone"]
	server._action(1, {"type": "sell", "index": 0, "revision": 0, "game": code})
	assert(server.rooms[code].money_pending.is_empty())
	assert(game.snapshot().shared == ["Heartstone"])
	game._state.shared = []
	game._state.enemies.resize(1)
	game._state.enemies[0].hp = 1
	game._state.enemies[0].score = 4
	game._state.gold_loot = 3
	game._state.heroes[0].hero.accuracy = 100.0
	game._state.heroes[0].hero.damage_min = 1000
	game._state.heroes[0].hero.damage_max = 1000
	game._state.heroes[1].hero.hp = 0
	game._rng.seed = 12345
	server._action(1, {"type": "attack", "index": 0})
	assert(game.snapshot().common_gold == 7 and game.snapshot().gold_shares.is_empty())
	assert(server.rooms[code].money_pending.is_empty())
	assert(game.snapshot().loot.is_empty())
	assert(server.rooms[code].pending_records.size() == 2)
	accounts.fail_save = true
	await _finish_records(server)
	assert(not server.rooms[code].record_error.is_empty())
	server._action(1, {"type": "revive", "index": 1})
	assert(not game.snapshot().heroes[1].revived)
	accounts.fail_save = false
	server._message(1, {"type": "retry_record"})
	await _finish_records(server)
	assert(accounts.get_progress_authenticated("Alice").progress.skill_records.Warrior == 1)
	assert(accounts.get_progress_authenticated("Bob").progress.skill_records.Warrior == 1)
	server._action(1, {"type": "revive", "index": 1})
	assert(game.snapshot().heroes[1].revived)
	game._state.shared = ["Heartstone", "Heartstone"]
	var revision: int = game.snapshot().shared_revision
	server._action(1, {"type": "sell", "index": 0, "revision": revision, "game": "old_game"})
	assert(server.rooms[code].money_pending.is_empty())
	var sale := {"type": "sell", "index": 0, "revision": revision, "game": code,
		"amount": 999999, "username": "Bob"}
	server._action(1, sale)
	server._action(1, sale)
	var value: int = preload("res://core/items.gd").item("Heartstone").value
	assert(game.snapshot().common_gold == 7 + value and game.snapshot().shared == ["Heartstone"])
	assert(accounts.get_progress_authenticated("Alice").wallet == 0)
	game._state.max_rooms = game._state.room
	server._action(1, {"type": "next_room"})
	var share: int = (7 + value) / 2
	assert(game.snapshot().gold_shares == {"Alice": share + (7 + value) % 2, "Bob": share})
	accounts.fail_save = true
	await _finish_transaction(server)
	assert(not server.rooms[code].money_error.is_empty())
	assert(accounts.get_progress_authenticated("Alice").wallet == 0)
	assert(accounts.get_progress_authenticated("Bob").wallet == 0)
	accounts.fail_save = false
	server._message(1, {"type": "retry_money"})
	await _finish_transaction(server)
	assert(accounts.get_progress_authenticated("Alice").wallet == share + (7 + value) % 2)
	assert(accounts.get_progress_authenticated("Bob").wallet == share)
	server._message(1, {"type": "retry_money"})
	await _finish_transaction(server)
	assert(Accounts.new(directory, 2).authenticate("Alice", "long password").wallet == share + (7 + value) % 2)
	server.memberships.clear()
	assert(accounts.record_skill_authenticated("Alice", "Warrior", 35).ok)
	server._begin_skill(1, {"kind": "Warrior", "skill": "vigor", "rank": 0})
	assert(server.skill_jobs.size() == 1)
	while server.skill_jobs[0].thread.is_alive():
		await create_timer(0.01).timeout
	server._finish_skill_jobs()
	assert(server.progress.Alice.skill_trees.Warrior.vigor == 1)
	server._begin_skill(1, {"kind": "Warrior", "skill": "vigor", "rank": 0})
	while server.skill_jobs[0].thread.is_alive():
		await create_timer(0.01).timeout
	server._finish_skill_jobs()
	assert(accounts.get_progress_authenticated("Alice").progress.skill_trees.Warrior.vigor == 1)
	var forged := {"name": "A", "kind": "Warrior", "personality": "Standard",
		"artifact": "RingOfVigor", "skills": {"vigor": 5}}
	var honest := {"name": "B", "kind": "Warrior", "personality": "Standard", "artifact": "RingOfVigor"}
	server.rooms.other = {"code": "other", "owner": "Alice", "players": ["Alice", "Bob"],
		"heroes": {"Alice": forged, "Bob": honest}, "game": null, "record_error": "",
		"pending_records": [], "recording": [], "money_pending": {}, "money_error": ""}
	server.memberships = {"Alice": "other", "Bob": "other"}
	server._start_room(1)
	assert(server.rooms.other.game.snapshot().heroes[0].skills.vigor == 1)
	server.free()
	assert(DirAccess.remove_absolute(ProjectSettings.globalize_path(directory).path_join("accounts.json")) == OK)
	assert(DirAccess.remove_absolute(ProjectSettings.globalize_path(directory)) == OK)
