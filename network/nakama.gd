extends "res://network/nakama_api.gd"
## Match relayé. Le chef sérialise les propositions. Chaque membre valide et
## sauvegarde la révision avant que le chef n'autorise la suivante.

signal authenticated
signal message_received(message: Dictionary)
signal failed(reason: String)
signal disconnected(reason: String)

const Run = preload("res://network/nakama_run.gd")
const Store = preload("res://core/store.gd")
const PROTOCOL := "bas7coop8"
const OP := 701

var channel := PROTOCOL
var code := ""
var party := []
var run: Run
var busy := false
var ready_to_act := false
var searching := false
var _ticket := ""
var _match_id := ""
var _hero := {}
var _sessions := {}
var _acks := {}
var _expected := []
var _joining := false
var _connecting := false
var _nonce := 0
var _last_hello := 0
var _deadline := 0
var _waiting := false
var _last_display := ""
var _checking_closed := false
var _next_check := 0
# Une commande en attente par membre pour les votes et les sacs. Les actions
# de combat restent soumises au numéro exact du tour.
var _pending_actions := {}
const CONCURRENT := ["agree", "cancel_escape", "pick", "confirm_loot", "deposit", "withdraw",
	"equip", "unequip", "swap", "equip_shared", "unequip_shared", "sell", "ready", "unready"]


func _ready() -> void:
	packet_received.connect(_packet)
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
	if reason.is_empty() and register and _version == "*":
		profile.starters = starters.duplicate()
		if not await save_profile():
			reason = "Compte créé mais choix non enregistrés. Réessayez la création avec les mêmes identifiants."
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
	if _closed(profile.run, await departures(profile.run)):
		profile.run = {}
		if not await save_profile():
			_storage_error()
			return
	_connecting = false
	authenticated.emit()
	_welcome()


func _welcome(reason := "") -> void:
	message_received.emit({"type": "welcome", "reason": reason, "username": username, "progress": profile,
		"wallet": profile.wallet, "best_room": profile.best_floor, "resume": not profile.run.is_empty()})


func _recover() -> void:
	_connecting = true
	ready_to_act = false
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
			_ticket = ""
			if not code.is_empty():
				_enter()
			elif searching:
				_search()
			else:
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
	_nonce += 1
	_match_id = ""
	_ticket = ""
	code = ""
	party = []
	run = null
	_pending_actions.clear()
	_sessions.clear()
	_acks.clear()
	_expected.clear()
	_joining = false
	_waiting = false
	searching = false
	ready_to_act = false
	_deadline = 0
	_last_display = ""


