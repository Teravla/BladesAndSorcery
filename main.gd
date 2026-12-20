extends Control

const Kit = preload("res://ui/kit.gd")
const Store = preload("res://core/store.gd")
const Adventure = preload("res://core/adventure.gd")
const Settings = preload("res://ui/settings.gd")
const FULL := Rect2(0, 0, 1440, 900)
const PAGES := {
	"home": preload("res://ui/home.tscn"),
	"creation": preload("res://ui/creation.tscn"),
	"history": preload("res://ui/history.tscn"),
	"battle": preload("res://ui/battle.tscn"),
	"coop": preload("res://ui/coop_battle.tscn"),
	"lobby": preload("res://ui/lobby.tscn"),
	"adventure": preload("res://ui/v3_battle.tscn"),
}

var u := Kit.new()
const AccountStore = preload("res://core/account_store.gd")
const Nakama = preload("res://network/nakama.gd")
var store: Store = AccountStore.new()
var nakama: Nakama
var game := Adventure.new()
var preferences_view: Settings
var dungeon_progress_directory := "user://dungeon_progress"
var inventory_options := {"filter": 1, "sort": 0}
var screen: Control
var modal_back: Callable
var _return_focus: Control
var _song := ""
var _closing := false
var tutorial := false
var tutorial_to_creation := false
var _preview_resolution := ""
var _preview_fullscreen := false
var itch_link_pending := false

@onready var overlay: ColorRect = $Overlay
@onready var music: AudioStreamPlayer = $Music


func _ready() -> void:
	get_tree().auto_accept_quit = false
	store.load_settings()
	_new_session()
	configure()
	screen = $Screen/Home
	screen.setup(self)
	resized.connect(_extend_background)
	_extend_background.call_deferred()
	soundtrack("launch_menu")
	var args := OS.get_cmdline_user_args()
	var requested := "--itch-auto" in args or "--itch-link" in args
	if OS.get_environment("ITCHIO_API_KEY").strip_edges().is_empty():
		if requested:
			message.call_deferred("Connexion itch.io indisponible",
				"Aucun jeton reçu. Ouvrez le jeu depuis l’application itch.io avec un compte connecté.")
		return
	if OS.has_feature("editor") and not requested and not nakama.local_mode():
		return
	itch_link_pending = "--itch-link" in args
	if itch_link_pending:
		screen._online.call_deferred(true)
	else:
		_start_itch.call_deferred()


func _start_itch() -> void:
	var panel := u.panel(modal(_cancel_itch), Rect2(390, 285, 660, 240))
	u.label(panel, "Connexion itch.io…", Rect2(20, 30, 620, 60), 26, u.GOLD, u.CENTER, true)
	u.button(panel, "Annuler", Rect2(210, 145, 240, 56), _cancel_itch)
	nakama.failed.connect(_itch_failed, CONNECT_ONE_SHOT)
	nakama.disconnected.connect(_itch_failed, CONNECT_ONE_SHOT)
	nakama.authenticated.connect(_itch_authenticated, CONNECT_ONE_SHOT)
	await nakama.login_itch(OS.get_environment("ITCHIO_API_KEY"))


func _cancel_itch() -> void:
	_new_session()
	close_modal()


func _itch_failed(reason: String) -> void:
	if nakama.authenticated.is_connected(_itch_authenticated):
		nakama.authenticated.disconnect(_itch_authenticated)
	if nakama.failed.is_connected(_itch_failed):
		nakama.failed.disconnect(_itch_failed)
	if nakama.disconnected.is_connected(_itch_failed):
		nakama.disconnected.disconnect(_itch_failed)
	message("Connexion itch.io impossible", reason)


func _itch_authenticated() -> void:
	if nakama.failed.is_connected(_itch_failed):
		nakama.failed.disconnect(_itch_failed)
	if nakama.disconnected.is_connected(_itch_failed):
		nakama.disconnected.disconnect(_itch_failed)
	navigate("lobby", "start_menu")
	print("itch.io — connexion Nakama réussie, lobby ouvert")


func _new_session() -> void:
	if is_instance_valid(nakama):
		nakama.close()
		remove_child(nakama)
		nakama.queue_free()
	nakama = Nakama.new()
	add_child(nakama)
	nakama.authenticated.connect(func(): store.attach(nakama))
	nakama.disconnected.connect(func(_reason): store.detach())


func flush_profile() -> bool:
	return await store.flush() if store is AccountStore else true


func logout() -> void:
	if not await flush_profile():
		message("Synchronisation impossible", "Les dernières modifications ne sont pas sur Nakama. Vous pouvez réessayer ou les abandonner.", _logout_now, "Abandonner")
		return
	_logout_now()


func _logout_now() -> void:
	store.detach()
	nakama.sign_out()
	nakama = null
	_new_session()
	game = Adventure.new()
	home()


func configure() -> void:
	u.configure(store.access)
	theme = u.theme
	_preview(store.access)


