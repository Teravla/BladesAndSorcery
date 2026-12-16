extends Control

const Client = preload("res://network/client.gd")
const Items = preload("res://core/items.gd")
const Store = preload("res://core/store.gd")

var app
var u
var client
var panel: Panel
var status: Label
var address: LineEdit
var username: LineEdit
var password: LineEdit
var hero_name: LineEdit
var code: LineEdit
var kind: OptionButton
var personality: OptionButton
var artifact: OptionButton
var login_mode := "login"
var account := ""
var lobby: Dictionary = {}
var last_address := ""
var last_username := ""
var latest_state: Dictionary = {}
var profile_progress: Dictionary = {}
var wallet := 0


func setup(root) -> void:
	app = root
	u = app.u
	client = Client.new()
	add_child(client)
	client.connected.connect(_connected)
	client.disconnected.connect(_disconnected)
	client.failed.connect(_error)
	client.message_received.connect(_received)
	_login()


func _base(title: String) -> void:
	if is_instance_valid(panel):
		panel.queue_free()
	panel = u.panel(self, Rect2(130, 45, 1180, 810))
	u.label(panel, title, Rect2(28, 12, 900, 60), 31, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	u.button(panel, "Retour", Rect2(1000, 17, 150, 48), _leave)
	status = u.label(panel, "", Rect2(35, 751, 1110, 42), 17, u.RED)


func _field(parent: Control, placeholder: String, rect: Rect2, secret := false) -> LineEdit:
	var field := LineEdit.new()
	field.placeholder_text = placeholder
	field.secret = secret
	field.max_length = 128
	u.place(parent, field, rect)
	return field


func _login() -> void:
	_base("Multijoueur · connexion")
	u.paragraph(panel, "Attention : la connexion n’est pas chiffrée. Votre mot de passe peut être intercepté. Utilisez un mot de passe unique et un réseau de confiance.",
		Rect2(80, 90, 1020, 100), 19, u.RED)
	u.label(panel, "Adresse du serveur", Rect2(140, 225, 370, 40))
	address = _field(panel, "ws://adresse:port", Rect2(140, 265, 900, 52))
	address.text = last_address
	u.label(panel, "Compte multijoueur", Rect2(140, 344, 420, 40))
	username = _field(panel, "Identifiant : lettres, chiffres, _", Rect2(140, 384, 430, 52))
	username.text = last_username
	password = _field(panel, "Mot de passe unique : 8 octets minimum", Rect2(610, 384, 430, 52), true)
	u.button(panel, "Se connecter", Rect2(180, 500, 380, 62), _connect.bind("login"), "primary")
	u.button(panel, "Créer un compte", Rect2(620, 500, 380, 62), _connect.bind("register"))
	u.paragraph(panel, "La progression et les succès en ligne sont distincts du solo. Sans adresse e-mail, un mot de passe perdu ne peut pas être récupéré.",
		Rect2(140, 605, 900, 100), 18, u.MUTED)


func _connect(mode: String) -> void:
	if username.text.strip_edges().is_empty() or password.text.is_empty():
		_error("Saisissez un identifiant et un mot de passe.")
		return
	login_mode = mode
	last_address = address.text.strip_edges()
	last_username = username.text.strip_edges()
	if client.socket != null:
		if client.socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_connected()
		else:
			_error("Une connexion est déjà en cours.")
		return
	status.text = "Connexion en cours…"
	client.connect_to_server(address.text)


func _connected() -> void:
	client.send({"type": login_mode, "username": username.text, "password": password.text})
	password.clear()
	status.text = "Authentification en cours…"


func _disconnected(reason: String) -> void:
	account = ""
	lobby.clear()
	_login()
	status.text = reason + " Reconnectez-vous pour retrouver votre partie."


func _error(reason: String) -> void:
	if is_instance_valid(status):
		status.text = reason


func _received(message: Dictionary) -> void:
	match message.type:
		"error":
			_error(str(message.get("message", "Erreur du serveur.")))
		"welcome":
			account = str(message.get("username", ""))
			profile_progress = message.get("progress", {})
			wallet = int(message.get("wallet", 0))
			_home(int(message.get("best_room", 0)))
		"lobby":
			lobby = message
			_lobby()
		"state":
			wallet = int(message.get("wallet", wallet))
			_game(message)


func _choices(parent: Control, values: Dictionary, rect: Rect2, category: String) -> OptionButton:
	var option := OptionButton.new()
	for key in values:
		option.add_item(str(values[key]))
		option.set_item_metadata(option.item_count - 1, key)
		var index: int = Store.UNLOCK_ORDER[category].find(key)
		var earned: Dictionary = profile_progress.get("earned", {})
		if index < 0 or (index > 0 and int(earned.get(category + "_" + Store.UNLOCK_ORDER[category][index - 1], 0)) < 2):
			option.set_item_disabled(option.item_count - 1, true)
	u.place(parent, option, rect)
	return option


func _home(best_room: int) -> void:
	_base("Multijoueur · " + account)
	u.label(panel, "En ligne : salle %d · %d partie(s) · %d victoire(s) · %d pièces" % [
		best_room, profile_progress.get("games", 0), profile_progress.get("wins", 0), wallet],
		Rect2(70, 80, 1030, 45), 20, u.SEA)
	u.label(panel, "Votre héros", Rect2(70, 150, 1030, 45), 25, u.GOLD)
	hero_name = _field(panel, "Nom du héros", Rect2(70, 205, 470, 50))
	hero_name.text = account
	kind = _choices(panel, u.CLASS_NAMES, Rect2(590, 205, 470, 50), "kind")
	personality = _choices(panel, u.TRAITS, Rect2(70, 280, 470, 50), "personality")
	var artifacts := {}
	for item_id in ["RingOfVigor", "CharmOfFocus", "PebbleOfWind", "AshBomb", "HeavyRing",
			"WetStone", "SteadyBand", "RingOfBlades", "OakLeafTalisman"]:
		artifacts[item_id] = Items.item(item_id).name
	artifact = _choices(panel, artifacts, Rect2(590, 280, 470, 50), "artifact")
	u.button(panel, "Créer une partie privée", Rect2(70, 396, 470, 60), _create, "primary")
	u.button(panel, "Trouver une partie", Rect2(590, 396, 470, 60), _matchmake)
	code = _field(panel, "Code d’invitation", Rect2(70, 505, 470, 55))
	u.button(panel, "Rejoindre", Rect2(590, 502, 470, 60), _join)
	var achievements := []
	if int(profile_progress.get("games", 0)) > 0:
		achievements.append("Première aventure")
	if int(profile_progress.get("wins", 0)) > 0:
		achievements.append("Donjon conquis")
	u.label(panel, "Succès multijoueur : " + (" · ".join(achievements) if not achievements.is_empty() else "aucun"),
		Rect2(70, 575, 990, 45), 18, u.GOLD)
	u.paragraph(panel, "Le serveur associe les joueurs selon leur progression en ligne. Une partie est mise en pause si un joueur se déconnecte.",
		Rect2(70, 630, 990, 90), 18, u.MUTED)


func _hero() -> Dictionary:
	return {
		"name": hero_name.text.strip_edges(),
		"kind": kind.get_item_metadata(kind.selected),
		"personality": personality.get_item_metadata(personality.selected),
		"artifact": artifact.get_item_metadata(artifact.selected),
	}


func _create() -> void:
	client.send({"type": "create", "hero": _hero()})


func _matchmake() -> void:
	client.send({"type": "matchmake", "hero": _hero()})


func _join() -> void:
	client.send({"type": "join", "code": code.text.strip_edges(), "hero": _hero()})


func _lobby() -> void:
	_base("Salle d’attente")
	u.label(panel, "Code : " + str(lobby.get("code", "")), Rect2(65, 92, 850, 50), 24, u.GOLD)
	var players: Array = lobby.get("players", [])
	for i in players.size():
		var player: Dictionary = players[i]
		var suffix := " · connecté" if player.get("online", false) else " · déconnecté"
		u.label(panel, str(player.get("name", "")) + suffix, Rect2(85, 180 + i * 70, 850, 55), 21, u.IVORY)
	if lobby.get("owner", "") == account:
		u.button(panel, "Commencer", Rect2(350, 560, 480, 65), _start, "primary")
	else:
		u.label(panel, "En attente du chef de groupe…", Rect2(80, 570, 1020, 55), 21, u.MUTED, u.CENTER)


func _start() -> void:
	client.send({"type": "start"})


func _game(message: Dictionary) -> void:
	latest_state = message
	var game: Dictionary = message.get("game", {})
	_base("Donjon · salle %d / %d" % [game.get("room", 0), game.get("max_rooms", 0)])
	if message.get("paused", false):
		u.label(panel, "Partie en pause : un joueur est déconnecté.", Rect2(40, 74, 1090, 55), 22, u.RED, u.CENTER)
	else:
		u.label(panel, "Tour : " + str(game.get("active_id", "")), Rect2(40, 74, 1090, 55), 22, u.SEA, u.CENTER)
	var heroes: Array = game.get("heroes", [])
	for i in heroes.size():
		var member: Dictionary = heroes[i]
		var actor: Dictionary = member.get("hero", {})
		var stats := Items.stats(member)
		u.label(panel, "%s · %s · %d / %d PV" % [member.get("id", ""), actor.get("name", ""),
			actor.get("hp", 0), stats.max_hp], Rect2(45, 150 + 46 * i, 490, 44), 18)
	u.button(panel, "Mon équipement", Rect2(45, 350, 490, 48), _inventory)
	var enemies: Array = game.get("enemies", [])
	var enemy_list := _scroll_list(Rect2(590, 145, 530, 245))
	for i in enemies.size():
		var enemy: Dictionary = enemies[i]
		_list_button(enemy_list, "%s · %d / %d PV" % [enemy.get("name", ""), enemy.get("hp", 0), enemy.get("max_hp", 0)],
			_action.bind({"type": "attack", "index": i}))
	var loot: Array = game.get("loot", [])
	if game.get("phase", "") == "cleared":
		u.label(panel, "Coffre · %d pièces, dont %d pour vous" % [
			game.get("gold_loot", 0), game.get("gold_shares", {}).get(account, 0)],
			Rect2(45, 416, 490, 45), 20, u.GOLD)
		var loot_list := _scroll_list(Rect2(45, 465, 490, 175))
		for i in loot.size():
			if loot[i] is String:
				_list_button(loot_list, Items.item(loot[i]).name, _action.bind({"type": "claim", "index": i}))
		u.button(panel, "Salle suivante", Rect2(590, 570, 530, 60),
			_action.bind({"type": "next_room"}), "primary")
	elif game.get("phase", "") == "fight":
		u.button(panel, "Capacité", Rect2(590, 510, 250, 55), _action.bind({"type": "ability"}))
		u.button(panel, "Fuir", Rect2(870, 510, 250, 55), _action.bind({"type": "escape"}))
	else:
		u.label(panel, "Donjon conquis !" if game.get("phase") == "victory" else "Le groupe a succombé.",
			Rect2(590, 510, 530, 70), 25, u.GOLD, u.CENTER)
		if not str(message.get("record_error", "")).is_empty():
			u.button(panel, "Réessayer l’enregistrement", Rect2(590, 590, 530, 55), _retry_record, "danger")
			status.text = str(message.record_error)
		elif message.get("recording", false):
			status.text = "Enregistrement des résultats multijoueur…"
	var lines: Array = game.get("log", [])
	if not lines.is_empty():
		u.label(panel, str(lines[-1]), Rect2(45, 677, 1090, 50), 17, u.MUTED)
	if not str(message.get("money_error", "")).is_empty():
		status.text = str(message.money_error)
		if message.get("money_retry", false):
			u.button(panel, "Réessayer l’or", Rect2(590, 510, 530, 50), _retry_money, "danger")
	elif message.get("money_pending", false):
		status.text = "Enregistrement de l’or en cours…"
	elif str(message.get("record_error", "")).is_empty() and not message.get("recording", false):
		status.text = "Portefeuille : %d pièces" % wallet


func _scroll_list(rect: Rect2) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	u.place(panel, scroll, rect)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)
	return list