func send(message: Dictionary) -> void:
	if message.type == "leave" and _connecting and not busy and not code.is_empty():
		_reset()
		_welcome()
		return
	if message.type == "act" and run != null and _leader(uid) and (busy or not ready_to_act) \
			and _queue_action(uid, message.command, _seq()):
		return
	if socket == null or _connecting or busy:
		failed.emit("Synchronisation en cours…")
		return
	match message.type:
		"leave":
			_leave(false)
		"depart", "abandon", "transfer":
			if profile.run.is_empty():
				return
			var saved: Dictionary = profile.run
			var active: Array = saved.get("active", saved.party.map(func(p): return p.name))
			var host: bool = saved.get("host", saved.party[0].name) == username
			if message.type == "transfer":
				var next: Variant = message.get("index")
				if not host or run == null or not ready_to_act or _waiting or active.size() <= 2 \
						or not next is int or next < 0 or next >= active.size() or active[next] == username:
					failed.emit("Le transfert nécessite un groupe présent et synchronisé de trois joueurs ou plus.")
					return
				_leave(true, false, {"handover": next, "seq": _seq()})
			elif active.size() <= 2 or (host and message.type == "abandon"):
				_leave(true)
			elif not host and message.type == "depart":
				_leave(true, false, {"left": true})
			else:
				failed.emit("Seul l’hôte peut dissoudre ce groupe.")
		"resume":
			_next_check = 0
			if not code.is_empty() or searching or profile.run.is_empty():
				return
			run = Run.new()
			if not run.restore(profile.run):
				# Conserver la sauvegarde si cette version ne peut pas la rejouer.
				run = null
				failed.emit("Cette sauvegarde est incompatible.")
				return
			code = run.data.code
			party = run.members()
			for member in party:
				if member.uid == uid:
					_hero = member.hero
			_enter()
		"create", "join", "matchmake":
			if searching or not code.is_empty() or not profile.run.is_empty():
				failed.emit("Reprenez ou abandonnez d’abord la partie en cours.")
				return
			if not Run.valid_hero(message.hero, profile):
				failed.emit("Vérifiez le nom du héros et les choix débloqués.")
				return
			_hero = message.hero
			if message.type == "matchmake":
				_search()
				return
			if message.type == "create":
				code = _invite(uid, Crypto.new().generate_random_bytes(8).hex_encode())
			else:
				var value: String = message.code.strip_edges().to_lower()
				if value.length() != 32 or not value.is_valid_hex_number() or _owns(value, uid):
					failed.emit("Code d’invitation invalide.")
					return
				code = value
			_enter()
		"start":
			if not _leader(uid) or (not _expected.is_empty() and party.size() != _expected.size()):
				failed.emit("Attendez l’arrivée de tous les joueurs du groupe.")
				return
			if run != null or party.size() < 2 or not _all_present():
				failed.emit("Le chef peut démarrer avec 2 à 4 joueurs connectés.")
				return
			run = Run.new()
			if not run.start(code, party, Crypto.new().generate_random_bytes(4).decode_u32(0)):
				run = null
				failed.emit("Impossible de démarrer la partie.")
				return
			_commit()
		"act":
			if run == null or not ready_to_act or _waiting or run.finished():
				failed.emit("Attendez la synchronisation du groupe.")
				return
			if _leader(uid):
				_propose(uid, message.command)
			else:
				_waiting = true
				_deadline = Time.get_ticks_msec() + 15000
				_relay({"type": "act", "seq": _seq(), "command": message.command}, party[0].uid)


# Un joueur peut quitter depuis le menu, ou fermer le jeu avant que le
# relais n’arrive. Nakama lie chaque décision à son auteur authentifié.
func _closed(saved: Dictionary, markers: Dictionary) -> bool:
	if saved.is_empty():
		return false
	var active: Array = saved.get("active", saved.party.map(func(p): return p.name))
	var leader: String = saved.get("host", saved.party[0].name)
	for step in saved.party.size():
		var transfer := false
		for member in saved.party:
			var decision: Dictionary = markers.get(member.uid, {})
			if member.name not in active:
				continue
			if decision.get("closed") == true and (leader == member.name or active.size() <= 2):
				return true
			if member.name == leader and decision.has("handover"):
				var index := int(decision.handover)
				if index >= 0 and index < active.size():
					active = active.duplicate()
					leader = active[index]
					active.erase(member.name)
					transfer = true
					break
		if not transfer:
			break
	return false


func check_closed() -> void:
	if _checking_closed or busy or _connecting or profile.get("run", {}).is_empty():
		return
	var saved: Dictionary = profile.run
	var nonce := _nonce
	var seq := _seq()
	_checking_closed = true
	_next_check = Time.get_ticks_msec() + 3000
	var markers := await departures(saved)
	_checking_closed = false
	if nonce != _nonce or busy or seq != _seq() or profile.run.get("code") != saved.code:
		return
	if _closed(saved, markers):
		_leave(true, true)
		return
	if run == null or run.finished() or _match_id.is_empty():
		return
	var leader: Dictionary = party[0]
	var decision: Dictionary = markers.get(leader.uid, {})
	if decision.has("handover") and decision.get("seq") == _seq():
		# Tous les réplicas rejouent la même passation à la même révision.
		var move := run.encode(leader.uid, {"type": "depart", "index": decision.handover})
		if run.apply(move, profile, username):
			party = run.members()
			_acks.clear()
			_joining = false
			_commit()
		return
	if leader.uid != uid:
		return
	for p in party:
		if p.uid == uid or markers.get(p.uid, {}).get("left") != true:
			continue
		if party.size() <= 2:
			_leave(true)
		else:
			var move := run.encode(p.uid, {"type": "depart"})
			if run.apply(move, profile, username):
				party = run.members()
				_commit()
		return


