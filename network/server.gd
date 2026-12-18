extends SceneTree

const Accounts = preload("res://network/accounts.gd")
const Coop = preload("res://core/coop.gd")
const Store = preload("res://core/store.gd")
const Actors = preload("res://core/actors.gd")
const MAX_CONNECTIONS := 64
const MAX_PACKET := 8192
const MAX_AUTH_JOBS := 2
const MAX_ROOMS := 256
const MATCH_RANGE := 10

var listener := TCPServer.new()
var accounts
var account_lock := Mutex.new()
var peers := {}
var connected_accounts := {}
var rooms := {}
var memberships := {}
var auth_jobs: Array = []
var record_jobs: Array = []
var money_jobs: Array = []
var skill_jobs: Array = []
var progress := {}
var wallets := {}
var progress_versions := {}
var wallet_versions := {}
var account_sequence := 0
var last_auth := {}
var next_peer := 1
var crypto := Crypto.new()


func _initialize() -> void:
	var port := 24680
	var directory := "user://online_server"
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--port="):
			var value := argument.trim_prefix("--port=")
			if not value.is_valid_int() or int(value) < 1 or int(value) > 65535:
				push_error("Port serveur invalide.")
				quit(1)
				return
			port = int(value)
		elif argument.begins_with("--data="):
			directory = argument.trim_prefix("--data=")
			if directory.is_empty():
				push_error("Dossier de données manquant.")
				quit(1)
				return
		else:
			push_error("Argument serveur inconnu : " + argument)
			quit(1)
			return
	accounts = Accounts.new(directory)
	var error := listener.listen(port, "*")
	if error != OK:
		push_error("Impossible d’ouvrir le serveur : erreur %d." % error)
		quit(1)
		return
	print("Serveur multijoueur sur le port %d. ATTENTION : connexions et mots de passe non chiffrés." % port)


func _process(_delta: float) -> bool:
	_accept()
	_finish_auth_jobs()
	_finish_record_jobs()
	_finish_money_jobs()
	_finish_skill_jobs()
	_start_record_jobs()
	_start_money_jobs()
	for id in peers.keys():
		if not peers.has(id):
			continue
		var peer: Dictionary = peers[id]
		var socket: WebSocketPeer = peer.socket
		socket.poll()
		if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_disconnect(id)
			continue
		if socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
			if Time.get_ticks_msec() - peer.created > 10000:
				socket.close(-1)
			continue
		if peer.account.is_empty() and not peer.auth_pending and Time.get_ticks_msec() - peer.created > 60000:
			socket.close(-1)
			continue
		if not peer.account.is_empty() and Time.get_ticks_msec() - peer.last_seen > 40000:
			socket.close(-1)
			continue
		var processed := 0
		while socket.get_available_packet_count() > 0 and processed < 16:
			processed += 1
			var packet := socket.get_packet()
			if not socket.was_string_packet() or packet.size() > MAX_PACKET:
				socket.close(1003, "Invalid packet")
				break
			var now := Time.get_ticks_msec()
			peer.last_seen = now
			if now - peer.window >= 1000:
				peer.window = now
				peer.messages = 0
			peer.messages += 1
			if peer.messages > 20:
				socket.close(1008, "Rate limit")
				break
			var data: Variant = JSON.parse_string(packet.get_string_from_utf8())
			if not data is Dictionary or not data.get("type") is String:
				socket.close(1003, "Invalid message")
				break
			_message(id, data)
	return false


func _accept() -> void:
	while listener.is_connection_available():
		var stream := listener.take_connection()
		if peers.size() >= MAX_CONNECTIONS:
			stream.disconnect_from_host()
			continue
		var socket := WebSocketPeer.new()
		socket.inbound_buffer_size = MAX_PACKET
		socket.outbound_buffer_size = 65536
		socket.max_queued_packets = 64
		socket.heartbeat_interval = 15.0
		var ip := stream.get_connected_host()
		if socket.accept_stream(stream) != OK:
			stream.disconnect_from_host()
			continue
		peers[next_peer] = {"socket": socket, "ip": ip, "created": Time.get_ticks_msec(),
			"window": Time.get_ticks_msec(), "last_seen": Time.get_ticks_msec(), "messages": 0,
			"account": "", "auth_pending": false}
		next_peer += 1


