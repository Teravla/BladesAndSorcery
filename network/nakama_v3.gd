extends Node

const Merchants = preload("res://core/merchant_catalog.gd")

signal state_received(state)
signal match_error(message)
signal matched
signal search_started
signal search_stopped
signal joining

const OP_RELAY := 51
const SELECTION_MS := 20000
const JOIN_TIMEOUT_MS := 20000
const ROOM_PREFIX := "bas-lobby2-"
const NakamaApi = preload("res://network/nakama_api.gd")
const Expedition = preload("res://core/expedition_v3.gd")

var nakama
var searching := false
var nonce := 0
var match_id := ""
var dungeon := ""
var _expected: Array[String] = []
var _sessions: Dictionary = {}
var _slot := 0
var _host_id := ""
var _is_host := false
var _started := false
var _joining := false
var _join_deadline := 0
var _selection_deadline := 0
var _engine = Expedition.new()
var _last_state: Dictionary = {}


func start(client) -> void:
	nakama = client
	if not nakama.packet_received.is_connected(_packet):
		nakama.packet_received.connect(_packet)


func stop() -> void:
	leave_match()
	if is_instance_valid(nakama) and nakama.packet_received.is_connected(_packet):
		nakama.packet_received.disconnect(_packet)


func search(dungeon: String = "dungeon_01") -> void:
	if searching or _joining or not match_id.is_empty():
		return
	self.dungeon = dungeon
	searching = true
	_slot = 0
	search_started.emit()
	_join_slot()


func _join_slot() -> void:
	_next_request()
	nakama.adventure_request_cid = _cid()
	_joining = true
	_join_deadline = Time.get_ticks_msec() + JOIN_TIMEOUT_MS
	joining.emit()
	nakama.write({"cid": _cid(), "match_create": {
		"name": ROOM_PREFIX + dungeon + "-" + str(_slot)}})


func cancel() -> void:
	if searching:
		if not match_id.is_empty():
			nakama.write({"match_leave": {"match_id": match_id}})
		_reset_match()
		search_stopped.emit()


func select_hero(hero: String) -> void:
	_submit({"type": "select", "hero": hero})


func ready(value: bool) -> void:
	_submit({"type": "ready" if value else "unready"})


func vote_leader(user_id: String) -> void:
	_submit({"type": "leader", "target": user_id})


func attack(target: String) -> void:
	_submit({"type": "attack", "target": target})


func potion(target: String = "") -> void:
	_submit({"type": "potion", "target": target if not target.is_empty() else nakama.uid})


func escape(value: bool) -> void:
	_submit({"type": "escape" if value else "continue"})


func next_room() -> void:
	_submit({"type": "next_room"})


func bodyguard(target: String) -> void:
	_submit({"type": "bodyguard", "target": target})


func reanimate() -> void:
	_submit({"type": "reanimate"})


func leave_match() -> void:
	if searching:
		cancel()
		return
	if not match_id.is_empty():
		nakama.write({"match_leave": {"match_id": match_id}})
	_reset_match()


func _process(_delta: float) -> void:
	if _join_deadline > 0 and not _started and Time.get_ticks_msec() >= _join_deadline:
		if match_id.is_empty():
			leave_match()
			match_error.emit("La connexion au salon a expiré. Relancez la recherche.")
		else:
			push_warning("Le salon ne répond pas ; recherche d'un autre salon.")
			_try_next_slot()
		return
	if _is_host and _started and _engine.snapshot().phase == "selection" \
			and Time.get_ticks_msec() >= _selection_deadline:
		_engine.finish_selection()
		_publish_state()


func _submit(action: Dictionary) -> void:
	if match_id.is_empty() or not _started:
		return
	if _is_host:
		_apply_action(nakama.uid, action)
	else:
		_relay_to_host({"kind": "command", "actor": nakama.uid, "action": action})


func _packet(packet: Dictionary) -> void:
	var cid := str(packet.get("cid", ""))
	if packet.has("error"):
		if cid == _cid() and (searching or _joining):
			search_stopped.emit()
			_reset_match()
			match_error.emit("Nakama a refusé la demande de groupe.")
		return
	if packet.has("match"):
		if _joining and cid == _cid() and nakama.adventure_request_cid == cid:
			_joined(packet.match)
		return
	if packet.has("match_presence_event"):
		_presence(packet.match_presence_event)
		return
	if packet.has("match_data"):
		_receive(packet.match_data)


func _joined(room: Dictionary) -> void:
	if room.get("match_id", "").is_empty():
		match_error.emit("Nakama n'a pas rejoint le salon relayé.")
		_reset_match()
		return
	_joining = false
	_release_request()
	match_id = room.match_id
	_sessions.clear()
	var own: Dictionary = room.get("self", {})
	if own.get("user_id", "") != nakama.uid or str(own.get("session_id", "")).is_empty():
		leave_match()
		match_error.emit("Présence Nakama invalide dans le salon.")
		return
	_sessions[nakama.uid] = own
	for presence in room.get("presences", []):
		if presence.user_id == nakama.uid:
			_try_next_slot()
			return
		_sessions[presence.user_id] = presence
	if _sessions.size() == 1:
		_become_host()
	else:
		_greet_room()


