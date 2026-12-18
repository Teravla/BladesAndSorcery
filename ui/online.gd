extends Control

const AccountStore = preload("res://core/account_store.gd")

const Nakama = preload("res://network/nakama.gd")
const Actors = preload("res://core/actors.gd")
const Client = preload("res://network/client.gd")
const Items = preload("res://core/items.gd")
const Store = preload("res://core/store.gd")
const SkillTree = preload("res://ui/skill_tree.gd")

var app
var u
var client
var panel: Panel
var status: Label
var local := false
var email: LineEdit
var last_email := ""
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
var profile_progress: Dictionary = {}
var wallet := 0
var _signup_choices := {}
var skill_view: Control


var profile_only := false


func setup(root, login_only := false) -> void:
	profile_only = login_only
	app = root
	u = app.u
	app.modal_back = _leave
	_use_server(false)


func _use_server(lan: bool) -> void:
	if is_instance_valid(client):
		_disconnect_signals()
		if local:
			client.close()
			remove_child(client)
			client.queue_free()
		elif client._connecting:
			app._new_session()
	local = lan
	if local:
		client = Client.new()
		client.connected.connect(_connected)
		add_child(client)
	else:
		client = app.nakama
	client.disconnected.connect(_disconnected)
	client.failed.connect(_error)
	client.message_received.connect(_received)
	if not local and app.store is AccountStore and not app.store.is_guest():
		client._welcome()
	else:
		_login()


func _disconnect_signals() -> void:
	if is_instance_valid(client) and client.message_received.is_connected(_received):
		client.disconnected.disconnect(_disconnected)
		client.failed.disconnect(_error)
		client.message_received.disconnect(_received)


func _exit_tree() -> void:
	_disconnect_signals()


func _base(title: String) -> void:
	if is_instance_valid(panel):
		panel.hide()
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


func _starter_options(parent: Control, x: int, y: int, width: int) -> Array:
	_signup_choices.clear()
	var artifacts := {}
	for id in Store.UNLOCK_ORDER.artifact:
		artifacts[id] = Items.item(id).name
	var categories := {"kind": u.CLASS_NAMES, "personality": u.TRAITS, "artifact": artifacts}
	var controls := []
	var index := 0
	for category in categories:
		var title: String = {"kind": "Classe", "personality": "Personnalité", "artifact": "Artefact"}[category]
		controls.append(u.label(parent, title, Rect2(x + index * width, y, width - 8, 24), 16, u.GOLD))
		var option := OptionButton.new()
		for id in categories[category]:
			option.add_item(categories[category][id])
			option.set_item_metadata(option.item_count - 1, id)
		u.place(parent, option, Rect2(x + index * width, y + 25, width - 8, 44))
		_signup_choices[category] = option
		controls.append(option)
		index += 1
	return controls


func _starters() -> Dictionary:
	var result := {}
	for category in _signup_choices:
		var option: OptionButton = _signup_choices[category]
		result[category] = option.get_item_metadata(option.selected)
	return result


func _login() -> void:
	if local:
		_local_login()
		return
	_base("Multijoueur · Nakama")
	u.label(panel, Nakama.HOST + "   ·   Connexion chiffrée", Rect2(85, 78, 1010, 40), 17, u.SEA, u.CENTER)
	var login_tab: Button = u.button(panel, "Connexion", Rect2(245, 139, 340, 54), Callable())
	var signup_tab: Button = u.button(panel, "Créer un compte", Rect2(595, 139, 340, 54), Callable())
	u.label(panel, "Adresse e-mail", Rect2(245, 213, 690, 36))
	email = _field(panel, "vous@exemple.fr", Rect2(245, 252, 690, 51))
	email.text = last_email
	u.label(panel, "Mot de passe", Rect2(245, 315, 690, 36))
	password = _field(panel, "8 caractères minimum", Rect2(245, 354, 690, 51), true)
	var nick_label: Label = u.label(panel, "Pseudo public", Rect2(245, 417, 690, 36))
	username = _field(panel, "3 à 20 caractères, sans espace ni @", Rect2(245, 456, 690, 51))
	username.max_length = 20
	var choices := _starter_options(panel, 245, 510, 230)
	var submit: Button = u.button(panel, "", Rect2(245, 602, 690, 58), Callable(), "primary")
	var profile_line: Label = u.label(panel, "Un seul profil pour vos aventures solo et en groupe.", Rect2(245, 656, 690, 42), 17, u.MUTED, u.CENTER)
	var select_mode := func(register: bool):
		u.style_button(login_tab, "normal" if register else "selected")
		u.style_button(signup_tab, "selected" if register else "normal")
		nick_label.visible = register
		username.visible = register
		for control in choices:
			control.visible = register
		profile_line.visible = not register
		submit.text = "Créer mon compte" if register else "Se connecter"
		submit.position.y = 602 if register else 444
		status.position.y = submit.position.y + 67
		status.horizontal_alignment = u.CENTER
		status.text = ""
		email.grab_focus()
	login_tab.pressed.connect(select_mode.bind(false))
	signup_tab.pressed.connect(select_mode.bind(true))
	submit.pressed.connect(func(): _authenticate(username.visible))
	email.text_submitted.connect(func(_value): password.grab_focus())
	password.text_submitted.connect(func(_value):
		if username.visible and username.text.is_empty():
			username.grab_focus()
		else:
			_authenticate(username.visible)
	)
	username.text_submitted.connect(func(_value): _authenticate(true))
	select_mode.call(false)
	if not profile_only:
		u.button(panel, "Serveur local", Rect2(100, 714, 220, 48), _use_server.bind(true), "ghost")


