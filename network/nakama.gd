extends "res://network/nakama_api.gd"
signal authenticated
signal message_received(message: Dictionary)
signal failed(reason: String)
signal disconnected(reason: String)

const Store = preload("res://core/store.gd")
var busy := false
var _connecting := false


func _ready() -> void:
	lost.connect(_recover)


func login(email: String, password: String, nickname: String, register: bool, starters: Dictionary = Store.DEFAULT_STARTERS, link_itch_account := false) -> void:
	if _connecting or socket != null:
		return
	if register and not Store.valid_starters(starters):
		failed.emit("Choix de départ invalides.")
		return
	_reset()
	_connecting = true
	var reason := await authenticate(email, password, nickname, register)
	if reason.is_empty() and link_itch_account:
		reason = await link_itch(OS.get_environment("ITCHIO_API_KEY"))
	await _finish_login(reason)


func login_itch(token: String) -> void:
	if _connecting or socket != null:
		return
	_reset()
	_connecting = true
	var reason := await authenticate_itch(token)
	await _finish_login(reason)


func _finish_login(reason: String) -> void:
	if reason.is_empty() and not await open_socket():
		reason = "Connexion temps réel à Nakama impossible."
	if not reason.is_empty():
		_connecting = false
		failed.emit(reason)
		return
	_connecting = false
	authenticated.emit()
	_welcome()


func _welcome(reason := "") -> void:
	message_received.emit({"type": "welcome", "reason": reason, "username": username, "progress": profile,
		"wallet": profile.wallet, "best_room": profile.best_floor, "resume": not active_run.is_empty()})


func _recover() -> void:
	_connecting = true
	message_received.emit({"type": "notice", "message": "Connexion perdue. Reconnexion à Nakama…"})
	while busy:
		await get_tree().process_frame
	if not _connecting:
		return
	var delay := 1.0
	while _connecting:
		await get_tree().create_timer(delay).timeout
		if not _connecting:
			return
		delay = minf(15.0, delay * 2.0)
		if await open_socket():
			_connecting = false
			await read_profile()
			_welcome()
			return


func sign_out() -> void:
	_connecting = false
	close()
	_reset()
	if not _token.is_empty() and await _valid_session():
		await _http(HTTPClient.METHOD_POST, "session/logout", {"token": _token, "refresh_token": _refresh})
	queue_free()


func _reset() -> void:
	_connecting = false
	active_run = ""
	profile = {}
	uid = ""


# Les anciennes scènes coopératives utilisent encore cette interface.
func send(_message: Dictionary) -> void:
	failed.emit("Mode de jeu obsolète. Ouvrez la taverne pour rejoindre une expédition.")
