extends SceneTree

const Nakama = preload("res://network/nakama.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if OS.get_environment("BAS7_NAKAMA_LOCAL") != "1":
		push_error("Ce test nécessite BAS7_NAKAMA_LOCAL=1 et un serveur local.")
		quit(1)
		return
	create_timer(40.0).timeout.connect(func(): quit(1))
	var client := Nakama.new()
	root.add_child(client)
	var errors := []
	client.failed.connect(func(reason): errors.append(reason))
	var nick := "test%d" % Time.get_ticks_usec()
	var email := nick + "@example.invalid"
	await client.login(email, "local-test-password", nick, true)
	if not errors.is_empty() or client.uid.is_empty() or not client.is_socket_ready():
		push_error("Création du compte local ou connexion WebSocket impossible : " + str(errors))
		quit(1)
		return
	var uid: String = client.uid
	var forged := await client._http(HTTPClient.METHOD_PUT, "storage", {"objects": [
		{"collection": "bas7_v1", "key": "profile", "value": JSON.stringify({"wallet": 17})}]})
	assert(forged.status == 403)
	var result := await client.game_command({"type": "join", "dungeon": "dungeon_01"})
	assert(result.state.phase == "selection")
	var id: String = result.state.runId
	client.close()
	var second := Nakama.new()
	root.add_child(second)
	second.failed.connect(func(reason): errors.append(reason))
	await second.login(email, "local-test-password", "", false)
	if not errors.is_empty() or second.uid != uid or second.profile.wallet != 0 or second.active_run != id or not second.is_socket_ready():
		push_error("Reconnexion ou lecture du profil local impossible : " + str(errors))
		quit(1)
		return
	var restored := await second.game_command({"type": "poll", "runId": id})
	assert(restored.state.runId == id)
	await second.game_command({"type": "leave", "runId": id})
	var rejected: Dictionary = await second._http(HTTPClient.METHOD_POST,
		"account/authenticate?create=true", {"provider": "itchio", "payload": {"access_token": ""}, "vars": {"bas7": Nakama.PROTOCOL}}, true)
	if rejected.status != 401:
		push_error("Le fournisseur itch.io local n'a pas refusé le jeton vide.")
		quit(1)
		return
	second.close()
	var deleted: Dictionary = await second._http(HTTPClient.METHOD_DELETE, "account")
	if deleted.status != 200:
		push_error("Suppression du compte local de test impossible.")
		quit(1)
		return
	client.queue_free()
	second.queue_free()
	print("OK — compte local, profil, WebSocket et fournisseur itch.io")
	quit(0)