func _invalid(field: LineEdit, message: String) -> void:
	_error(message)
	field.grab_focus()


func _authenticate(register: bool) -> void:
	last_email = email.text.strip_edges().to_lower()
	var nick := username.text.strip_edges()
	if last_email.is_empty():
		_invalid(email, "Saisissez votre adresse e-mail.")
		return
	var parts := last_email.split("@")
	if parts.size() != 2 or parts[0].is_empty() or parts[1].is_empty() or " " in last_email:
		_invalid(email, "Adresse e-mail invalide. Exemple : vous@exemple.fr")
		return
	if password.text.is_empty():
		_invalid(password, "Choisissez un mot de passe de 8 caractères minimum." if register else "Saisissez votre mot de passe.")
		return
	if password.text.length() < 8:
		_invalid(password, "Le mot de passe doit contenir au moins 8 caractères.")
		return
	if register and (nick.length() < 3 or " " in nick or "@" in nick):
		_invalid(username, "Choisissez un pseudo de 3 à 20 caractères sans espace ni @.")
		return
	status.add_theme_color_override("font_color", u.SEA)
	status.text = "Création du compte…" if register else "Connexion en cours…"
	client.login(last_email, password.text, nick, register, _starters() if register else {})
	password.clear()


func _local_login() -> void:
	_base("Multijoueur · serveur local")
	u.button(panel, "Revenir à Nakama", Rect2(140, 710, 300, 45), _use_server.bind(false), "ghost")
	u.paragraph(panel, "Attention : la connexion n’est pas chiffrée. Votre mot de passe peut être intercepté. Utilisez un mot de passe unique et un réseau de confiance.",
		Rect2(80, 90, 1020, 100), 19, u.RED)
	u.label(panel, "Adresse du serveur", Rect2(140, 225, 370, 40))
	address = _field(panel, "ws://adresse:port", Rect2(140, 265, 900, 52))
	address.text = last_address
	u.label(panel, "Compte multijoueur", Rect2(140, 344, 420, 40))
	username = _field(panel, "Identifiant : lettres, chiffres, _", Rect2(140, 384, 430, 52))
	username.text = last_username
	password = _field(panel, "Mot de passe unique : 8 octets minimum", Rect2(610, 384, 430, 52), true)
	_starter_options(panel, 140, 445, 300)
	u.button(panel, "Se connecter", Rect2(180, 550, 380, 62), _connect.bind("login"), "primary")
	u.button(panel, "Créer un compte", Rect2(620, 550, 380, 62), _connect.bind("register"))
	u.paragraph(panel, "La progression et les succès en ligne sont distincts du solo. Sans adresse e-mail, un mot de passe perdu ne peut pas être récupéré.",
		Rect2(140, 625, 900, 80), 18, u.MUTED)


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
	var message := {"type": login_mode, "username": username.text, "password": password.text}
	if login_mode == "register":
		message.starters = _starters()
	client.send(message)
	password.clear()
	status.text = "Authentification en cours…"


func _disconnected(reason: String) -> void:
	account = ""
	lobby = {}
	_login()
	status.text = reason + " Reconnectez-vous pour retrouver votre partie."


func _error(reason: String) -> void:
	if is_instance_valid(skill_view):
		skill_view.notice = reason
		skill_view.update_profile(profile_progress)
		return
	if is_instance_valid(status):
		status.add_theme_color_override("font_color", u.RED)
		status.text = reason