func _list_button(list: VBoxContainer, text: String, action: Callable) -> void:
	var button: Button = u.button(list, text, Rect2(), action)
	button.custom_minimum_size.y = 48
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _inventory() -> void:
	var game: Dictionary = latest_state.get("game", {})
	var mine := {}
	for member in game.get("heroes", []):
		if member.get("id") == account:
			mine = member
			break
	if mine.is_empty():
		_error("Héros introuvable.")
		return
	_base("Mon équipement")
	u.button(panel, "Combat", Rect2(780, 17, 190, 48), _game.bind(latest_state))
	u.label(panel, "Objets équipés", Rect2(45, 95, 490, 45), 22, u.GOLD)
	var equipment: Dictionary = mine.equipment
	var index := 0
	for slot in Items.class_slots(mine.hero.kind):
		var item_id: String = equipment.get(slot, "")
		var item_name: String = Items.item(item_id).name if not item_id.is_empty() else "Libre"
		u.label(panel, "%s : %s" % [Items.SLOTS[slot], item_name], Rect2(45, 150 + 56 * index, 490, 50), 18)
		index += 1
	u.label(panel, "Sac · sélectionner un objet", Rect2(590, 95, 530, 45), 22, u.GOLD)
	var items := _scroll_list(Rect2(590, 150, 530, 490))
	for i in mine.inventory.size():
		var item_id: String = mine.inventory[i]
		_list_button(items, "%s · %d pièces" % [Items.item(item_id).name, Items.item(item_id).value],
			_item_actions.bind(i))
	u.label(panel, "Équipement et vente en salle sécurisée · portefeuille : %d pièces" % wallet,
		Rect2(45, 665, 1070, 48), 17, u.MUTED)