func _message(id: int, data: Dictionary) -> void:
	var peer: Dictionary = peers[id]
	var account: String = peer.account
	var type: String = data.type
	if type == "ping":
		_send(id, {"type": "pong"})
		return
	if account.is_empty():
		if type not in ["login", "register"]:
			_error(id, "Connectez-vous d’abord.")
			return
		_begin_auth(id, data)
		return
	match type:
		"create", "join", "matchmake":
			if skill_jobs.any(func(job): return job.account == account):
				_error(id, "Attendez l’enregistrement de la compétence.")
				return
			if memberships.has(account):
				_error(id, "Vous êtes déjà dans une partie.")
				return
			var hero: Variant = data.get("hero")
			if not _valid_hero(hero):
				_error(id, "Personnage invalide.")
				return
			if not _unlocked(account, "kind", hero.kind) \
					or not _unlocked(account, "personality", hero.personality) \
					or not _unlocked(account, "artifact", hero.artifact):
				_error(id, "Ce choix n’est pas encore débloqué en multijoueur.")
				return
			if type == "create":
				_create_room(id, hero, false)
			elif type == "join":
				_join_by_code(id, data.get("code"), hero)
			else:
				_matchmake(id, hero)
		"start":
			_start_room(id)
		"learn_skill":
			_begin_skill(id, data)
		"act":
			_action(id, data.get("command"))
		"retry_money":
			if memberships.has(account):
				var room: Dictionary = rooms[memberships[account]]
				if not room.money_error.is_empty() and not room.money_pending.is_empty() \
						and room.money_pending.kind != "fatal":
					room.money_error = ""
					_broadcast_room(room.code)
		"retry_record":
			if memberships.has(account):
				var room: Dictionary = rooms[memberships[account]]
				if not room.record_error.is_empty():
					room.record_error = ""
					_broadcast_room(room.code)
		"abandon", "depart", "transfer":
			if not memberships.has(account):
				return
			var room: Dictionary = rooms[memberships[account]]
			if room.game == null or room.game.snapshot().phase in ["dead", "victory"] \
					or room.money_working or not room.money_pending.is_empty() \
					or not room.pending_records.is_empty() or not room.recording.is_empty():
				_error(id, "Impossible d’abandonner pendant une transaction ou en fin de partie.")
				return
			if room.players.size() > 2 and (account != room.owner or type != "abandon"):
				var next: Variant = data.get("index", -1)
				if (account == room.owner and (type != "transfer" or not _all_online(room))) \
						or (account != room.owner and type != "depart") \
						or not room.game.act(account, {"type": "depart", "index": next}):
					_error(id, "Départ ou transfert refusé.")
					return
				room.players.erase(account)
				room.heroes.erase(account)
				memberships.erase(account)
				room.owner = room.game.snapshot().host
				_send(id, {"type": "welcome", "reason": ""})
				if room.game.snapshot().phase == "dead":
					room.record_kind = "game"
					room.pending_records = room.players.duplicate()
				_broadcast_room(room.code)
				return
			for member in room.players:
				memberships.erase(member)
				if connected_accounts.has(member):
					_send(connected_accounts[member], {"type": "abandoned"})
			rooms.erase(room.code)
		"leave":
			_leave_room(account)
		_:
			_error(id, "Commande inconnue.")


func _begin_auth(id: int, data: Dictionary) -> void:
	var peer: Dictionary = peers[id]
	if peer.auth_pending:
		_error(id, "Authentification déjà en cours.")
		return
	var user: Variant = data.get("username")
	var password: Variant = data.get("password")
	if not user is String or not password is String or user.length() > 32 or password.length() > 128:
		_error(id, "Identifiants invalides.")
		return
	var starters: Variant = data.get("starters", Store.DEFAULT_STARTERS)
	if data.type == "register" and not Store.valid_starters(starters):
		_error(id, "Choix de départ invalides.")
		return
	var now := Time.get_ticks_msec()
	for old_ip in last_auth.keys():
		if now - int(last_auth[old_ip]) > 60000:
			last_auth.erase(old_ip)
	var ip: String = peer.ip
	if auth_jobs.size() >= MAX_AUTH_JOBS or now - int(last_auth.get(ip, -10000)) < 3000:
		_error(id, "Trop de tentatives. Réessayez dans quelques secondes.")
		return
	last_auth[ip] = now
	var thread := Thread.new()
	peer.auth_pending = true
	var error := thread.start(_authenticate.bind(data.type, user, password, starters))
	if error != OK:
		peer.auth_pending = false
		_error(id, "Authentification indisponible.")
		return
	auth_jobs.append({"thread": thread, "peer": id, "username": user})