func _received(message: Dictionary) -> void:
	match message.type:
		"error":
			_error(str(message.get("message", "Erreur du serveur.")))
		"notice":
			status.text = message.message
		"search":
			_base("Recherche de groupe")
			u.label(panel, "Recherche de joueurs de niveau proche…", Rect2(65, 265, 1050, 68), 24, u.SEA, u.CENTER)
			u.button(panel, "Annuler la recherche", Rect2(350, 420, 480, 60), _leave)
		"welcome":
			if profile_only:
				app.home()
				return
			lobby = {}
			account = str(message.get("username", ""))
			profile_progress = message.get("progress", {})
			wallet = int(message.get("wallet", 0))
			_home(int(message.get("best_room", 0)))
			if not message.get("reason", "").is_empty():
				_error(message.reason)
		"skill_progress":
			profile_progress = message.progress
			if is_instance_valid(skill_view):
				skill_view.notice = "Compétence enregistrée."
				skill_view.update_profile(profile_progress)
		"lobby":
			lobby = message
			_lobby()
		"state":
			_disconnect_signals()
			if local:
				client.reparent(app)
			app.group_battle(client, account, message)


func _choices(parent: Control, values: Dictionary, rect: Rect2, category: String) -> OptionButton:
	var option := OptionButton.new()
	for key in values:
		option.add_item(str(values[key]))
		option.set_item_metadata(option.item_count - 1, key)
		if not Store.profile_choice_unlocked(category, key, profile_progress):
			option.set_item_disabled(option.item_count - 1, true)
		elif key == profile_progress.get("starters", Store.DEFAULT_STARTERS).get(category, Store.DEFAULT_STARTERS[category]):
			option.select(option.item_count - 1)
	u.place(parent, option, rect)
	return option


func _home(best_room: int) -> void:
	_base("Multijoueur · " + account)
	u.label(panel, "En ligne : salle %d · %d partie(s) · %d victoire(s) · %d pièces" % [
		best_room, profile_progress.get("games", 0), profile_progress.get("wins", 0), wallet],
		Rect2(70, 80, 1030, 45), 20, u.SEA)
	if not profile_progress.get("run", {}).is_empty():
		_resume_menu()
		return
	u.label(panel, "Votre héros", Rect2(70, 150, 1030, 45), 25, u.GOLD)
	hero_name = _field(panel, "Nom du héros", Rect2(70, 205, 470, 50))
	hero_name.max_length = 20
	hero_name.text = (account if local else str(app.store.player_name)).left(20)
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
		Rect2(70, 630, 990, 62), 18, u.MUTED)
	u.button(panel, "Arbres de compétences", Rect2(70, 695, 300, 48), _skills)


func _skills() -> void:
	skill_view = SkillTree.new()
	u.place(self, skill_view, Rect2(0, 0, 1440, 900))
	skill_view.setup(u, profile_progress)
	if not local and app.store is AccountStore:
		skill_view.watch_store(app.store)
	skill_view.closed.connect(func(): skill_view.queue_free(); skill_view = null)
	skill_view.learn_requested.connect(func(class_kind: String, id: String):
		if local:
			var rank := int(profile_progress.get("skill_trees", {}).get(class_kind, {}).get(id, 0))
			client.send({"type": "learn_skill", "kind": class_kind, "skill": id, "rank": rank})
			skill_view.notice = "Enregistrement en cours."
		elif app.store.learn_skill(class_kind, id):
			profile_progress = app.nakama.profile
			skill_view.update_profile(profile_progress)
		else:
			skill_view.notice = "Achat impossible ou synchronisation en cours."
			skill_view.update_profile(profile_progress)
	)


func _resume_menu() -> void:
	client.check_closed()
	# Un autre joueur peut abandonner pendant que ce menu reste ouvert.
	var watch := Timer.new()
	panel.add_child(watch)
	watch.timeout.connect(func():
		if client.code.is_empty():
			client.check_closed()
	)
	watch.start(4.0)
	var saved: Dictionary = profile_progress.run
	var names: Array = saved.get("active", saved.party.map(func(p): return p.name))
	u.label(panel, "Aventure sauvegardée", Rect2(80, 192, 1020, 60), 26, u.GOLD, u.CENTER)
	u.label(panel, "  ·  ".join(names), Rect2(80, 260, 1020, 48), 20, u.IVORY, u.CENTER)
	u.button(panel, "Reprendre avec le groupe", Rect2(350, 355, 480, 65),
		func(): client.send({"type": "resume"}), "primary")
	u.button(panel, "Dissoudre le groupe" if _dissolves() else "Quitter la partie", Rect2(350, 451, 480, 55), _confirm_abandon, "danger")
	u.paragraph(panel, "Chaque membre doit reprendre la même aventure pour continuer. L’or déjà gagné est conservé.",
		Rect2(190, 545, 800, 95), 18, u.MUTED, u.CENTER)