func _preview(options: Dictionary) -> void:
	var master := float(options.MasterVolume) / 100.0
	music.volume_linear = master * options.MusicVolume / 100.0 * 0.38
	$Effects.volume_linear = master * options.SfxVolume / 100.0 * 0.72
	texture_filter = {
		"original": CanvasItem.TEXTURE_FILTER_PARENT_NODE,
		"nearest": CanvasItem.TEXTURE_FILTER_NEAREST,
		"linear": CanvasItem.TEXTURE_FILTER_LINEAR,
	}[options.TextureFilter]
	for art in get_tree().get_nodes_in_group("pixel_art"):
		if is_ancestor_of(art):
			art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if options.TextureFilter == "original" else CanvasItem.TEXTURE_FILTER_PARENT_NODE
	if DisplayServer.get_name() != "headless":
		var window := get_window()
		var full := window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
		if full != options.Fullscreen:
			window.mode = Window.MODE_FULLSCREEN if options.Fullscreen else Window.MODE_WINDOWED
		if not options.Fullscreen and (options.Resolution != _preview_resolution or _preview_fullscreen):
			var dimensions: PackedStringArray = options.Resolution.split("x")
			var resolution := Vector2i(int(dimensions[0]), int(dimensions[1]))
			if window.mode == Window.MODE_MAXIMIZED:
				window.mode = Window.MODE_WINDOWED
			if window.size != resolution:
				window.size = resolution
				var area := DisplayServer.screen_get_usable_rect(window.current_screen)
				var offset := (area.size - window.size) / 2
				window.position = area.position + Vector2i(maxi(0, offset.x), maxi(0, offset.y))
	_preview_resolution = options.Resolution
	_preview_fullscreen = options.Fullscreen


func soundtrack(song: String) -> void:
	if _song == song or DisplayServer.get_name() == "headless":
		return
	_song = song
	var stream: AudioStreamMP3 = load("res://assets/audio/music/%s_music.mp3" % song)
	stream.loop = true
	music.stream = stream
	music.play()


