extends SceneTree

const Relay = preload("res://network/nakama_v3.gd")
const Nakama = preload("res://network/nakama.gd")


class MockNakama extends Nakama:
	var server
	var presence: Dictionary
	var writes: Array = []

	func write(packet: Dictionary) -> void:
		writes.append(packet.duplicate(true))
		server.pending.append({"client": self, "packet": packet.duplicate(true)})


class MockServer:
	var pending: Array = []
	var rooms := {}

	func flush() -> void:
		var limit := 2000
		while not pending.is_empty():
			limit -= 1
			assert(limit > 0)
			var request: Dictionary = pending.pop_front()
			var client: MockNakama = request.client
			var packet: Dictionary = request.packet
			if packet.has("match_create"):
				var id: String = packet.match_create.name
				if not rooms.has(id):
					rooms[id] = []
				var members: Array = rooms[id].duplicate()
				rooms[id].append(client)
				var presences := []
				for member in members:
					presences.append(member.presence)
				client.packet_received.emit({"cid": packet.cid, "match": {
					"match_id": id, "self": client.presence, "presences": presences}})
				for member in members:
					member.packet_received.emit({"match_presence_event": {
						"match_id": id, "joins": [client.presence]}})
			elif packet.has("match_leave"):
				var id: String = packet.match_leave.match_id
				if rooms.has(id):
					rooms[id].erase(client)
					for member in rooms[id]:
						member.packet_received.emit({"match_presence_event": {
							"match_id": id, "leaves": [client.presence]}})
					if rooms[id].is_empty():
						rooms.erase(id)
			elif packet.has("match_data_send"):
				var data: Dictionary = packet.match_data_send
				if not rooms.has(data.match_id):
					continue
				for member in rooms[data.match_id]:
					if data.presences.any(func(p): return p.user_id == member.uid \
							and p.session_id == member.presence.session_id):
						member.packet_received.emit({"match_data": {"match_id": data.match_id,
							"op_code": data.op_code, "presence": client.presence, "data": data.data}})


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_solo_and_four_players()
	_simultaneous_joins()
	_selection_migration()
	_late_arrival()
	_reused_room()
	_cancel_pending()
	print("OK — salons Nakama : un à quatre joueurs, délai et Aventurier")
	quit(0)


func _client(server: MockServer, index: int) -> Dictionary:
	var nakama := MockNakama.new()
	nakama.server = server
	nakama.uid = "player-%d" % index
	nakama.presence = {"user_id": nakama.uid, "session_id": "session-%d" % index,
		"username": "Joueur %d" % index}
	root.add_child(nakama)
	assert(nakama.packet_received.is_connected(nakama._packet))
	var relay := Relay.new()
	root.add_child(relay)
	relay.start(nakama)
	return {"nakama": nakama, "relay": relay}


func _solo_and_four_players() -> void:
	var server := MockServer.new()
	var clients := []
	for index in range(5):
		clients.append(_client(server, index))
	clients[0].nakama.profile = {"equipment": {"Armor": "BronzeArmor"}, "merchant_inventory": {"BronzeArmor": 1}}
	clients[1].nakama.profile = {"equipment": {"Weapon": "MilitiaSword"}, "merchant_inventory": {"MilitiaSword": 1}}
	var host = clients[0].relay
	host.search("dungeon_01")
	assert(clients[0].nakama.writes[-1].match_create.name == "bas-lobby2-dungeon_01-0")
	server.flush()
	assert(host._is_host and host._last_state.phase == "selection")
	assert(host._last_state.players.size() == 1 and host._last_state.players[0].hero == "ADVENTURER")
	assert(host._selection_deadline - Time.get_ticks_msec() > 19500)
	assert(host._selection_deadline - Time.get_ticks_msec() <= 20000)
	var deadline: int = host._selection_deadline
	host.ready(true)
	assert(host._last_state.phase == "selection")

	for index in range(1, 4):
		clients[index].relay.search("dungeon_01")
		server.flush()
		assert(clients[index].relay._last_state.players.size() == index + 1)
		assert(host._selection_deadline == deadline)
		for peer in range(index + 1):
			assert(clients[peer].relay._last_state.players.size() == index + 1)
			assert(clients[peer].relay._last_state.players[index].hero == "ADVENTURER")
		assert(clients[index].relay._last_state.rngState == host._last_state.rngState)
	for peer in range(4):
		var group: Array = clients[peer].relay._last_state.players
		assert(group[0].stats.Soak == group[2].stats.Soak + 3)
		assert(group[1].stats.DamageMin == group[2].stats.DamageMin + 4)
		assert(group[1].damageType == "Cut")
	clients[4].relay.search("dungeon_01")
	server.flush()
	assert(clients[4].relay.match_id == "bas-lobby2-dungeon_01-1")
	assert(clients[4].relay._last_state.players.size() == 1)
	assert(host._last_state.players.size() == 4)

	for index in range(1, 4):
		clients[index].relay.ready(true)
		server.flush()
		assert(host._last_state.phase == ("combat" if index == 3 else "selection"))
		for peer in range(4):
			assert(clients[peer].relay._last_state.players[index].ready)
	for peer in range(4):
		assert(clients[peer].relay._last_state.phase == "combat")

	var solo = clients[4].relay
	solo.ready(true)
	assert(solo._last_state.phase == "selection")
	solo._selection_deadline = Time.get_ticks_msec() - 1
	solo._process(0.0)
	assert(solo._last_state.phase == "combat" and solo._last_state.players.size() == 1)
	assert(solo._last_state.players[0].hero == "ADVENTURER")
	_cleanup(clients, server)


