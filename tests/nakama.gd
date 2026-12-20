extends SceneTree

const Main = preload("res://main.tscn")
const Store = preload("res://core/account_store.gd")


func _initialize() -> void:
	create_timer(55.0).timeout.connect(func(): quit(1))
	_run.call_deferred()


func _run() -> void:
	if OS.get_environment("BAS7_NAKAMA_LOCAL") != "1":
		quit(1)
		return
	var app = Main.instantiate()
	app.store = Store.new("res://.godot/test-nakama-server")
	root.add_child(app)
	await process_frame
	var client = app.nakama
	var nick := "test" + Crypto.new().generate_random_bytes(6).hex_encode()
	await client.login(nick + "@example.invalid", "local-test-password", nick, true)
	assert(client.is_socket_ready())
	app.navigate("adventure", "start_menu")
	var view = app.screen
	view.search_button.pressed.emit()
	while view.state.is_empty():
		await process_frame
	assert(view.state.phase == "selection")
	var id: String = view.state.runId
	view.dynamic.get_node("Ready").pressed.emit()
	while not view.state.players[0].ready:
		await process_frame
	client.close()
	client.lost.emit()
	await client.message_received
	while not client.is_socket_ready() or view._lost:
		await process_frame
	assert(view.state.runId == id)
	while view.state.phase == "selection":
		await process_frame
	while view.state.phase == "combat":
		var revision: int = view.state.revision
		if not view._animating:
			view.shortcut(KEY_1)
			while view.state.revision == revision:
				await process_frame
		await process_frame
	assert(view.state.phase == "reward")
	view.client.escape(true)
	while view.state.phase != "ended":
		await process_frame
	assert(view.state.rewards[client.uid] == 30 and app.store.gold() == 30)
	view.leave()
	assert(app.screen.find_child("Balance", true, false).text == "30 or")
	client.close()
	var deleted: Dictionary = await client._http(HTTPClient.METHOD_DELETE, "account")
	assert(deleted.status == 200)
	app.queue_free()
	await process_frame
	print("OK — salon Godot, retour après coupure, combat, extraction et solde")
	quit(0)