func _item_actions(index: int) -> void:
	var game: Dictionary = latest_state.get("game", {})
	var mine := {}
	for member in game.get("heroes", []):
		if member.get("id") == account:
			mine = member
			break
	if mine.is_empty() or index < 0 or index >= mine.inventory.size():
		_error("Objet introuvable.")
		return
	var item_id: String = mine.inventory[index]
	_base(Items.item(item_id).name)
	u.button(panel, "Sac", Rect2(780, 17, 190, 48), _inventory)
	u.button(panel, "Équiper", Rect2(80, 160, 460, 60), _equip_slots.bind(index))
	if game.get("phase") == "cleared" and mine.hero.hp > 0 and not latest_state.get("money_pending", false):
		u.button(panel, "Vendre · %d pièces" % Items.item(item_id).value, Rect2(600, 160, 460, 60),
			_action.bind({"type": "sell", "index": index, "revision": mine.inventory_revision,
				"game": latest_state.get("code", "")}), "danger")
	else:
		u.label(panel, "Vente disponible en salle sécurisée.", Rect2(600, 160, 460, 60), 17, u.MUTED)


func _equip_slots(index: int) -> void:
	var game: Dictionary = latest_state.get("game", {})
	var mine := {}
	for member in game.get("heroes", []):
		if member.get("id") == account:
			mine = member
			break
	if mine.is_empty() or index < 0 or index >= mine.inventory.size():
		_error("Objet introuvable.")
		return
	var item_id: String = mine.inventory[index]
	var slots := Items.slots_for(item_id, mine.hero.kind)
	if slots.is_empty():
		_error("Cet objet ne peut pas être équipé.")
		return
	_base("Équiper · " + Items.item(item_id).name)
	u.button(panel, "Sac", Rect2(780, 17, 190, 48), _inventory)
	var list := _scroll_list(Rect2(80, 120, 1020, 480))
	for slot in slots:
		var current: String = mine.equipment.get(slot, "")
		var item_name: String = Items.item(current).name if not current.is_empty() else "Libre"
		_list_button(list, "%s · %s" % [Items.SLOTS[slot], item_name],
			_action.bind({"type": "equip", "index": index, "slot": slot}))


func _action(command: Dictionary) -> void:
	client.send({"type": "act", "command": command})


func _retry_record() -> void:
	client.send({"type": "retry_record"})


func _retry_money() -> void:
	client.send({"type": "retry_money"})


func _leave() -> void:
	if client.socket != null:
		client.send({"type": "leave"})
		client.close()
	app.close_modal()