func _leave(abandon: bool, remote := false, marker := {"closed": true}) -> void:
	var clear_run := abandon or (run != null and run.finished())
	if clear_run and not profile.run.is_empty():
		var saved: Dictionary = profile.run
		var notify := abandon and not remote and (run == null or not run.finished())
		busy = true
		ready_to_act = false
		profile.run = {}
		var ok := await save_profile({}, saved.code if notify else "", marker)
		busy = false
		if not ok:
			profile.run = saved
			_storage_error()
			return
		if notify:
			_relay({"type": "closed"})

	if not _ticket.is_empty():
		write({"matchmaker_remove": {"ticket": _ticket}})
	if not _match_id.is_empty():
		write({"match_leave": {"match_id": _match_id}})
	_reset()
	_welcome("Le groupe a été dissous. L’aventure est terminée." if remote else "")


func _storage_error() -> void:
	_connecting = false
	close()
	_reset()
	disconnected.emit("Écriture refusée ou interrompue. Vérifiez que le compte n’est pas utilisé ailleurs.")


func _search() -> void:
	searching = true
	_nonce += 1
	var level := int(profile.best_floor)
	var query := "+properties.game:%s +properties.level:>=%d +properties.level:<=%d" % [channel, maxi(0, level - 10), level + 10]
	write({"cid": str(_nonce), "matchmaker_add": {"min_count": 2, "max_count": 4,
		"query": query, "string_properties": {"game": channel, "salt": Crypto.new().generate_random_bytes(8).hex_encode()},
		"numeric_properties": {"level": level}}})
	message_received.emit({"type": "search"})


# Le code désigne un salon nommé et identifie son chef même après une coupure.
static func _invite(owner: String, salt: String) -> String:
	return salt + (salt + owner).sha256_text().left(16)


static func _owns(value: String, id: String) -> bool:
	return not value.is_empty() and value == _invite(id, value.left(16))


# Le code reste stable après transfert. Seul le journal désigne ensuite l’hôte.
func _leader(id: String) -> bool:
	return id == party[0].uid if run != null and not party.is_empty() else _owns(code, id)


func _enter() -> void:
	_nonce += 1
	_joining = true
	_last_display = ""
	_match_id = ""
	_pending_actions.clear()
	_sessions.clear()
	_acks.clear()
	_waiting = false
	ready_to_act = false
	_deadline = Time.get_ticks_msec() + 15000
	write({"cid": str(_nonce), "match_create": {"name": (PROTOCOL + code).sha256_text()}})
	message_received.emit({"type": "notice", "message": "Connexion au groupe…"})


