extends SceneTree

const Client = preload("res://network/nakama_v3.gd")


class Server extends RefCounted:
	var uid := "u"
	var online := true
	var commands := []
	var revision := 1

	func is_socket_ready() -> bool:
		return online

	func game_command(command: Dictionary) -> Dictionary:
		commands.append(command)
		if command.type == "leave":
			return {"status": 200}
		if command.type == "attack":
			return {"status": 0, "error": "Connexion interrompue"}
		return {"status": 200, "selectionRemainingMs": 18000,
			"state": {"runId": "r", "revision": revision, "phase": "selection"}}


func _initialize() -> void:
	quit(1)
	var server := Server.new()
	var client := Client.new()
	var states := []
	client.state_received.connect(func(state): states.append(state))
	client.start(server)
	client.search()
	assert(server.commands == [{"type": "join", "dungeon": "dungeon_01"}])
	assert(states[0].selectionRemainingMs == 18000 and client.match_id == "r")
	client.select_hero("WARRIOR")
	client._process(0)
	assert(server.commands[-1] == {"type": "select", "hero": "WARRIOR", "runId": "r", "revision": 1})
	client.attack("enemy")
	client._process(0)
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