func _authenticate(type: String, username: String, password: String, starters: Dictionary = Store.DEFAULT_STARTERS) -> Dictionary:
	account_lock.lock()
	var result: Dictionary = accounts.register_account(username, password, starters) if type == "register" \
		else accounts.authenticate(username, password)
	if result.ok:
		account_sequence += 1
		result.sequence = account_sequence
	account_lock.unlock()
	return result


func _finish_auth_jobs() -> void:
	for job in auth_jobs.duplicate():
		var thread: Thread = job.thread
		if thread.is_alive():
			continue
		var result: Dictionary = thread.wait_to_finish()
		auth_jobs.erase(job)
		var id: int = job.peer
		if not peers.has(id):
			continue
		peers[id].auth_pending = false
		if not result.get("ok", false):
			var explanations := {
				"invalid_username": "Identifiant : 3 à 32 lettres, chiffres ou caractères _.",
				"invalid_password": "Le mot de passe doit comporter au moins 8 octets.",
				"invalid_credentials": "Identifiant ou mot de passe incorrect.",
				"account_exists": "Cet identifiant existe déjà.",
				"invalid_starters": "Choix de départ invalides.",
				"storage_error": "Stockage des comptes indisponible.",
				"corrupt_storage": "Stockage des comptes illisible.",
			}
			_error(id, explanations.get(result.get("error", ""), "Authentification impossible."))
			continue
		var name: String = job.username
		if connected_accounts.has(name):
			_error(id, "Ce compte est déjà connecté.")
			continue
		peers[id].account = name
		connected_accounts[name] = id
		_apply_account_result(name, result)
		_send(id, {"type": "welcome", "username": name, "progress": progress[name],
			"wallet": wallets[name], "best_room": _best_room(name)})
		if memberships.has(name):
			_broadcast_room(memberships[name])


func _valid_hero(hero: Variant) -> bool:
	if not hero is Dictionary:
		return false
	var name: Variant = hero.get("name")
	return name is String and not name.strip_edges().is_empty() and name.length() <= 20 \
		and hero.get("kind") is String and hero.get("personality") is String and hero.get("artifact") is String \
		and hero.get("kind") in Actors.HEROES \
		and hero.get("personality") in Store.UNLOCK_ORDER.personality \
		and hero.get("artifact") in Store.UNLOCK_ORDER.artifact


func _begin_skill(id: int, data: Dictionary) -> void:
	var account: String = peers[id].account
	var kind: Variant = data.get("kind")
	var skill: Variant = data.get("skill")
	var expected: Variant = data.get("rank")
	if memberships.has(account) or skill_jobs.size() >= 2 \
			or skill_jobs.any(func(job): return job.account == account) \
			or not kind is String or not skill is String or not (expected is int or expected is float) \
			or not is_finite(expected) or expected != floor(expected) or expected < 0 or expected > 5:
		_error(id, "Achat de compétence indisponible.")
		return
	var thread := Thread.new()
	if thread.start(_learn_skill.bind(account, kind, skill, int(expected))) != OK:
		_error(id, "Impossible d’enregistrer la compétence.")
		return
	skill_jobs.append({"thread": thread, "account": account})


func _learn_skill(account: String, kind: String, skill: String, rank: int) -> Dictionary:
	account_lock.lock()
	var result: Dictionary = accounts.learn_skill_authenticated(account, kind, skill, rank)
	if result.ok:
		account_sequence += 1
		result.sequence = account_sequence
	account_lock.unlock()
	return result


func _finish_skill_jobs() -> void:
	for job in skill_jobs.duplicate():
		var thread: Thread = job.thread
		if thread.is_alive():
			continue
		var result: Dictionary = thread.wait_to_finish()
		skill_jobs.erase(job)
		if result.ok:
			_apply_account_result(job.account, result)
			if connected_accounts.has(job.account):
				_send(connected_accounts[job.account], {"type": "skill_progress", "progress": progress[job.account]})
		elif connected_accounts.has(job.account):
			_error(connected_accounts[job.account], "Achat refusé ou enregistrement impossible. Réessayez.")


