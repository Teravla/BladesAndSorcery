extends SceneTree

const API = preload("res://network/nakama_api.gd")
const Nakama = preload("res://network/nakama.gd")
const Main = preload("res://main.tscn")


class MockAPI extends API:
	var requests := []
	var response := {"status": 200}
	var session_loaded := false
	var valid := true

	func _basic() -> String:
		return "Basic test"

	func _http(method: int, path: String, body: Dictionary = {}, basic := false) -> Dictionary:
		requests.append({"method": method, "path": path, "body": body, "basic": basic})
		return response

	func _load_session(_session: Dictionary) -> String:
		session_loaded = true
		return ""

	func _valid_session() -> bool:
		return valid


class MockLogin extends Nakama:
	var auth_error := ""
	var link_error := ""
	var linked_token := ""
	var socket_opened := false

	func authenticate_itch(_token: String) -> String:
		profile = {"run": {}, "wallet": 0, "best_floor": 0}
		return auth_error

	func authenticate(_email: String, _password: String, _nickname: String, _register: bool) -> String:
		profile = {"run": {}, "wallet": 0, "best_floor": 0}
		return auth_error

	func link_itch(token: String) -> String:
		linked_token = token
		return link_error

	func open_socket() -> bool:
		socket_opened = true
		return true

	func departures(_saved: Dictionary) -> Dictionary:
		return {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var client := MockAPI.new()
	root.add_child(client)
	assert((await client.authenticate_itch("test-token")).is_empty())
	assert(client.session_loaded)
	assert(client.requests[0] == {"method": HTTPClient.METHOD_POST,
		"path": "account/authenticate?create=true",
		"body": {"provider": "itchio", "payload": {"access_token": "test-token"}}, "basic": true})
	client.session_loaded = false
	client.response = {"status": 401}
	assert(not (await client.authenticate_itch("bad-token")).is_empty())
	assert(not client.session_loaded)
	client.response = {"status": 200}
	assert((await client.link_itch("test-token")).is_empty())
	assert(client.requests[-1].path == "account/link" and not client.requests[-1].basic)
	assert(client.requests[-1].body == {"provider": "itchio", "payload": {"access_token": "test-token"}})
	client.response = {"status": 409}
	assert(not (await client.link_itch("test-token")).is_empty())
	client.valid = false
	var count: int = client.requests.size()
	assert(not (await client.link_itch("test-token")).is_empty())
	assert(client.requests.size() == count)
	client.queue_free()

	var login := MockLogin.new()
	root.add_child(login)
	var events := []
	login.authenticated.connect(func(): events.append("authenticated"))
	login.failed.connect(func(reason): events.append(reason))
	await login.login_itch("test-token")
	assert(events == ["authenticated"] and login.socket_opened)
	events.clear()
	login.socket_opened = false
	login.auth_error = "rejected"
	await login.login_itch("bad-token")
	assert(events == ["rejected"] and not login.socket_opened)
	events.clear()
	login.auth_error = ""
	login.link_error = "already linked"
	var previous := OS.get_environment("ITCHIO_API_KEY")
	OS.set_environment("ITCHIO_API_KEY", "test-token")
	await login.login("a@example.invalid", "password", "", false, {}, true)
	assert(events == ["already linked"] and login.linked_token == "test-token" and not login.socket_opened)
	events.clear()
	login.link_error = ""
	await login.login("a@example.invalid", "password", "", false, {}, true)
	assert(events == ["authenticated"] and login.socket_opened)
	if previous.is_empty():
		OS.unset_environment("ITCHIO_API_KEY")
	else:
		OS.set_environment("ITCHIO_API_KEY", previous)
	login.queue_free()

	var app = Main.instantiate()
	root.add_child(app)
	await process_frame
	app.nakama.queue_free()
	var startup := MockLogin.new()
	app.nakama = startup
	app.add_child(startup)
	startup.authenticated.connect(func(): app.store.attach(startup))
	startup.auth_error = "rejected"
	await app._start_itch()
	assert(app.overlay.visible and app.store.is_guest())
	startup.auth_error = ""
	await app._start_itch()
	assert(app.screen.name == "Lobby" and not app.store.is_guest() and not app.overlay.visible)
	app.queue_free()
	print("OK — authentification et association itch.io")
	quit(0)
