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
}

var u := Kit.new()
var store := Store.new()
var game := Adventure.new()
var profile := "user1"
var screen: Control
var modal_back: Callable
var _return_focus: Control
var _song := ""
var _closing := false

@onready var overlay: ColorRect = $Overlay
@onready var music: AudioStreamPlayer = $Music


func _ready() -> void:
	get_tree().auto_accept_quit = false
	store.load_settings()
	if not store.enabled(profile):
		profile = "user2" if store.enabled("user2") else "admin"
	configure()
	screen = $Screen/Home
	screen.setup(self)
	soundtrack("launch_menu")


func configure() -> void:
	u.configure(store.access)
	theme = u.theme
	var master := float(store.access.MasterVolume) / 100.0
	music.volume_linear = master * store.access.MusicVolume / 100.0 * 0.38
	$Effects.volume_linear = master * store.access.SfxVolume / 100.0 * 0.72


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


func navigate(page: String, song: String) -> void:
	close_modal()
	u.clear($Screen)
	soundtrack(song)
	screen = PAGES[page].instantiate()
	$Screen.add_child(screen)
	screen.setup(self)


func home() -> void:
	navigate("home", "launch_menu")


func creation() -> void:
	navigate("creation", "start_menu")


func history() -> void:
	navigate("history", "start_menu")


func begin(hero_name: String, kind: String, personality: String, artifact: String) -> void:
	game = Adventure.new()
	game.start(hero_name, kind, personality, artifact, store.settings)
	navigate("battle", "fight_room")


func resume(data: Dictionary) -> void:
	if game.restore(data, store.settings):
		navigate("battle", "fight_room")
	else:
		message("Partie illisible", "Impossible de charger cette aventure.")


func modal(back := Callable()) -> ColorRect:
	if not overlay.visible:
		_return_focus = get_viewport().gui_get_focus_owner()
		get_viewport().gui_release_focus()
		$Screen.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	u.clear(overlay)
	overlay.color.a = 0.98 if u.opaque else 0.76
	overlay.show()
	modal_back = back
	return overlay


func close_modal() -> void:
	if not overlay.visible:
		return
	overlay.hide()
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
	u.place(modal(), view, FULL)
	view.applied.connect(configure)
	view.closed.connect(home)
	view.setup(store, profile == "admin", tab)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.echo:
		return
	if event.keycode == KEY_F11:
		var fullscreen := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if fullscreen else DisplayServer.WINDOW_MODE_FULLSCREEN)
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
		shutdown()


func shutdown() -> void:
	if _closing:
		return
	_closing = true
	music.stop()
	$Effects.stop()
	# Laisser au mixeur le temps de libérer les flux avant la fermeture.
	await get_tree().create_timer(0.12).timeout
	get_tree().quit()