func _create_room(id: int, hero: Dictionary, public: bool) -> void:
	if rooms.size() >= MAX_ROOMS:
		_error(id, "Le serveur ne peut pas créer d’autre partie.")
		return
	var random := crypto.generate_random_bytes(16)
	if random.size() != 16:
		_error(id, "Impossible de générer un code de partie.")
		return
	var code := random.hex_encode()
	if rooms.has(code):
		_error(id, "Impossible de générer un code unique. Réessayez.")
		return
	var account: String = peers[id].account
	rooms[code] = {"code": code, "owner": account, "players": [account], "heroes": {account: hero.duplicate(true)},
		"public": public, "game": null, "level": _best_room(account), "pending_records": [],
		"recording": [], "record_error": "", "record_kind": "", "money_pending": {}, "money_working": false,
		"money_error": ""}
	memberships[account] = code
	_broadcast_room(code)


func _join_by_code(id: int, value: Variant, hero: Dictionary) -> void:
	if not value is String or value.length() != 32 or not rooms.has(value):
		_error(id, "Code de partie invalide.")
		return
	_join(id, value, hero)


func _join(id: int, code: String, hero: Dictionary) -> void:
	var room: Dictionary = rooms[code]
	if room.game != null or room.players.size() >= 4:
		_error(id, "Cette partie est déjà commencée ou complète.")
		return
	var account: String = peers[id].account
	room.players.append(account)
	room.heroes[account] = hero.duplicate(true)
	memberships[account] = code
	_broadcast_room(code)


func _matchmake(id: int, hero: Dictionary) -> void:
	var level := _best_room(peers[id].account)
	var choice := ""
	var difference := MATCH_RANGE + 1
	for code in rooms:
		var room: Dictionary = rooms[code]
		var distance := absi(int(room.level) - level)
		if room.public and room.game == null and room.players.size() < 4 \
				and _all_online(room) and _similar_progress(room, level) and distance < difference:
			choice = code
			difference = distance
	if choice.is_empty():
		_create_room(id, hero, true)
	else:
		_join(id, choice, hero)


func _similar_progress(room: Dictionary, level: int) -> bool:
	for account in room.players:
		if absi(_best_room(account) - level) > MATCH_RANGE:
			return false
	return true


func _start_room(id: int) -> void:
	var account: String = peers[id].account
	if not memberships.has(account):
		_error(id, "Vous n’êtes pas dans une partie.")
		return
	var room: Dictionary = rooms[memberships[account]]
	if room.owner != account or room.game != null or room.players.size() < 2 or not _all_online(room):
		_error(id, "Seul le chef peut commencer avec au moins deux joueurs connectés.")
		return
	var players := []
	for player in room.players:
		var hero: Dictionary = room.heroes[player].duplicate(true)
		hero.id = player
		hero.skills = progress.get(player, {}).get("skill_trees", {}).get(hero.kind, {}).duplicate(true)
		players.append(hero)
	var game := Coop.new()
	if not game.start(players, Store.GAMEPLAY.duplicate(true)):
		_error(id, "Impossible de démarrer la partie.")
		return
	room.game = game
	_broadcast_room(room.code)


func _action(id: int, command: Variant) -> void:
	var account: String = peers[id].account
	if not memberships.has(account) or not command is Dictionary:
		_error(id, "Action invalide.")
		return
	var room: Dictionary = rooms[memberships[account]]
	if room.game == null:
		_error(id, "La partie n’a pas commencé.")
		return
	if not _all_online(room):
		_error(id, "La partie est en pause en attendant les joueurs déconnectés.")
		return
	if room.money_working or not room.money_pending.is_empty():
		_error(id, "Transaction d’or en attente ; réessayez après son enregistrement.")
		return
	if not room.pending_records.is_empty() or not room.recording.is_empty():
		_error(id, "Enregistrement de la progression en cours ; réessayez.")
		return
	room.money_error = ""
	if command.get("type") == "depart" or command.get("room", room.game.snapshot().room) != room.game.snapshot().room:
		_error(id, "Commande périmée ou non autorisée.")
		return
	if command.get("type") == "sell":
		if command.get("game") != room.code:
			_error(id, "Vente périmée.")
			return
		var quote: Dictionary = room.game.sale_quote(account, command.get("index"), command.get("revision"))
		if quote.is_empty():
			_error(id, "Vente impossible : objet, sac ou salle invalide.")
			return
		if not room.game.complete_sale(account, quote):
			_error(id, "Vente impossible : le sac a changé.")
			return
		_broadcast_room(room.code)
		return
	var previous_phase: String = room.game.snapshot().phase
	if not room.game.act(account, command):
		_error(id, "Cette action n’est pas autorisée.")
		return
	var state: Dictionary = room.game.snapshot()
	if previous_phase == "fight" and state.phase == "cleared":
		room.record_kind = "skill"
		room.pending_records = room.players.duplicate()
	if previous_phase not in ["dead", "victory"] and state.phase in ["dead", "victory"]:
		room.money_pending = {"kind": "reward", "credits": state.gold_shares.duplicate()}
	if state.phase in ["dead", "victory"] and room.pending_records.is_empty() and room.recording.is_empty():
		room.record_kind = "game"
		room.pending_records = room.players.duplicate()
	_broadcast_room(room.code)


