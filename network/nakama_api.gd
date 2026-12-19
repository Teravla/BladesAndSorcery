extends Node
## Transport Nakama JSON. Les jetons restent en mémoire, jamais dans les sauvegardes.

signal packet_received(packet: Dictionary)
signal lost
signal refreshed(ok: bool)

const HOST := "nakama.techops.tf"
const KEY_FILE := "res://network/nakama_client.txt"
const COLLECTION := "bas7_v1"
const ADVENTURE_CID_PREFIX := "adventure:"
const StorageCodec = preload("res://network/nakama_storage_codec.gd")

var uid := ""
var username := ""
var profile := {}
var adventures := {}
var socket: WebSocketPeer
var adventure_request_cid := ""
var adventure_request_counter := 0
var _version := "*"
var _profile_conflict := {}
var _token := ""
var _refresh := ""
var _expires := 0
var _refreshing := false
var _refresh_after := 0
var _last_packet := 0
var _last_ping := 0


func local_mode() -> bool:
	return OS.get_environment("BAS7_NAKAMA_LOCAL") == "1"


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
	var session := await _http(HTTPClient.METHOD_POST, path, {"email": email, "password": password}, true)
	if session.status == 0:
		return "Nakama est inaccessible. Vérifiez la connexion Internet."
	if session.status != 200:
		return "Adresse, pseudo ou mot de passe refusé." if register else "Adresse e-mail ou mot de passe incorrect."
	return await _load_session(session)


func authenticate_itch(token: String) -> String:
	if _basic().is_empty():
		return "Clé client Nakama manquante. Configurez NAKAMA_SERVER_KEY ou .env, puis lancez Build.ps1."
	var session := await _http(HTTPClient.METHOD_POST, "account/authenticate?create=true",
		{"provider": "itchio", "payload": {"access_token": token}}, true)
	if session.status == 0:
		return "Nakama est inaccessible. Vérifiez la connexion Internet."
	if session.status != 200:
		return "Connexion itch.io refusée ou indisponible. Vérifiez le serveur et réessayez."
	return await _load_session(session)


func link_itch(token: String) -> String:
	if not await _valid_session():
		return "La session Nakama a expiré. Reconnectez-vous."
	var result := await _http(HTTPClient.METHOD_POST, "account/link",
		{"provider": "itchio", "payload": {"access_token": token}})
	if result.status == 0:
		return "Nakama est inaccessible. Vérifiez la connexion Internet."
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
	var error := await read_profile()
	if not error.is_empty():
		return error
	adventures = {}
	var ids: Array = profile.get("solo", {}).keys()
	for start in range(0, ids.size(), 12):
		var batch := []
		for id in ids.slice(start, start + 12):
			batch.append({"collection": COLLECTION, "key": "solo_" + id, "user_id": uid})
		var result := await _http(HTTPClient.METHOD_POST, "storage", {"object_ids": batch})
		if result.status != 200 or result.get("objects", []).size() != batch.size():
			return "Impossible de charger toutes les aventures du compte."
		for obj in result.objects:
			var game: Variant = StorageCodec.decode_storage_value(obj.value)
			if not game is Dictionary or not game.get("id") is String or "solo_" + game.id != obj.key \
					or not preload("res://core/adventure.gd").is_valid(game):
				return "Une aventure Nakama est illisible."
			adventures[game.id] = game
	return ""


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


func read_profile() -> String:
	var result := await _http(HTTPClient.METHOD_POST, "storage",
		{"object_ids": [{"collection": COLLECTION, "key": "profile", "user_id": uid}]})
	if result.status != 200:
		return "Impossible de lire la progression Nakama."
	var objects: Array = result.get("objects", [])
	if objects.is_empty():
		profile = {"games": 0, "wins": 0, "best_floor": 0, "wallet": 0, "earned": {}, "run": {}}
		_version = "*"
	else:
		var data: Variant = StorageCodec.decode_storage_value(objects[0].value)
		var error := _profile_error(data)
		if not error.is_empty():
			return error
		profile = data
		_version = objects[0].version
	_profile_conflict.clear()
	return ""


