extends SceneTree
## Parcours clavier/souris sur la scène principale, dans un dossier isolé.

const Main = preload("res://main.tscn")
const Store = preload("res://core/store.gd")

var app
var directory := "res://.godot/test-game-" + Crypto.new().generate_random_bytes(8).hex_encode()


func _initialize() -> void:
	_run.call_deferred()


func _click(x: float, y: float) -> void:
	var mouse := InputEventMouseButton.new()
	mouse.position = Vector2(x, y)
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	root.push_input(mouse, true)
	var release := mouse.duplicate()
	release.pressed = false
	root.push_input(release, true)


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event, true)
	var release := event.duplicate()
	release.pressed = false
	root.push_input(release, true)


func _launch() -> void:
	app = Main.instantiate()
	app.store = Store.new(directory)
	root.add_child(app)


func _run() -> void:
	create_timer(12.0).timeout.connect(func(): quit(1))
	var store := Store.new(directory)
	store.access.DisableAnimations = true
	store.access.MasterVolume = 0
	store.settings.GlobalHeroTurnChance = 1.0
	store.settings.SaveCharacterStatsAfterFightIfEnemyAttack = false
	store.settings.GlobalHeroDamageMultiplier = 0.1
	store.settings.GlobalEnemyHPModifier = 3.0
	store.settings.MaxRooms = 3
	assert(store.save_settings())
	_launch()
	await process_frame
	assert(app.screen.name == "Home")
	_click(135, 80)
	assert(app.overlay.visible)
	_click(701, 493)
	assert(app.profile == "user2" and not app.overlay.visible)
	_click(135, 80)
	_click(701, 374)
	assert(app.profile == "user1")
	_click(303, 562)
	assert(app.screen.name == "Creation" and app.screen.launch.disabled)
	_click(314, 179)
	_click(967, 308)
	_click(970, 543)
	assert(app.screen.kind == "Rogue" and app.screen.personality == "Brave")
	assert(app.screen.artifact == "CharmOfFocus")
	app.screen.hero_name.text = "Lune"
	app.screen.hero_name.text_changed.emit("Lune")
	_click(970, 780)
	assert(app.screen.name == "Battle" and app.screen.saved)
	var state: Dictionary = app.game.state
	assert(state.hero.name == "Lune" and state.hero.kind == "Rogue")
	assert(state.room == 1 and state.turn == 0 and state.phase == "fight")
	var target: Vector2 = app.screen.enemies[0].target.get_global_rect().get_center()
	_click(target.x, target.y)
	assert(state.turn == 1 and state.phase == "fight")
	_key(KEY_I)
	assert(app.overlay.visible)
	_key(KEY_1)
	assert(state.turn == 1)
	_key(KEY_ESCAPE)
	assert(not app.overlay.visible)
	_key(KEY_1)
	assert(state.turn == 2)
	_key(KEY_J)
	await process_frame
	await process_frame
	var journal = app.overlay.get_child(0).get_child(-1).get_child(0)
	assert(journal.get_child_count() == state.log.size() and journal.get_child(0).size.y >= 20)
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	assert(app.overlay.visible)
	_click(720, 535)
	assert(app.screen.name == "Home")
	assert(store.saves("user1").size() == 1 and store.saves("user2").is_empty())
	app.free()
	_launch()
	_click(280, 641)
	await process_frame
	await process_frame
	assert(app.screen.name == "History")
	_click(1049, 232)
	assert(app.screen.name == "Battle")
	assert(app.game.state.rng_state == state.rng_state and app.game.state.turn == 2)
	assert(app.game.state.enemies.size() == state.enemies.size())
	_click(1225, 800)
	_click(850, 549)
	assert(app.game.state.room == 2 and app.game.state.hero.hp == state.hero.hp - 3)
	app.store.settings.GlobalHeroDamageMultiplier = 3.0
	for room in [2, 3]:
		for i in 200:
			if app.game.state.phase != "fight":
				break
			_key(KEY_1)
		assert(app.game.state.phase == "cleared")
		_key(KEY_ENTER)
	assert(app.game.state.phase == "victory" and app.overlay.visible)
	assert(store.saves("user1").front().phase == "victory")
	_click(506, 718)
	assert(app.screen.name == "Home")
	_click(287, 644)
	await process_frame
	await process_frame
	_click(1182, 221)
	assert(app.overlay.visible)
	_click(846, 542)
	assert(store.saves("user1").is_empty())
	app.free()
	var path := ProjectSettings.globalize_path(directory)
	for file in ["settings.json", "saves/user1", "saves", ""]:
		assert(DirAccess.remove_absolute(path.path_join(file)) == OK)
	print("OK — profils, création, clics, combat, pause, reprise après relance, fuite, victoire et suppression")
	quit(0)