func _presence(event: Dictionary) -> void:
	if event.get("match_id", "") != match_id:
		return
	for presence in event.get("joins", []):
		var existing: Dictionary = _sessions.get(presence.user_id, {})
		if not existing.is_empty() and existing.get("session_id") != presence.session_id:
			if _is_host:
				_send_relay({"kind": "unavailable"}, [presence])
			continue
		_sessions[presence.user_id] = presence
		if _is_host and _started and presence.user_id not in _expected:
			_consider_player(presence)
	var changed := false
	for presence in event.get("leaves", []):
		if _sessions.get(presence.user_id, {}).get("session_id", "") == presence.session_id:
			_sessions.erase(presence.user_id)
			if _is_host and _started and presence.user_id in _expected:
				if _engine.snapshot().phase == "selection":
					if _engine.remove_player(presence.user_id):
						_expected.erase(presence.user_id)
						changed = true
				else:
					_engine.set_connected(presence.user_id, false)
					changed = true
	_refresh_host()
	if changed:
		_publish_state()
	if searching and not _started and not _joining:
		if _sessions.size() == 1:
			_become_host()
		else:
			_greet_room()


func _refresh_host() -> void:
	if not _started or _sessions.has(_host_id):
		return
	var connected := []
	for user_id in _expected:
		if _sessions.has(user_id):
			connected.append(user_id)
	connected.sort()
	if connected.is_empty():
		return
	var next_host: String = connected[0]
	_host_id = next_host
	_is_host = nakama.uid == _host_id
	if _is_host and not _last_state.is_empty():
		if not _engine.restore(_last_state):
			leave_match()
			match_error.emit("Impossible de reprendre l'expédition après le départ de l'hôte.")
			return
		_started = true
		for user_id in _expected.duplicate():
			if _engine.snapshot().phase == "selection" and not _sessions.has(user_id):
				if _engine.remove_player(user_id):
					_expected.erase(user_id)
			else:
				_engine.set_connected(user_id, _sessions.has(user_id))
		_publish_state()
		for user_id in _sessions:
			if user_id not in _expected:
				_consider_player(_sessions[user_id])


func _become_host() -> void:
	_host_id = nakama.uid
	_is_host = true
	_expected = [nakama.uid]
	var own: Dictionary = _sessions[nakama.uid]
	_started = _engine.start([{"userId": nakama.uid,
		"username": str(own.get("username", nakama.uid))}], dungeon, randi())
	if not _started:
		leave_match()
		match_error.emit("Impossible de créer l'expédition.")
		return
	var gear := Merchants.equipped(nakama.profile)
	if not gear.is_empty():
		_engine.set_equipment(nakama.uid, gear)
	_selection_deadline = Time.get_ticks_msec() + SELECTION_MS
	_join_deadline = 0
	searching = false
	matched.emit()
	_publish_state()


func _greet_room() -> void:
	var recipients := []
	for user_id in _sessions:
		if user_id != nakama.uid:
			recipients.append(_sessions[user_id])
	if not recipients.is_empty():
		_send_relay({"kind": "hello"}, recipients)


func _consider_player(presence: Dictionary) -> void:
	if _engine.snapshot().phase != "selection" or Time.get_ticks_msec() >= _selection_deadline \
			or _expected.size() >= 4:
		_send_relay({"kind": "unavailable"}, [presence])
		return
	var user_id: String = presence.user_id
	if not _engine.add_player({"userId": user_id, "username": str(presence.get("username", user_id))}):
		match_error.emit("Impossible d'ajouter un joueur au groupe.")
		_send_relay({"kind": "unavailable"}, [presence])
		return
	_expected.append(user_id)
	_publish_state()


func _try_next_slot() -> void:
	if not match_id.is_empty():
		nakama.write({"match_leave": {"match_id": match_id}})
	match_id = ""
	_sessions.clear()
	_expected.clear()
	_host_id = ""
	_is_host = false
	_started = false
	_last_state = {}
	_selection_deadline = 0
	_slot += 1
	_join_slot()


func _apply_action(actor: String, action: Dictionary) -> void:
	if _started and _engine.snapshot().phase == "selection" \
			and Time.get_ticks_msec() >= _selection_deadline:
		_engine.finish_selection()
		_publish_state()
		return
	if not _started or not _engine.apply_action(actor, action):
		match_error.emit("Action refusée : vérifie le tour, la cible ou la capacité.")
		return
	_publish_state()