func _all_online(room: Dictionary) -> bool:
	for account in room.players:
		if not connected_accounts.has(account):
			return false
	return true


func _broadcast_room(code: String) -> void:
	if not rooms.has(code):
		return
	var room: Dictionary = rooms[code]
	var data: Dictionary
	if room.game == null:
		var players := []
		for account in room.players:
			players.append({"name": account, "online": connected_accounts.has(account)})
		data = {"type": "lobby", "code": code, "owner": room.owner, "players": players}
	else:
		data = {"type": "state", "code": code, "game": room.game.snapshot(), "events": room.game.events, "paused": not _all_online(room),
			"record_error": room.record_error, "recording": not room.pending_records.is_empty() or not room.recording.is_empty(),
			"money_pending": not room.money_pending.is_empty(), "money_error": room.money_error,
			"money_retry": not room.money_pending.is_empty() and room.money_pending.kind != "fatal"}
	for account in room.players:
		if connected_accounts.has(account):
			var personal := data.duplicate()
			personal.wallet = wallets.get(account, 0)
			_send(connected_accounts[account], personal)


func _disconnect(id: int) -> void:
	var account: String = peers[id].account
	peers.erase(id)
	if account.is_empty():
		return
	connected_accounts.erase(account)
	if memberships.has(account):
		var code: String = memberships[account]
		var room: Dictionary = rooms[code]
		if room.game == null or (room.game.snapshot().phase in ["dead", "victory"] \
				and room.pending_records.is_empty() and room.recording.is_empty() \
				and room.money_pending.is_empty() and not room.money_working):
			_leave_room(account)
		else:
			_broadcast_room(code)


func _leave_room(account: String) -> void:
	if not memberships.has(account):
		return
	var code: String = memberships[account]
	var room: Dictionary = rooms[code]
	if room.game != null and (room.game.snapshot().phase not in ["dead", "victory"] \
			or not room.pending_records.is_empty() or not room.recording.is_empty() \
			or not room.money_pending.is_empty() or room.money_working):
		if connected_accounts.has(account):
			_error(connected_accounts[account], "Une partie commencée ne peut pas être quittée sans la mettre en pause.")
		return
	room.players.erase(account)
	room.heroes.erase(account)
	memberships.erase(account)
	if room.players.is_empty():
		rooms.erase(code)
	else:
		if room.owner == account:
			room.owner = room.players[0]
			room.level = _best_room(room.owner)
		_broadcast_room(code)


func _best_room(account: String) -> int:
	return int(progress.get(account, {}).get("best_floor", 0))


func _unlocked(account: String, category: String, value: String) -> bool:
	return Store.profile_choice_unlocked(category, value, progress.get(account, {}))


func _start_record_jobs() -> void:
	for code in rooms:
		if record_jobs.size() >= 2:
			return
		var room: Dictionary = rooms[code]
		if room.pending_records.is_empty() or not room.record_error.is_empty():
			continue
		var account: String = room.pending_records.pop_front()
		var state: Dictionary = room.game.snapshot()
		var earned := {}
		if state.room >= 30:
			var hero: Dictionary = room.heroes[account]
			for category in ["kind", "personality", "artifact"]:
				earned[category + "_" + hero[category]] = 1
		var thread := Thread.new()
		var job := _record_skill.bind(account, room.heroes[account].kind, int(state.room)) \
			if room.record_kind == "skill" else _record_game.bind(account, code, int(state.room), state.phase == "victory", earned)
		var error := thread.start(job)
		if error != OK:
			room.pending_records.push_front(account)
			room.record_error = "Impossible d’enregistrer les résultats multijoueur."
			_broadcast_room(code)
			continue
		room.recording.append(account)
		record_jobs.append({"thread": thread, "code": code, "account": account})


