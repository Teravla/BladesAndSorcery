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
		"body": {"provider": "itchio", "payload": {"access_token": "test-token"}, "vars": {"bas7": API.PROTOCOL}}, "basic": true})
	client.session_loaded = false
	client.response = {"status": 400, "code": 9, "message": "Mettez à jour le client Blades & Sorcery."}
	assert((await client.authenticate_itch("test-token")) == "BAS7-ITCH-400 · Please update your version. Vérifiez aussi la version du serveur.")
	assert(not client.session_loaded)
	client.response = {"status": 400, "code": 3, "message": "Provider username invalid, no spaces or control characters allowed."}
	assert((await client.authenticate_itch("test-token")) == "BAS7-ITCH-USERNAME · Le nom itch.io n'est pas compatible avec Nakama.")
	client.response = {"status": 400, "code": 3, "message": "test-token"}
	assert((await client.link_itch("test-token")) == "BAS7-ITCH-REQUEST · Requête itch.io refusée par Nakama (HTTP 400, code 3).")
	client.response = {"status": 401}
	assert(not (await client.authenticate_itch("bad-token")).is_empty())
	assert(not client.session_loaded)
	client.response = {"status": 200}
	assert((await client.link_itch("Bearer test-token")).is_empty())
	assert(client.requests[-1].path == "account/link" and not client.requests[-1].basic)
	assert(client.requests[-1].body == {"provider": "itchio", "payload": {"access_token": "test-token"}})
	client.response = {"status": 409}
	assert(not (await client.link_itch("test-token")).is_empty())
	client.uid = "existing-user"
	client.response = {"status": 200, "profile": {"heroes": {"ADVENTURER": true}, "wallet": 42}}
	assert((await client.link_steam("ticket")).is_empty())
	assert(client.uid == "existing-user" and client.profile.wallet == 42)
	assert(client.requests[-2].path == "account/link/steam?sync=false" and not client.requests[-2].basic)
	assert(client.requests[-2].body == {"token": "ticket"})
	client.response = {"status": 401}
	assert(not (await client.authenticate_steam("unknown")).is_empty())
	assert(client.requests[-1].path == "account/authenticate/steam?create=false&sync=false")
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

	# Test the real startup path, including the deferred signal wiring.
	OS.set_environment("BAS7_NAKAMA_LOCAL", "1")
	OS.set_environment("ITCHIO_API_KEY", "test-token")
	var app = Main.instantiate()
	root.add_child(app)
	app.nakama.queue_free()
	var startup := MockLogin.new()
	startup.username = "JoueurItch"
	app.nakama = startup
	app.add_child(startup)
	startup.authenticated.connect(func(): app.store.attach(startup))
	await process_frame
	assert(startup.socket_opened and app.screen.name == "Home" and not app.store.is_guest())
	assert(app.screen.get_node("Profile").text == startup.username and not app.overlay.visible)
	OS.unset_environment("ITCHIO_API_KEY")
	app.store.detach()
	startup.auth_error = "rejected"
	await app._start_itch()
	assert(app.overlay.visible and app.store.is_guest())
	startup.auth_error = ""
	await app._start_itch()
	assert(app.screen.name == "Home" and not app.store.is_guest() and not app.overlay.visible)
	app.store.detach()
	app.home()
	app.itch_link_pending = true
	app.screen._online(true)
	startup.authenticated.emit()
	startup._welcome()
	assert(not app.itch_link_pending and app.screen.name == "Home" and not app.overlay.visible)
	app.screen.get_node("Multiplayer").pressed.emit()
	assert(app.screen.name == "Lobby" and app.store.session == startup)
	app.queue_free()
	print("OK — authentification et association itch.io")
	quit(0)