func _packet(packet: Dictionary) -> void:
	var cid: String = str(packet.get("cid", ""))
	if cid.begins_with(ADVENTURE_CID_PREFIX):
		if cid != adventure_request_cid:
			if packet.has("matchmaker_ticket"):
				write({"matchmaker_remove": {"ticket": packet.matchmaker_ticket.ticket}})
			elif packet.has("match"):
				write({"match_leave": {"match_id": packet.match.match_id}})
		return
	var current: bool = packet.get("cid") == str(_nonce)
	if packet.has("error"):
		if current:
			_reset()
			_welcome()
			failed.emit("Nakama a refusé la demande de groupe.")
		return
	if packet.has("matchmaker_ticket"):
		var ticket: String = packet.matchmaker_ticket.ticket
		if current and searching:
			_ticket = ticket
		else:
			write({"matchmaker_remove": {"ticket": ticket}})
	elif packet.has("matchmaker_matched") and searching and packet.matchmaker_matched.ticket == _ticket:
		# Salon nommé stable pour que les joueurs puissent revenir après
		# expiration du jeton de matchmaking, même si tous ont quitté.
		_expected = []
		var sessions := []
		for user in packet.matchmaker_matched.users:
			_expected.append(user.presence.user_id)
			sessions.append(user.presence.session_id + str(user.string_properties.get("salt", "")))
		_expected.sort()
		sessions.sort()
		searching = false
		_ticket = ""
		code = _invite(_expected[0], "".join(sessions).sha256_text().left(16))
		_enter()
	elif packet.has("match"):
		var room: Dictionary = packet.match
		if not current or not _joining:
			write({"match_leave": {"match_id": room.match_id}})
			return
		_match_id = room.match_id
		_sessions[uid] = room.self
		for p in room.get("presences", []):
			if p.user_id != uid:
				_sessions[p.user_id] = p
		if _leader(uid):
			_joining = false
			if run == null:
				if party.is_empty():
					party.append({"uid": uid, "name": username, "hero": _hero})
				party = party.filter(func(p): return _sessions.has(p.uid))
				_lobby()
			else:
				_acks[uid] = _seq()
				_sync()
			_relay({"type": "identify"})
		else:
			_hello()
	elif packet.has("match_presence_event"):
		_presence(packet.match_presence_event)
	elif packet.has("match_data"):
		var event: Dictionary = packet.match_data
		if event.match_id != _match_id or int(event.get("op_code", 0)) != OP:
			return
		var sender: String = event.presence.user_id
		if sender == uid or _sessions.get(sender, {}).get("session_id") != event.presence.session_id:
			return
		var json := JSON.new()
		if json.parse(Marshalls.base64_to_utf8(event.data)) == OK and json.data is Dictionary:
			_receive(sender, json.data)


func _presence(event: Dictionary) -> void:
	if event.match_id != _match_id:
		return
	for p in event.get("joins", []):
		if p.user_id != uid:
			_sessions[p.user_id] = p
			if _leader(p.user_id):
				_hello()
	for p in event.get("leaves", []):
		if _sessions.get(p.user_id, {}).get("session_id") != p.session_id:
			continue
		_sessions.erase(p.user_id)
		_pending_actions.clear()
		_acks.erase(p.user_id)
		if _member(p.user_id).is_empty():
			continue
		if run != null:
			ready_to_act = false
			_show_game()
		elif _leader(uid):
			party.erase(_member(p.user_id))
			_lobby()
		elif _leader(p.user_id):
			_leave(false)
			failed.emit("Le chef a quitté la salle.")


func _member(id: String) -> Dictionary:
	for member in party:
		if member.uid == id:
			return member
	return {}


func _all_present() -> bool:
	for member in party:
		if not _sessions.has(member.uid):
			return false
	return true


func _relay(data: Dictionary, target := "") -> void:
	if _match_id.is_empty():
		return
	var recipients := []
	for id in _sessions:
		if id == uid:
			continue
		if (not target.is_empty() and id == target) or (target.is_empty() and not _member(id).is_empty()):
			recipients.append(_sessions[id])
	if recipients.is_empty():
		return
	write({"match_data_send": {"match_id": _match_id, "op_code": str(OP), "presences": recipients,
		"data": Marshalls.raw_to_base64(JSON.stringify(data).to_utf8_buffer()), "reliable": true}})


func _seq() -> int:
	return -1 if run == null else run.data.moves.size()


func _hello() -> void:
	_last_hello = Time.get_ticks_msec()
	for id in _sessions:
		if _leader(id):
			_relay({"type": "hello", "hero": _hero, "seq": _seq(),
				"digest": run.digest if run != null else "", "proof": (code + _sessions[uid].session_id).sha256_text()}, id)
			return
	if run != null:
		_joining = false
		_show_game()