func _dissolves() -> bool:
	var saved: Dictionary = profile_progress.run
	return saved.get("host", saved.party[0].name) == account or saved.get("active", saved.party).size() <= 2


func _confirm_abandon() -> void:
	var disband := _dissolves()
	_base("Dissoudre le groupe ?" if disband else "Quitter la partie ?")
	var info := "L’aventure prendra fin pour tous les joueurs." if disband else "Votre équipement ira au sac commun et les autres pourront continuer."
	u.paragraph(panel, info + " Vous conservez votre or et vos résultats déjà enregistrés.",
		Rect2(160, 205, 860, 160), 21, u.IVORY, u.CENTER)
	u.button(panel, "Annuler", Rect2(135, 445, 420, 60), _home.bind(int(profile_progress.best_floor)))
	u.button(panel, "Dissoudre" if disband else "Quitter", Rect2(625, 445, 420, 60),
		func(): client.send({"type": "abandon" if disband else "depart"}), "danger")


func _hero() -> Dictionary:
	var hero := {
		"name": hero_name.text.strip_edges(),
		"kind": kind.get_item_metadata(kind.selected),
		"personality": personality.get_item_metadata(personality.selected),
		"artifact": artifact.get_item_metadata(artifact.selected),
	}
	if not local:
		var tree: Dictionary = profile_progress.get("skill_trees", {}).get(hero.kind, {})
		hero.skills = {}
		for id in tree:
			# Les nombres du relais JSON sont relus en flottants avant comparaison du héros.
			hero.skills[id] = float(tree[id])
	return hero


func _create() -> void:
	if not local and not await app.flush_profile():
		_error("Impossible d’enregistrer votre profil. Réessayez.")
		return
	client.send({"type": "create", "hero": _hero()})


func _matchmake() -> void:
	if not local and not await app.flush_profile():
		_error("Impossible d’enregistrer votre profil. Réessayez.")
		return
	client.send({"type": "matchmake", "hero": _hero()})


func _join() -> void:
	if not local and not await app.flush_profile():
		_error("Impossible d’enregistrer votre profil. Réessayez.")
		return
	client.send({"type": "join", "code": code.text.strip_edges(), "hero": _hero()})


func _lobby() -> void:
	var players: Array = lobby.get("players", [])
	_base("Salle d’attente · %d / 4" % players.size())
	if lobby.get("public", false):
		u.label(panel, "Groupe public", Rect2(65, 92, 850, 50), 24, u.SEA)
	else:
		u.label(panel, "Code   " + lobby.code, Rect2(65, 92, 840, 50), 21, u.GOLD)
		u.button(panel, "Copier", Rect2(930, 91, 190, 50), _copy_code)
	for i in players.size():
		var player: Dictionary = players[i]
		var suffix := " · chef" if player.name == lobby.owner else ""
		if player.has("hero"):
			var hero: Dictionary = player.hero
			u.picture(panel, "res://assets/characters/%s.png" % Actors.portrait(hero.kind), Rect2(75, 171 + i * 86, 74, 74))
			u.label(panel, hero.name + " · " + u.CLASS_NAMES[hero.kind], Rect2(608, 179 + i * 86, 490, 55), 19, u.MUTED)
		u.label(panel, player.name + suffix, Rect2(165, 179 + i * 86, 427, 55), 21, u.IVORY)
	if lobby.get("owner", "") == account:
		var start: Button = u.button(panel, "Commencer", Rect2(350, 560, 480, 65), _start, "primary")
		start.disabled = players.size() < 2
		if start.disabled:
			u.label(panel, "En attente d’un deuxième joueur…", Rect2(80, 652, 1020, 55), 19, u.MUTED, u.CENTER)
	else:
		u.label(panel, "En attente du chef de groupe…", Rect2(80, 570, 1020, 55), 21, u.MUTED, u.CENTER)


func _copy_code() -> void:
	DisplayServer.clipboard_set(lobby.code)
	status.add_theme_color_override("font_color", u.SEA)
	status.text = "Code d’invitation copié."


func _start() -> void:
	client.send({"type": "start"})


func _leave() -> void:
	if local:
		if client.socket != null:
			client.send({"type": "leave"})
			client.close()
	elif client._connecting and not app.store.is_guest() and not client.busy:
		client._reset()
	elif client.busy or client.searching or not client.code.is_empty():
		client.send({"type": "leave"})
		return
	elif client._connecting and app.store.is_guest():
		app._new_session()
	app.home()
