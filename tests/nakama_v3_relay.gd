extends SceneTree

const Client = preload("res://network/nakama_v3.gd")


class Server extends RefCounted:
	var uid := "u"
	var online := true
	var commands := []
	var revision := 1
	var players := [{"userId": "u"}]

	func is_socket_ready() -> bool:
		return online

	func game_command(command: Dictionary) -> Dictionary:
		commands.append(command)
		if command.type == "leave":
			return {"status": 200}
		if command.type == "attack":
			return {"status": 0, "error": "Connexion interrompue"}
		var result := {"status": 200, "selectionRemainingMs": 18000,
			"state": {"runId": "r", "revision": revision, "phase": "selection", "players": players}}
		if command.type == "start_solo":
			result.error = "Action refusée. Vérifiez le tour, la cible ou la capacité."
		return result


func _initialize() -> void:
	quit(1)
	var server := Server.new()
	var client := Client.new()
	var states := []
	var errors := []
	client.match_error.connect(func(message): errors.append(message))
	client.state_received.connect(func(state): states.append(state))
	client.start(server)
	client.search()
	assert(server.commands == [{"type": "join", "dungeon": "dungeon_01"}])
	assert(states[0].selectionRemainingMs == 18000 and client.match_id == "r")
	client.select_hero("WARRIOR")
	client._process(0)
	assert(server.commands[-1] == {"type": "select", "hero": "WARRIOR", "runId": "r", "revision": 1})
	client.start_solo()
	server.revision = 2
	client._request({"type": "poll", "runId": "r", "revision": 1})
	client._process(0)
	assert(server.commands[-1] == {"type": "start_solo", "runId": "r", "revision": 2})
	assert("compte à rebours" in errors[-1] and states[-1].phase == "selection")
	client.start_solo()
	server.players.append({"userId": "v"})
	server.revision = 3
	client._request({"type": "poll", "runId": "r", "revision": 2})
	client._process(0)
	assert(server.commands[-1].type == "poll" and client._pending.is_empty())
	client.attack("enemy")
	client._process(0)
	assert(errors[-1] == "Connexion interrompue")
	assert(server.commands[-1].type == "attack" and client._revision == 0)
	server.online = false
	client._process(0)
	server.revision = 5
	server.online = true
	client._next_poll = 0
	client._process(0)
	assert(server.commands[-1] == {"type": "poll", "runId": "r", "revision": 0})
	assert(client._revision == 5)
	client.stop()
	assert(server.commands[-1].type == "leave")
	client.free()
	print("OK — commandes V3 et reprise sans hôte")
	quit(0)