func sound(effect: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var player: AudioStreamPlayer = $Effects
	var stream: AudioStream = load("res://assets/audio/sfx/%s_sfx.wav" % effect)
	if player.stream != stream:
		player.stream = stream
	player.play()


func group_battle(client, account: String, message: Dictionary) -> void:
	tutorial = false
	game = Adventure.new()
	navigate("coop", "fight_room", {"client": client, "account": account, "message": message})


func navigate(page: String, song: String, group := {}) -> void:
	close_modal()
	u.clear($Screen)
	soundtrack(song)
	screen = PAGES[page].instantiate()
	$Screen.add_child(screen)
	if not group.is_empty():
		screen.bind_group(group)
	screen.setup(self)
	_extend_background()


func _extend_background() -> void:
	if not is_instance_valid(screen):
		return
	var background := screen.get_node_or_null("Background") as TextureRect
	if background == null:
		return
	var bounds := background_bounds()
	var position := bounds.position
	var shift: Vector2 = position - background.position
	for child in background.get_children():
		if child is Control:
			child.position -= shift
	background.position = position
	background.size = bounds.size
	if screen.has_method("set_background_bounds"):
		screen.set_background_bounds(bounds)


func background_bounds() -> Rect2:
	return Rect2(-$Screen.position, size)


func home() -> void:
	navigate("home", "launch_menu")


func creation() -> void:
	if not store.tutorial_offered:
		var panel := u.panel(modal(), Rect2(360, 260, 720, 380))
		u.label(panel, "Découvrir le jeu", Rect2(20, 25, 680, 60), 32, u.GOLD, u.CENTER, true)
		u.paragraph(panel, "Suivez une courte partie guidée avant votre première aventure. Vous pourrez la quitter ou la rejouer à tout moment.",
			Rect2(50, 100, 620, 120), 21, u.IVORY, u.CENTER)
		u.button(panel, "Passer", Rect2(65, 265, 270, 60), _choose_tutorial.bind(false))
		u.button(panel, "Tutoriel", Rect2(385, 265, 270, 60), _choose_tutorial.bind(true), "primary")
		return
	_open_creation()


func _choose_tutorial(start: bool) -> void:
	store.tutorial_offered = true
	if not store.save_settings():
		store.tutorial_offered = false
		message("Enregistrement impossible", "Impossible de mémoriser votre choix. Vérifiez l’espace disque et réessayez.")
		return
	close_modal()
	if start:
		start_tutorial(true)
	else:
		_open_creation()


func _open_creation() -> void:
	navigate("creation", "start_menu")


func start_tutorial(then_create := false) -> void:
	if not store.tutorial_offered:
		store.tutorial_offered = true
		if not store.save_settings():
			store.tutorial_offered = false
			message("Enregistrement impossible", "Impossible de mémoriser votre choix. Vérifiez l’espace disque et réessayez.")
			return
	tutorial = true
	tutorial_to_creation = then_create
	game = Adventure.new()
	var rules := Store.GAMEPLAY.duplicate(true)
	rules.MaxRooms = 2
	rules.SaveCharacterStatsAfterFightIfEnemyAttack = false
	rules.EnableExtraTurns = false
	game.start("Apprenti", "Warrior", "Standard", "RingOfVigor", rules, false, false)
	game.state.hero.hp = game.stats().max_hp
	game.state.hero.stunned = false
	game.state.enemies = [game.state.enemies[0]]
	game.state.enemies[0].hp = 1
	game.state.enemies[0].max_hp = 1
	game.state.enemies[0].dodge = 0.0
	game.state.enemies[0].soak = 0
	game.state.inventory = ["CharmOfFocus"]
	game.state.log = ["Salle 1 · Entraînement."]
	game.events.clear()
	navigate("battle", "fight_room")


func finish_tutorial() -> void:
	var create := tutorial_to_creation
	tutorial = false
	tutorial_to_creation = false
	if create:
		_open_creation()
	else:
		home()


func history() -> void:
	navigate("history", "start_menu")


func begin(hero_name: String, kind: String, personality: String, artifact: String) -> void:
	if not store.class_unlocked(kind) or not store.unlocked(kind, personality) or not store.artifact_unlocked(artifact):
		message("Choix verrouillé", "Ce personnage, cette personnalité ou cet artefact n’est pas encore débloqué.")
		return
	game = Adventure.new()
	tutorial = false
	game.start(hero_name, kind, personality, artifact, store.rules_for(store.creative_mode), store.creative_mode,
		not store.is_guest(), store.skill_tree(kind))
	navigate("battle", "fight_room")


func resume(data: Dictionary) -> void:
	if Adventure.is_valid(data) and game.restore(data, store.rules_for(data.get("creative", false))):
		tutorial = false
		navigate("battle", "fight_room")
	else:
		message("Partie illisible", "Impossible de charger cette aventure.")


func modal(back := Callable()) -> ColorRect:
	if not overlay.visible:
		_return_focus = get_viewport().gui_get_focus_owner()
		get_viewport().gui_release_focus()
		$Screen.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	u.clear(overlay)
	$Dimmer.color.a = 0.98 if u.opaque else 0.76
	$Dimmer.show()
	overlay.show()
	modal_back = back
	return overlay


func close_modal() -> void:
	if not overlay.visible:
		return
	if is_instance_valid(preferences_view):
		preferences_view = null
		_preview(store.access)
	overlay.hide()
	$Dimmer.hide()
	u.clear(overlay)
	$Screen.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	if is_instance_valid(_return_focus) and _return_focus.is_inside_tree() and _return_focus.is_visible_in_tree():
		_return_focus.grab_focus()
	_return_focus = null
	modal_back = Callable()


func message(title: String, body: String, action := Callable(), confirm := "Confirmer", cancel := Callable()) -> void:
	var panel := u.panel(modal(cancel), Rect2(390, 285, 660, 330))
	u.label(panel, title, Rect2(20, 32, 620, 55), 30, u.GOLD, u.CENTER, true)
	u.paragraph(panel, body, Rect2(48, 96, 564, 105), 21, u.IVORY, u.CENTER)
	if action.is_valid():
		u.button(panel, "Annuler", Rect2(70, 235, 240, 56), cancel if cancel.is_valid() else close_modal)
		u.button(panel, confirm, Rect2(350, 235, 240, 56), func():
			close_modal()
			action.call()
		, "danger")
	else:
		u.button(panel, "Fermer", Rect2(210, 235, 240, 56), close_modal, "primary")


func preferences(tab := "access") -> void:
	var view := Settings.new()
	preferences_view = view
	u.place(modal(), view, FULL)
	view.applied.connect(configure)
	view.preview.connect(_preview)
	view.closed.connect(home)
	view.setup(store, tab)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.echo:
		return
	if event.keycode == KEY_F11:
		if is_instance_valid(preferences_view):
			preferences_view.toggle_fullscreen()
		else:
			store.access.Fullscreen = not store.access.Fullscreen
			_preview(store.access)
			if not store.save_settings():
				push_warning("Impossible de mémoriser le mode plein écran.")
	elif event.keycode == KEY_ESCAPE:
		if overlay.visible:
			if modal_back.is_valid():
				modal_back.call()
			else:
				close_modal()
		elif screen.has_method("back"):
			screen.back()
		else:
			home()
	elif not overlay.visible and screen.has_method("shortcut"):
		var number_row: bool = event.physical_keycode in [KEY_1, KEY_2, KEY_3]
		screen.shortcut(event.physical_keycode if number_row else event.keycode)
	else:
		return
	get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if is_instance_valid(screen) and screen.has_method("request_quit"):
			screen.request_quit()
		else:
			shutdown()


func shutdown() -> void:
	if _closing:
		return
	_closing = true
	if store is AccountStore and store.syncing:
		message("Synchronisation", "Enregistrement de votre aventure sur Nakama…")
	if not await flush_profile():
		_closing = false
		message("Synchronisation impossible", "Les dernières modifications ne sont pas sur Nakama. Quitter malgré tout ?", _quit, "Quitter")
		return
	_quit()


func _quit() -> void:
	_closing = true
	while nakama.busy:
		await get_tree().process_frame
	nakama.close()
	music.stop()
	$Effects.stop()
	# Laisser au mixeur le temps de libérer les flux avant la fermeture.
	await get_tree().create_timer(0.12).timeout
	get_tree().quit()
