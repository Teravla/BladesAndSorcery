extends Node

signal connected
signal disconnected(reason: String)
signal message_received(message: Dictionary)
signal failed(reason: String)

const MAX_PACKET := 65536

var socket: WebSocketPeer
var _opened := false
var _closing := false
var _last_receive := 0
var _last_ping := 0


func connect_to_server(address: String) -> bool:
	if socket != null:
		failed.emit("Une connexion est déjà en cours.")
		return false
	var url := address.strip_edges()
	if not url.begins_with("ws://"):
		failed.emit("L’adresse doit commencer par ws://.")
		return false
	socket = WebSocketPeer.new()
	socket.inbound_buffer_size = MAX_PACKET
	socket.outbound_buffer_size = MAX_PACKET
	socket.max_queued_packets = 64
	socket.heartbeat_interval = 15.0
	var error := socket.connect_to_url(url)
	if error != OK:
		socket = null
		failed.emit("Connexion impossible : erreur %d." % error)
		return false
	_opened = false
	_closing = false
	set_process(true)
	return true


func send(message: Dictionary) -> bool:
	if socket == null or socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		failed.emit("Le serveur n’est pas connecté.")
		return false
	var text := JSON.stringify(message)
	if text.to_utf8_buffer().size() > MAX_PACKET:
		failed.emit("Le message dépasse la taille autorisée.")
		return false
	var error := socket.send_text(text)
	if error != OK:
		failed.emit("Envoi au serveur impossible : erreur %d." % error)
		return false
	return true


func close() -> void:
	if socket != null:
		_closing = true
		socket.close()


func _process(_delta: float) -> void:
	if socket == null:
		set_process(false)
		return
	socket.poll()
	var state := socket.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not _opened:
			_opened = true
			_last_receive = Time.get_ticks_msec()
			_last_ping = _last_receive
			connected.emit()
		while socket != null and socket.get_available_packet_count() > 0:
			var packet := socket.get_packet()
			if not socket.was_string_packet() or packet.size() > MAX_PACKET:
				failed.emit("Message serveur invalide.")
				socket.close(1003, "Invalid message")
				break
			var data: Variant = JSON.parse_string(packet.get_string_from_utf8())
			if not data is Dictionary or not data.get("type") is String:
				failed.emit("Réponse serveur illisible.")
				socket.close(1003, "Invalid message")
				break
			_last_receive = Time.get_ticks_msec()
			message_received.emit(data)
		if socket != null and not _closing:
			var now := Time.get_ticks_msec()
			if now - _last_receive > 40000:
				socket.close(-1)
			elif now - _last_ping >= 10000:
				_last_ping = now
				send({"type": "ping"})
	elif state == WebSocketPeer.STATE_CLOSED:
		var reason := "Connexion fermée." if _closing else "Connexion au serveur interrompue."
		socket = null
		_opened = false
		set_process(false)
		disconnected.emit(reason)
