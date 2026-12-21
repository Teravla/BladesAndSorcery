extends Node
## Transport Nakama JSON. Les jetons restent en mémoire, jamais dans les sauvegardes.

signal packet_received(packet: Dictionary)
signal lost
signal refreshed(ok: bool)

const HOST := "nakama.techops.tf"
const KEY_FILE := "res://network/nakama_client.txt"
const PROTOCOL := "bas7-v3.6"
var active_run := ""

var uid := ""
var username := ""
var profile := {}
var socket: WebSocketPeer
var _token := ""
var _refresh := ""
var _expires := 0
var _refreshing := false
var _refresh_after := 0
var _last_packet := 0
var _last_ping := 0


func local_mode() -> bool:
	return OS.get_environment("BAS7_NAKAMA_LOCAL") == "1" or "--bas7-local" in OS.get_cmdline_user_args()


func server_host() -> String:
	if not local_mode():
		return HOST
	var port := OS.get_environment("BAS7_NAKAMA_PORT")
	if port.is_empty():
		port = "7350"
	if not port.is_valid_int() or int(port) < 1 or int(port) > 65535:
		push_error("Port Nakama local invalide : BAS7_NAKAMA_PORT doit être compris entre 1 et 65535.")
		return ""
	return "127.0.0.1:" + str(int(port))


func server_url(websocket := false) -> String:
	var host := server_host()
	if host.is_empty():
		return ""
	if local_mode():
		return ("ws://" if websocket else "http://") + host
	return ("wss://" if websocket else "https://") + host


func _basic() -> String:
	var key := "defaultkey" if local_mode() else OS.get_environment("NAKAMA_SERVER_KEY").strip_edges()
	if not local_mode() and key.is_empty() and FileAccess.file_exists(KEY_FILE):
		key = FileAccess.get_file_as_string(KEY_FILE).strip_edges()
	if key.is_empty():
		return ""
	return "Basic " + Marshalls.raw_to_base64((key + ":").to_utf8_buffer())


func _http(method: int, path: String, body: Dictionary = {}, basic := false) -> Dictionary:
	var base := server_url()
	if base.is_empty():
		return {"status": 0}
	var request := HTTPRequest.new()
	request.timeout = 12.0
	request.max_redirects = 0
	request.body_size_limit = 1048576
	add_child(request)
	var headers := PackedStringArray(["Content-Type: application/json",
		"Authorization: " + (_basic() if basic else "Bearer " + _token)])
	var data := "" if body.is_empty() else JSON.stringify(body)
	if request.request(base + "/v2/" + path, headers, method, data) != OK:
		request.queue_free()
		return {"status": 0}
	var response: Array = await request.request_completed
	request.queue_free()
	if response[0] != HTTPRequest.RESULT_SUCCESS:
		return {"status": 0}
	var json := JSON.new()
	var result := {}
	if json.parse(response[3].get_string_from_utf8()) == OK and json.data is Dictionary:
		result = json.data
	result.status = int(response[1])
	return result


func authenticate(email: String, password: String, nickname: String, register: bool) -> String:
	if _basic().is_empty():
		return "Clé client Nakama manquante. Configurez NAKAMA_SERVER_KEY ou .env, puis lancez Build.ps1."
	var path := "account/authenticate/email?create=" + ("true" if register else "false")
	if register:
		path += "&username=" + nickname.uri_encode()
	var session := await _http(HTTPClient.METHOD_POST, path, {"email": email, "password": password, "vars": {"bas7": PROTOCOL}}, true)
	if session.status == 0:
		return "Nakama est inaccessible. Vérifiez la connexion Internet."
	if session.status != 200:
		return "Adresse, pseudo ou mot de passe refusé." if register else "Adresse e-mail ou mot de passe incorrect."
	return await _load_session(session)


func _itch_payload(token: String) -> Dictionary:
	var key := token.strip_edges()
	# Le fournisseur Nakama construit lui-même l’en-tête Authorization.
	if key.to_lower().begins_with("bearer "):
		key = key.substr(7).strip_edges()
	return {"provider": "itchio", "payload": {"access_token": key}}


func _itch_bad_request(result: Dictionary) -> String:
	if int(result.get("code", 0)) == 9 and result.get("message") == "Mettez à jour le client Blades & Sorcery.":
		return "BAS7-ITCH-400 · Please update your version. Vérifiez aussi la version du serveur."
	if result.get("message", "").begins_with("Provider username invalid"):
		return "BAS7-ITCH-USERNAME · Le nom itch.io n'est pas compatible avec Nakama."
	return "BAS7-ITCH-REQUEST · Requête itch.io refusée par Nakama (HTTP 400, code %d)." % int(result.get("code", 0))


func authenticate_itch(token: String) -> String:
	if _basic().is_empty():
		return "Clé client Nakama manquante. Configurez NAKAMA_SERVER_KEY ou .env, puis lancez Build.ps1."
	var body := _itch_payload(token)
	body.vars = {"bas7": PROTOCOL}
	var session := await _http(HTTPClient.METHOD_POST, "account/authenticate?create=true", body, true)
	if session.status == 0:
		return "Nakama local est inaccessible. Démarrez Docker Compose." if local_mode() else "Nakama est inaccessible."
	if session.status == 400:
		return _itch_bad_request(session)
	if session.status == 401:
		return "Jeton itch.io refusé ou expiré. Relancez le jeu depuis l’application itch.io."
	if session.status == 404:
		return "Le serveur Nakama ne propose pas la connexion itch.io."
	if session.status == 503:
		return "Nakama ne peut pas vérifier votre profil itch.io. Réessayez plus tard."
	if session.status != 200:
		return "Connexion itch.io refusée par Nakama (HTTP %d)." % session.status
	return await _load_session(session)