func _lobby() -> void:
	if _leader(uid):
		_relay({"type": "lobby", "party": party})
	var players := []
	for member in party:
		players.append({"name": member.name, "online": _sessions.has(member.uid), "hero": member.hero})
	message_received.emit({"type": "lobby", "code": code, "owner": party[0].name, "players": players,
		"public": not _expected.is_empty()})


func _receive(sender: String, msg: Dictionary) -> void:
	var kind: Variant = msg.get("type")
	if kind == "closed" and not _member(sender).is_empty():
		_next_check = 0
		check_closed()
		return
	if _leader(uid):
		if kind == "hello" and not busy and msg.get("proof") == (code + _sessions[sender].session_id).sha256_text():
			_admit(sender, msg)
		elif kind == "act" and msg.get("command") is Dictionary and not _member(sender).is_empty():
			if msg.get("seq") == _seq() and ready_to_act and not busy:
				_propose(sender, msg.command)
			elif not _queue_action(sender, msg.command, msg.get("seq")):
				_relay({"type": "denied"}, sender)
		return
	if not _leader(sender):
		return
	match kind:
		"identify":
			_hello()
		"rejected":
			_leave(false)
			failed.emit("Groupe complet, déjà lancé ou invitation invalide.")
		"desync":
			_desync()
		"denied":
			_waiting = false
			failed.emit("Action refusée. Vérifiez le tour, la cible ou la disponibilité de l’objet.")
		"lobby", "start":
			if run != null or not Run.valid_party(msg.get("party")) or msg.party[0].uid != sender:
				return
			party = msg.party
			var mine := _member(uid)
			if mine.is_empty() or mine.name != username or mine.hero != _hero:
				return
			_joining = false
			if kind == "lobby":
				_lobby()
			elif msg.get("seed") is float and msg.seed >= 0 and msg.seed <= 4294967295:
				run = Run.new()
				if not run.start(code, party, int(msg.seed)):
					_storage_error()
					return
				_commit()
		"move":
			if busy or run == null or msg.get("seq") != _seq() + 1:
				return
			var boundary: Variant = msg.get("common_moves")
			if not (boundary is int or boundary is float) or not is_finite(boundary) \
					or boundary != floor(boundary) or boundary < 0:
				_desync()
				return
			if int(boundary) != int(run.data.common_moves):
				if int(run.data.common_moves) != _seq() or int(boundary) < _seq():
					_desync()
					return
				var prefix: Dictionary = run.data.duplicate(true)
				prefix.common_moves = int(boundary)
				var adjusted := Run.new()
				if not adjusted.restore(prefix):
					_desync()
					return
				run = adjusted
			if not run.apply(msg.get("move"), profile, username) or msg.get("digest") != run.digest:
				_desync()
				return
			party = run.members()
			_commit()
		"sync":
			if run != null and msg.get("seq") == _seq() and not busy:
				_joining = false
				_waiting = false
				ready_to_act = msg.get("ready") == true
				_show_game()


func _admit(sender: String, msg: Dictionary) -> void:
	if _member(sender).is_empty():
		if run != null or party.size() >= 4 or (not _expected.is_empty() and sender not in _expected) \
				or not Run.valid_hero(msg.get("hero")) or msg.get("seq") != -1:
			_relay({"type": "rejected"}, sender)
			return
		party.append({"uid": sender, "name": _sessions[sender].username, "hero": msg.hero})
	if run == null:
		_lobby()
	elif msg.get("seq") == _seq():
		if msg.get("digest") != run.digest:
			_relay({"type": "desync"}, sender)
			failed.emit("État différent pour un joueur. Vérifiez la version du jeu.")
			return
		_acks[sender] = _seq()
		_sync()
	elif _seq() == 0 and msg.get("seq") == -1:
		_relay({"type": "start", "seed": run.data.seed, "party": party}, sender)
	elif msg.get("seq") is float and msg.seq >= maxi(0, _seq() - 4) and msg.seq < _seq() and msg.seq == floor(msg.seq):
		# Plusieurs départs peuvent avoir eu lieu pendant une coupure.
		var next := int(msg.seq) + 1
		var digest := run.digest
		if next < _seq():
			var prefix := run.data.duplicate()
			prefix.moves = run.data.moves.slice(0, next)
			var intermediate := Run.new()
			if not intermediate.restore(prefix):
				_relay({"type": "desync"}, sender)
				return
			digest = intermediate.digest
		_relay({"type": "move", "seq": next, "move": run.data.moves[next - 1], "digest": digest,
			"common_moves": run.data.common_moves}, sender)
	else:
		_relay({"type": "rejected"}, sender)