func _record_game(account: String, code: String, floor: int, won: bool, earned: Dictionary) -> Dictionary:
	account_lock.lock()
	var result: Dictionary = accounts.record_authenticated(account, code, floor, won, earned)
	if result.get("error") == "game_already_recorded":
		result = accounts.get_progress_authenticated(account)
	if result.ok:
		account_sequence += 1
		result.sequence = account_sequence
	account_lock.unlock()
	return result


func _record_skill(account: String, kind: String, floor: int) -> Dictionary:
	account_lock.lock()
	var result: Dictionary = accounts.record_skill_authenticated(account, kind, floor)
	if result.ok:
		account_sequence += 1
		result.sequence = account_sequence
	account_lock.unlock()
	return result


func _finish_record_jobs() -> void:
	for job in record_jobs.duplicate():
		var thread: Thread = job.thread
		if thread.is_alive():
			continue
		var result: Dictionary = thread.wait_to_finish()
		record_jobs.erase(job)
		if not rooms.has(job.code):
			push_error("La partie a disparu pendant l’enregistrement des résultats.")
			continue
		var room: Dictionary = rooms[job.code]
		room.recording.erase(job.account)
		if result.get("ok", false):
			_apply_account_result(job.account, result)
		else:
			room.pending_records.push_back(job.account)
			room.record_error = "Échec de l’enregistrement des résultats. Réessayez."
		_broadcast_room(job.code)
		if room.pending_records.is_empty() and room.recording.is_empty() \
				and room.game.snapshot().phase in ["dead", "victory"]:
			for account in room.players.duplicate():
				if not connected_accounts.has(account):
					_leave_room(account)


func _apply_account_result(account: String, result: Dictionary) -> void:
	var sequence: int = result.sequence
	if sequence > int(progress_versions.get(account, 0)):
		progress[account] = result.progress
		progress_versions[account] = sequence
	_apply_wallet(account, int(result.wallet), sequence)


func _apply_wallet(account: String, amount: int, sequence: int) -> void:
	if sequence > int(wallet_versions.get(account, 0)):
		wallets[account] = amount
		wallet_versions[account] = sequence


func _start_money_jobs() -> void:
	for code in rooms:
		if money_jobs.size() >= 2:
			return
		var room: Dictionary = rooms[code]
		if room.game == null or room.money_pending.is_empty() or room.money_working \
				or not room.money_error.is_empty() or room.money_pending.kind == "fatal":
			continue
		var thread := Thread.new()
		if thread.start(_credit_money.bind(room.money_pending.credits.duplicate())) != OK:
			room.money_error = "Impossible de démarrer la transaction d’or. Réessayez."
			_broadcast_room(code)
			continue
		room.money_working = true
		money_jobs.append({"thread": thread, "code": code})


func _credit_money(credits: Dictionary) -> Dictionary:
	account_lock.lock()
	var result: Dictionary = accounts.credit_authenticated(credits)
	if result.ok:
		account_sequence += 1
		result.sequence = account_sequence
	account_lock.unlock()
	return result


func _finish_money_jobs() -> void:
	for job in money_jobs.duplicate():
		var thread: Thread = job.thread
		if thread.is_alive():
			continue
		var result: Dictionary = thread.wait_to_finish()
		money_jobs.erase(job)
		var room: Dictionary = rooms[job.code]
		room.money_working = false
		if result.ok:
			for account in result.balances:
				_apply_wallet(account, int(result.balances[account]), result.sequence)
			room.money_pending = {}
			room.money_error = ""
		else:
			room.money_error = "Échec de l’enregistrement de l’or (" + str(result.error) + "). Réessayez."
		_broadcast_room(job.code)
		if room.money_pending.is_empty() and room.pending_records.is_empty() and room.recording.is_empty():
			for account in room.players.duplicate():
				if not connected_accounts.has(account):
					_leave_room(account)


func _send(id: int, data: Dictionary) -> void:
	if not peers.has(id):
		return
	var socket: WebSocketPeer = peers[id].socket
	if socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	var error := socket.send_text(JSON.stringify(data))
	if error != OK:
		push_warning("Impossible d’envoyer un message au client : erreur %d." % error)
		socket.close(-1)


func _error(id: int, message: String) -> void:
	_send(id, {"type": "error", "message": message})