func link_itch(token: String) -> String:
	if not await _valid_session():
		return "La session Nakama a expiré. Reconnectez-vous."
	var result := await _http(HTTPClient.METHOD_POST, "account/link", _itch_payload(token))
	if result.status == 0:
		return "Nakama est inaccessible. Vérifiez la connexion Internet."
	if result.status == 400:
		return _itch_bad_request(result)
	if result.status != 200:
		return "Association itch.io impossible. Cette identité est peut-être déjà associée à un autre compte."
	return ""


func _load_session(session: Dictionary) -> String:
	_set_session(session)
	var account := await _http(HTTPClient.METHOD_GET, "account")
	if account.status != 200:
		return "Impossible de charger le compte Nakama."
	uid = account.user.id
	username = account.user.username
	return await read_profile()


# Le lanceur Steam doit fournir un ticket frais après association au compte Nakama.
func authenticate_steam(ticket: String) -> String:
	if ticket.is_empty() or _basic().is_empty():
		return "Ticket Steam et clé Nakama requis."
	var session := await _http(HTTPClient.METHOD_POST, "account/authenticate/steam?create=false&sync=false",
		{"token": ticket, "vars": {"bas7": PROTOCOL}}, true)
	if session.status != 200:
		return "Connectez-vous à votre compte Nakama pour associer Steam."
	return await _load_session(session)


func link_steam(ticket: String) -> String:
	if ticket.is_empty() or uid.is_empty() or not await _valid_session():
		return "Session Nakama et ticket Steam requis."
	var before := uid
	var result := await _http(HTTPClient.METHOD_POST, "account/link/steam?sync=false", {"token": ticket})
	if result.status != 200 or uid != before:
		return "Association Steam refusée ou indisponible."
	return await read_profile()


func _set_session(session: Dictionary) -> void:
	_token = session.token
	_refresh = session.get("refresh_token", _refresh)
	var payload := _token.get_slice(".", 1).replace("-", "+").replace("_", "/")
	var claims: Dictionary = JSON.parse_string(Marshalls.base64_to_utf8(payload.rpad(ceili(payload.length() / 4.0) * 4, "=")))
	_expires = int(claims.exp)


func _valid_session() -> bool:
	if Time.get_unix_time_from_system() < _expires - 15:
		return true
	if _refreshing:
		return await refreshed
	_refreshing = true
	var result := await _http(HTTPClient.METHOD_POST, "account/session/refresh", {"token": _refresh}, true)
	if result.status == 200:
		_set_session(result)
	_refreshing = false
	_refresh_after = Time.get_ticks_msec() + 15000
	refreshed.emit(result.status == 200)
	return result.status == 200


func game_command(command: Dictionary) -> Dictionary:
	if not await _valid_session():
		return {"status": 0, "error": "Session indisponible. Reconnexion en cours…"}
	var body := command.duplicate()
	body.version = PROTOCOL
	var result := await _http(HTTPClient.METHOD_POST, "rpc/bas7?unwrap=true", body)
	if result.status != 200:
		result.error = result.get("message", "Nakama indisponible. Réessayez.")
		return result
	if result.get("profile") is Dictionary:
		profile = result.profile
		profile.unlockedHeroes = profile.heroes.size()
		profile.earned = {}
		profile.run = {}
	if result.get("state") is Dictionary:
		active_run = "" if result.state.phase == "ended" else result.state.runId
	elif command.type == "profile" or command.type == "leave":
		active_run = result.get("activeRun", "")
	return result


func read_profile() -> String:
	var result := await game_command({"type": "profile"})
	if not result.get("profile") is Dictionary:
		return result.get("error", "Impossible de charger le profil. Vérifiez la version du serveur.")
	return ""


func open_socket() -> bool:
	if not await _valid_session():
		return false
	var base := server_url(true)
	if base.is_empty():
		return false
	var peer := WebSocketPeer.new()
	peer.inbound_buffer_size = 131072
	peer.outbound_buffer_size = 65536
	peer.heartbeat_interval = 10
	if peer.connect_to_url(base + "/ws?lang=fr&status=false&format=json&token=" + _token.uri_encode()) != OK:
		return false
	var deadline := Time.get_ticks_msec() + 12000
	while peer.get_ready_state() == WebSocketPeer.STATE_CONNECTING and Time.get_ticks_msec() < deadline:
		peer.poll()
		await get_tree().process_frame
	if peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
		peer.close(-1)
		return false
	socket = peer
	_last_packet = Time.get_ticks_msec()
	_last_ping = _last_packet
	return true


func is_socket_ready() -> bool:
	return socket != null and socket.get_ready_state() == WebSocketPeer.STATE_OPEN


func write(packet: Dictionary) -> void:
	if socket != null and socket.send_text(JSON.stringify(packet)) != OK:
		socket.close(-1)


func _process(_delta: float) -> void:
	if socket == null:
		return
	socket.poll()
	var now := Time.get_ticks_msec()
	if socket.get_ready_state() != WebSocketPeer.STATE_OPEN or now - _last_packet > 35000:
		close()
		lost.emit()
		return
	while socket != null and socket.get_available_packet_count() > 0:
		var packet: Variant = JSON.parse_string(socket.get_packet().get_string_from_utf8())
		if packet is Dictionary:
			_last_packet = now
			packet_received.emit(packet)
	if now >= _refresh_after and not _refreshing and Time.get_unix_time_from_system() >= _expires - 15:
		_valid_session()
	if now - _last_ping >= 10000:
		_last_ping = now
		write({"cid": "ping", "ping": {}})


func close() -> void:
	if socket != null:
		socket.close(-1)
		socket = null


func _exit_tree() -> void:
	close()