func _desync() -> void:
	close()
	_reset()
	disconnected.emit("Parties incompatibles. Vérifiez la version du jeu.")


func _queue_action(actor: String, command: Dictionary, seq: Variant) -> bool:
	if run == null or _connecting or profile.run.is_empty() or not _all_present() or _pending_actions.has(actor):
		return false
	if not (seq is int or seq is float) or seq < _seq() - party.size() or seq > _seq():
		return false
	if command.get("type") not in CONCURRENT or command.get("room") != run.state.room or run.finished():
		return false
	_pending_actions[actor] = command
	return true


func _propose(actor: String, command: Dictionary) -> void:
	# Les départs passent obligatoirement par un marqueur Nakama authentifié.
	if command.get("type") != "depart" and command.get("room", run.state.room) == run.state.room \
			and run.apply(run.encode(actor, command), profile, username):
		_commit()
	elif actor == uid:
		failed.emit("Action refusée. Vérifiez le tour, la cible ou la disponibilité de l’objet.")
	else:
		_relay({"type": "denied"}, actor)


func _commit() -> void:
	busy = true
	ready_to_act = false
	_waiting = false
	profile.run = run.data
	var saved := await save_profile()
	busy = false
	if not saved:
		_storage_error()
		return
	if _leader(uid):
		_acks[uid] = _seq()
		if _seq() == 0:
			_relay({"type": "start", "party": party, "seed": run.data.seed})
		else:
			_relay({"type": "move", "seq": _seq(), "move": run.data.moves[-1], "digest": run.digest,
				"common_moves": run.data.common_moves})
		_sync()
		_next_check = 0
	else:
		_hello()


func _sync() -> void:
	ready_to_act = _all_present()
	for member in party:
		if _acks.get(member.uid, -1) != _seq():
			ready_to_act = false
	_relay({"type": "sync", "seq": _seq(), "ready": ready_to_act})
	_show_game()


func _show_game() -> void:
	var display := str([_seq(), _all_present(), ready_to_act])
	if display == _last_display:
		return
	_last_display = display
	message_received.emit({"type": "state", "code": code, "game": run.state, "events": run.engine.events.duplicate(true),
		"paused": not ready_to_act and not _all_present(), "syncing": not ready_to_act, "wallet": profile.wallet})


func _process(delta: float) -> void:
	super(delta)
	if socket == null or _connecting or busy:
		return
	var now := Time.get_ticks_msec()
	if ready_to_act and not _pending_actions.is_empty() and _leader(uid):
		var actor: String = _pending_actions.keys()[0]
		var command: Dictionary = _pending_actions[actor]
		_pending_actions.erase(actor)
		_propose(actor, command)
		return
	if run != null and not run.finished() and not ready_to_act and now >= _next_check and not _all_present():
		check_closed()
	if (_joining or _waiting) and now >= _deadline:
		_leave(false)
		failed.emit("Le groupe ne répond pas. Vérifiez le code ou reprenez la partie.")
	elif not _match_id.is_empty() and not _leader(uid) and now - _last_hello > 2500 \
			and (_joining or (run != null and not ready_to_act and _all_present())):
		_hello()