func _selection_migration() -> void:
	var server := MockServer.new()
	var clients := [_client(server, 0), _client(server, 1)]
	clients[0].relay.search("dungeon_02")
	server.flush()
	clients[1].relay.search("dungeon_02")
	server.flush()
	var peer = clients[1].relay
	var run_id: String = peer._last_state.runId
	peer._selection_deadline = Time.get_ticks_msec() + 1000
	clients[0].relay.leave_match()
	server.flush()
	assert(peer._is_host and peer._last_state.phase == "selection")
	assert(peer._last_state.runId == run_id)
	assert(peer._last_state.players.size() == 1)
	assert(peer._selection_deadline > Time.get_ticks_msec())
	assert(peer._selection_deadline - Time.get_ticks_msec() <= 1000)
	peer._selection_deadline = Time.get_ticks_msec() - 1
	peer._process(0.0)
	assert(peer._last_state.phase == "combat")
	_cleanup(clients, server)


func _simultaneous_joins() -> void:
	var server := MockServer.new()
	var clients := []
	for index in range(6):
		var client := _client(server, index)
		clients.append(client)
		client.relay.search("dungeon_01")
	server.flush()
	for index in range(4):
		assert(clients[index].relay.match_id == "bas-lobby2-dungeon_01-0")
		assert(clients[index].relay._last_state.players.size() == 4)
	for index in range(4, 6):
		assert(clients[index].relay.match_id == "bas-lobby2-dungeon_01-1")
		assert(clients[index].relay._last_state.players.size() == 2)
	_cleanup(clients, server)


func _cancel_pending() -> void:
	var server := MockServer.new()
	var client := _client(server, 0)
	client.relay.search("dungeon_01")
	client.relay.stop()
	server.flush()
	assert(server.rooms.is_empty())
	assert(client.nakama.writes[-1].match_leave.match_id == "bas-lobby2-dungeon_01-0")
	client.relay.queue_free()
	client.nakama.queue_free()


func _late_arrival() -> void:
	var server := MockServer.new()
	var clients := [_client(server, 0), _client(server, 1), _client(server, 2)]
	clients[0].relay.search("dungeon_01")
	server.flush()
	clients[0].relay._selection_deadline = Time.get_ticks_msec() - 1
	clients[1].relay.search("dungeon_01")
	clients[2].relay.search("dungeon_02")
	server.flush()
	assert(clients[1].relay.match_id == "bas-lobby2-dungeon_01-1")
	assert(clients[2].relay.match_id == "bas-lobby2-dungeon_02-0")
	assert(clients[0].relay._last_state.players.size() == 1)
	clients[0].relay._process(0.0)
	assert(clients[0].relay._last_state.phase == "combat")
	_cleanup(clients, server)


func _reused_room() -> void:
	var server := MockServer.new()
	var clients := [_client(server, 0), _client(server, 1)]
	clients[0].relay.search("dungeon_01")
	server.flush()
	var room: String = clients[0].relay.match_id
	var first_run: String = clients[0].relay._last_state.runId
	clients[0].relay.leave_match()
	server.flush()
	clients[1].relay.search("dungeon_01")
	server.flush()
	assert(clients[1].relay.match_id == room)
	assert(not first_run.is_empty() and clients[1].relay._last_state.runId != first_run)
	_cleanup(clients, server)


func _cleanup(clients: Array, server: MockServer) -> void:
	for client in clients:
		client.relay.stop()
	server.flush()
	for client in clients:
		client.relay.queue_free()
		client.nakama.queue_free()