func _profile_error(data: Variant) -> String:
	if not data is Dictionary or not data.get("run") is Dictionary or not data.get("earned") is Dictionary:
		return "Profil multijoueur illisible."
	if data.has("starters") and not preload("res://core/store.gd").valid_starters(data.starters):
		return "Choix de départ du profil illisibles."
	if not preload("res://core/skills.gd").valid_profile(data):
		return "Compétences du profil illisibles."
	return ""


func accept_profile_conflict() -> String:
	if _profile_conflict.is_empty():
		return ""
	var data: Variant = _profile_conflict.data
	var error := _profile_error(data)
	if not error.is_empty():
		return error
	profile = data
	_version = _profile_conflict.version
	_profile_conflict.clear()
	return ""


# Le marqueur contient uniquement la décision de départ et, pour une
# passation, le numéro de l’action et la place du successeur.
func _closure_key(code: String) -> String:
	return "closed_" + ("bas7/" + code).sha256_text()


func departures(saved: Dictionary) -> Dictionary:
	if not saved.get("code") is String or not saved.get("party") is Array or not await _valid_session():
		return {}
	var ids := []
	for member in saved.party:
		if not member is Dictionary or not member.get("uid") is String:
			return {}
		ids.append({"collection": COLLECTION, "key": _closure_key(saved.code), "user_id": member.uid})
	var result := await _http(HTTPClient.METHOD_POST, "storage", {"object_ids": ids})
	var markers := {}
	if result.status == 200:
		for object in result.get("objects", []):
			var value: Variant = StorageCodec.decode_storage_value(object.value)
			if value is Dictionary:
				markers[object.user_id] = value
	return markers


func save_profile(changes: Dictionary = {}, abandoned_code := "", marker := {"closed": true}) -> bool:
	_profile_conflict.clear()
	var snapshot := profile.duplicate(true)
	var serialized_snapshot := JSON.stringify(snapshot)
	var comparable_snapshot: Variant = JSON.parse_string(serialized_snapshot)
	if not await _valid_session():
		return false
	# Une version obsolète (double connexion, réponse perdue) ne peut pas écraser la nouvelle.
	var object := {"collection": COLLECTION, "key": "profile", "version": _version,
		"value": serialized_snapshot, "permission_read": 1, "permission_write": 1}
	var objects := [object]
	if not abandoned_code.is_empty():
		objects.append({"collection": COLLECTION, "key": _closure_key(abandoned_code),
			"value": JSON.stringify(marker), "permission_read": 2, "permission_write": 1})
	for id in changes:
		objects.append({"collection": COLLECTION, "key": "solo_" + id,
			"value": JSON.stringify(changes[id], "", true, true), "permission_read": 1, "permission_write": 1})
	for attempt in 3:
		if attempt > 0:
			await get_tree().create_timer(float(attempt)).timeout
		var result := await _http(HTTPClient.METHOD_PUT, "storage", {"objects": objects})
		if result.status == 200 and not result.get("acks", []).is_empty():
			for ack in result.acks:
				if ack.key == "profile":
					_version = ack.version
					return true
			return false
		if result.status > 0 and result.status < 500:
			# Si seule la réponse a été perdue, la version a changé mais
			# la même écriture est déjà durable. Ne jamais recréditer l'or.
			var check := await _http(HTTPClient.METHOD_POST, "storage",
				{"object_ids": [{"collection": COLLECTION, "key": "profile", "user_id": uid}]})
			if check.status == 200 and not check.get("objects", []).is_empty():
				var remote: Dictionary = check.objects[0]
				if StorageCodec.decode_storage_value(remote.value) == comparable_snapshot:
					_version = remote.version
					return true
				_profile_conflict = {"data": StorageCodec.decode_storage_value(remote.value),
					"version": remote.version}
			return false
	return false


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