func _publish_state() -> void:
	if not _is_host:
		return
	_last_state = _engine.snapshot()
	if _last_state.phase == "selection":
		_last_state["selectionRemainingMs"] = maxi(0, _selection_deadline - Time.get_ticks_msec())
	state_received.emit(_last_state)
	_relay_to_all({"kind": "state", "state": _last_state})


func _relay_to_host(message: Dictionary) -> void:
	var host_presence: Dictionary = _sessions.get(_host_id, {})
	if host_presence.is_empty() or _host_id == nakama.uid:
		return
	_send_relay(message, [host_presence])


func _relay_to_all(message: Dictionary) -> void:
	var recipients := []
	for user_id in _expected:
		if user_id != nakama.uid and _sessions.has(user_id):
			recipients.append(_sessions[user_id])
	if not recipients.is_empty():
		_send_relay(message, recipients)


func _send_relay(message: Dictionary, presences: Array) -> void:
	if match_id.is_empty():
		return
	var outbound := message.duplicate(true)
	if outbound.get("kind") == "state":
		if outbound.state.phase == "selection":
			outbound.state["selectionRemainingMs"] = maxi(0, _selection_deadline - Time.get_ticks_msec())
		outbound.state["rngState"] = str(outbound.state.rngState)
	nakama.write({
		"match_data_send": {
			"match_id": match_id,
			"op_code": str(OP_RELAY),
			"presences": presences,
			"data": Marshalls.raw_to_base64(JSON.stringify(outbound).to_utf8_buffer()),
			"reliable": true,
		}
	})


func _receive(event: Dictionary) -> void:
	if event.get("match_id", "") != match_id or int(event.get("op_code", -1)) != OP_RELAY:
		return
	var sender: Dictionary = event.get("presence", {})
	var sender_id: String = str(sender.get("user_id", ""))
	if _sessions.get(sender_id, {}).get("session_id", "") != sender.get("session_id", ""):
		return
	var payload: Variant = JSON.parse_string(Marshalls.base64_to_utf8(event.data))
	if not payload is Dictionary:
		return
	if payload.get("kind") == "hello" and _is_host and _started:
		if sender_id in _expected:
			_send_relay({"kind": "state", "state": _last_state}, [sender])
		else:
			_consider_player(sender)
	elif payload.get("kind") == "unavailable" and searching and not _started:
		_try_next_slot()
	elif payload.get("kind") == "command" and _is_host:
		if sender_id in _expected and payload.get("actor", "") == sender_id \
				and payload.get("action") is Dictionary:
			_apply_action(sender_id, payload.action)
	elif payload.get("kind") == "state" \
			and (sender_id == _host_id or (searching and not _started and _host_id.is_empty())) \
			and payload.get("state") is Dictionary:
		var players: Variant = payload.state.get("players")
		if not players is Array or players.is_empty() or players.size() > 4 \
				or not players.any(func(player): return player is Dictionary and player.get("userId") == nakama.uid):
			match_error.emit("Composition du groupe reçue invalide.")
			return
		var rng_state: Variant = payload.state.get("rngState")
		if not rng_state is String or not rng_state.is_valid_int():
			match_error.emit("État de l'expédition reçu invalide.")
			return
		if payload.state.get("phase") == "selection":
			var remaining: Variant = payload.state.get("selectionRemainingMs")
			if not (remaining is int or remaining is float) or remaining < 0 or remaining > SELECTION_MS:
				match_error.emit("Délai de sélection reçu invalide.")
				return
			var deadline := Time.get_ticks_msec() + int(remaining)
			if _started and _selection_deadline > 0:
				deadline = mini(deadline, _selection_deadline)
			_selection_deadline = deadline
			payload.state.selectionRemainingMs = maxi(0, deadline - Time.get_ticks_msec())
		else:
			_selection_deadline = 0
		payload.state.rngState = int(rng_state)
		_expected.clear()
		for player in players:
			_expected.append(str(player.userId))
		var first_state := not _started
		if first_state:
			_host_id = sender_id
			searching = false
			matched.emit()
		_last_state = payload.state
		_started = true
		_join_deadline = 0
		state_received.emit(_last_state)
		if first_state and _last_state.phase == "selection":
			var gear := Merchants.equipped(nakama.profile)
			if not gear.is_empty():
				_submit({"type": "equipment", "slots": gear})


func _reset_match() -> void:
	_release_request()
	searching = false
	match_id = ""
	_expected.clear()
	_sessions.clear()
	_slot = 0
	_host_id = ""
	_is_host = false
	_started = false
	_joining = false
	_join_deadline = 0
	_selection_deadline = 0
	_last_state = {}


func _cid() -> String:
	return NakamaApi.ADVENTURE_CID_PREFIX + str(nonce)


func _next_request() -> void:
	nakama.adventure_request_counter += 1
	nonce = nakama.adventure_request_counter


func _release_request() -> void:
	if is_instance_valid(nakama) and nakama.adventure_request_cid == _cid():
		nakama.adventure_request_cid = ""
