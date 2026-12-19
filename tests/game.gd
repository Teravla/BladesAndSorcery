extends SceneTree
## Parcours clavier/souris sur la scène principale, dans un dossier isolé.

const Main = preload("res://main.tscn")
const Store = preload("res://core/store.gd")
const Actors = preload("res://core/actors.gd")
const Inventory = preload("res://ui/inventory.gd")
const Coop = preload("res://core/coop.gd")
const CoopScene = preload("res://ui/coop_battle.tscn")
const Kit = preload("res://ui/kit.gd")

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
	root.size = Vector2i(1440, 900)
	var store := Store.new(directory)
	store.access.DisableAnimations = true
	store.access.MasterVolume = 0
	store.creative_mode = true
	store.settings.GlobalHeroTurnChance = 1.0
	store.settings.SaveCharacterStatsAfterFightIfEnemyAttack = false
	store.settings.GlobalHeroDamageMultiplier = 0.1
	store.settings.GlobalEnemyHPModifier = 3.0
	store.settings.MaxRooms = 3
	assert(store.save_settings())
	_launch()
	await process_frame
	assert(app.screen.name == "Home")
	for node in ["NewGame", "History", "Tutorial"]:
		assert(not app.screen.get_node(node).visible)
	_click(312, 628)
	assert(app.overlay.visible)
	var online = app.overlay.get_child(0)
	assert(online.password.secret and not online.local and online.email != null)
	online._authenticate(false)
	assert(not online.username.visible and online.email.has_focus())
	for button in online.panel.find_children("*", "Button", true, false):
		if button.text == "Créer un compte":
			button.pressed.emit()
	assert(online.username.visible)
	assert(online.panel.find_children("*", "OptionButton", true, false).is_empty())
	online.username.text = "Alice"
	online._authenticate(true)
	assert(online.email.has_focus() and "e-mail" in online.status.text and "passe" not in online.status.text)
	online.email.text = "alice@example.invalid"
	online._authenticate(true)
	assert(online.password.has_focus() and "Choisissez un mot de passe" in online.status.text)
	online.password.text = "court"
	online._authenticate(true)
	assert("8 caractères" in online.status.text)
	online.password.text = "huitmots"
	online.username.clear()
	online._authenticate(true)
	assert(online.username.has_focus() and "pseudo" in online.status.text)
	online._use_server(true)
	assert(online.password.secret and online.local)
	online._use_server(false)
	online.account = "Alice"
	online.profile_progress = {"games": 0, "wins": 0, "best_floor": 0, "earned": {}}
	online._home(0)
	assert(online.kind.is_item_disabled(1) and not online.kind.is_item_disabled(0))
	online.profile_progress["skill_trees"] = {"Warrior": {"vigor": 1}}
	var online_hero: Dictionary = online._hero()
	assert(online_hero == JSON.parse_string(JSON.stringify(online_hero)))
	online._skills()
	assert(is_instance_valid(online.skill_view))
	assert(online.skill_view.find_children("*", "Button", true, false).any(func(button): return button.text == "Apprendre"))
	for index in 6:
		var selector: OptionButton = online.skill_view.find_children("*", "OptionButton", true, false)[0]
		selector.select(index)
		selector.item_selected.emit(index)
		assert(not online.skill_view.selected.is_empty())
	online.skill_view.closed.emit()
	assert(online.skill_view == null)
	var cooperative = Coop.new()
	assert(cooperative.start([{"id": "Alice", "name": "Alice", "kind": "Warrior",
		"personality": "Standard", "artifact": "RingOfVigor"},
		{"id": "Bob", "name": "Bob", "kind": "Warrior", "personality": "Standard", "artifact": "RingOfVigor"}], {}))
	var game_state: Dictionary = cooperative.snapshot()
	online._received({"type": "state", "code": "test", "game": game_state, "paused": false})
	assert(app.screen.name == "CoopBattle" and not app.overlay.visible)
	assert(app.screen.hero != null and not app.screen.enemies.is_empty())
	var footer_nodes: Array = app.screen.get_node("HUD").find_children("*", "Label", false, false)
	var footer_labels: Array = footer_nodes.map(func(label): return label.text)
	for row in Kit.stat_rows(app.game.stats()):
		var title: String = Inventory.Items.STAT_SYMBOLS[row.key] + " " + row.label
		assert(footer_labels.has(title) and footer_labels.has(row.value))
		for label in footer_nodes.filter(func(node): return node.text == title or node.text == row.value):
			var font: Font = label.get_theme_font("font")
			assert(font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x <= label.size.x)
	assert(not app.screen.hero_commands.find_children("*", "Button", true, false).any(func(button): return "Journal" in button.text))
	var enemy = app.screen.enemies[0]
	assert(enemy.find_children("*", "Label", true, false).any(func(label): return game_state.enemies[0].name in label.text))
	assert(enemy.target.tooltip_text.contains(Inventory.Items.STAT_SYMBOLS.accuracy + " Précision"))
	app.screen._members.Bob.target.pressed.emit()
	assert(app.screen._inspect_id == "Bob" and not app.overlay.visible)
	assert(app.screen._inspect_panel.find_children("*", "Label", true, false).any(func(label): return label.text == "Bob"))
	game_state.heroes[1].hero.hp = 0
	app.nakama.message_received.emit({"type": "state", "code": "test", "game": game_state})
	var fallen = app.screen._members.Bob
	assert(not fallen.sprite.visible and fallen.death_mark.visible and not fallen.target.disabled)
	assert(app.screen._inspect_id == "Bob")
	assert(app.screen._inspect_panel.find_children("*", "Label", true, false).any(func(label): return label.text.begins_with("0 /")))
	app.screen._close_ally_stats()
	await process_frame
	var center: Vector2 = fallen.death_mark.global_position
	_click(center.x, center.y)
	assert(app.screen._inspect_id == "Bob" and not app.overlay.visible)
	var revive: Array = app.screen._inspect_panel.find_children("*", "Button", true, false).filter(func(button): return button.text == "Ressusciter")
	assert(revive.size() == 1)
	revive[0].pressed.emit()
	assert(app.overlay.visible)
	app.close_modal()
	game_state.heroes[1].revived = true
	app.nakama.message_received.emit({"type": "state", "code": "test", "game": game_state})
	assert(not app.screen._members.Bob.target.disabled and not app.screen._members.Bob.sprite.visible)
	assert(not app.screen._inspect_panel.find_children("*", "Button", true, false).any(func(button): return button.text == "Ressusciter"))
	app.screen._close_ally_stats()
	game_state.phase = "cleared"
	game_state.enemies = []
	game_state.loot = []
	game_state.shared = ["RingOfVigor"]
	game_state.recent_loot = ["RingOfVigor"]
	app.nakama.message_received.emit({"type": "state", "code": "test", "game": game_state, "paused": false})
	assert(app.screen.find_children("*", "Button", true, false).any(func(button): return button.text == "Ouvrir le sac commun"))
	assert(app.screen.hero_commands.get_child(1).disabled)
	assert(app.screen.hero_commands.find_children("*", "Button", true, false).any(func(button): return button.text == "Je suis prêt"))
	game_state.ready_votes = ["Alice"]
	app.nakama.message_received.emit({"type": "state", "code": "test", "game": game_state, "paused": false})
	assert(not app.screen.hero_commands.get_child(1).disabled)
	assert(app.screen.hero_commands.find_children("*", "Button", true, false).any(func(button): return button.text == "Annuler · prêt"))
	var observer = CoopScene.instantiate()
	root.add_child(observer)
	observer.hide()
	observer.u = app.u
	observer.state = game_state.duplicate(true)
	observer._loot()
	var unchanged: Dictionary = game_state.duplicate(true)
	var loot_item: Button = app.screen._loot_scroll.find_children("*", "Button", true, false)[0]
	assert(loot_item.find_children("*", "Label", true, false).any(
		func(label): return label.text == "Valeur %d" % Inventory.Items.item("RingOfVigor").value))
	loot_item.pressed.emit()
	assert(not app.screen._loot_panel.visible and observer._loot_panel.visible and game_state == unchanged)
	var group_bag = app.overlay.get_child(0)
	assert(group_bag is Inventory and group_bag._command.is_valid())
	assert(group_bag._shared and group_bag.state.inventory == ["RingOfVigor"])
	assert(group_bag._selected == group_bag._bag_buttons.RingOfVigor)
	assert(not group_bag.find_children("*", "Button", true, false).any(
		func(button): return button.text.begins_with("Mon sac") or button.text.begins_with("Commun (")))
	group_bag._equip(0, "Artifact2")
	assert(group_bag.state.inventory == ["RingOfVigor"])
	app.close_modal()
	app.nakama.message_received.emit({"type": "state", "code": "test", "game": game_state, "paused": false})
	assert(not app.screen.find_children("*", "Button", true, false).any(func(button): return button.text == "Ouvrir le sac commun"))
	assert(observer._loot_panel.visible)
	game_state.room += 1
	app.nakama.message_received.emit({"type": "state", "code": "test", "game": game_state, "paused": false})
	assert(app.screen._loot_panel.visible)
	var open_bag: Array = app.screen._loot_panel.find_children("*", "Button", true, false).filter(func(button): return button.text == "Ouvrir le sac commun")
	open_bag[0].pressed.emit()
	assert(not app.screen._loot_panel.visible and app.overlay.visible and observer._loot_panel.visible)
	app.close_modal()
	observer.free()
	app.screen.back()
	assert(app.overlay.visible)
	app.nakama.message_received.emit({"type": "welcome", "reason": ""})
	assert(app.screen.name == "Home" and not app.overlay.visible)
	_click(135, 80)
	assert(app.overlay.visible)
	var field = app.preferences_view.find_children("*", "LineEdit", true, false)[0]
	field.text_changed.emit("  Aurore  ")
	app.preferences_view._apply()
	assert(app.store.player_name == "Aurore" and not app.overlay.visible)
	_click(135, 820)
	assert(app.preferences_view._tab == "access")
	var slider = app.preferences_view.find_children("*", "HSlider", true, false)[0]
	slider.value = 25
	assert(is_equal_approx(app.music.volume_linear, 0.095))
	_key(KEY_F11)
	assert(app.preferences_view._fullscreen.button_pressed)
	_key(KEY_ESCAPE)
	assert(not app.store.access.Fullscreen and app.music.volume_linear < 0.001)
	_key(KEY_F11)
	assert(app.store.access.Fullscreen)
	_key(KEY_F11)
	_click(135, 820)
	app.preferences_view._page("gameplay")
	var rooms: HSlider = app.preferences_view.find_children("*", "HSlider", true, false)[0]
	rooms.value = 2
	app.preferences_view._page("access")
	var toggles: Array = app.preferences_view.find_children("*", "CheckButton", true, false)
	for toggle in toggles:
		if toggle.text == "Contraste élevé":
			toggle.button_pressed = true
		elif toggle.text == "Fonds opaques" or toggle.text == "Agrandir l’interface":
			toggle.button_pressed = true
	var selectors: Array = app.preferences_view.find_children("*", "OptionButton", true, false)
	selectors[0].select(3)
	selectors[0].item_selected.emit(3)
	selectors[1].select(1)
	selectors[1].item_selected.emit(1)
	assert(app.preferences_view._kit.font_size(20) == 26)
	assert(app.preferences_view.theme.default_font is SystemFont)
	assert(not app.u.high_contrast and app.u.font_size(20) == 20)
	app.preferences_view._page("graphics")
	var graphics: Array = app.preferences_view.find_children("*", "OptionButton", true, false)
	graphics[0].select(2)
	graphics[0].item_selected.emit(2)
	graphics[1].select(2)
	graphics[1].item_selected.emit(2)
	for toggle in app.preferences_view.find_children("*", "CheckButton", true, false):
		if toggle.text == "Effets visuels des impacts":
			toggle.button_pressed = false
	assert(app.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR)
	app.preferences_view._page("access")
	slider = app.preferences_view.find_children("*", "HSlider", true, false)[0]
	slider.value = 50
	app.preferences_view._apply()
	assert(app.store.settings.MaxRooms == 2 and app.u.high_contrast)
	assert(app.u.opaque and app.screen.get_node("Shade").visible)
	assert(app.screen.get_node("NewGame").get_theme_font_size("font_size") == 29)
	assert(app.screen.get_node("NewGame").get_theme_font("font") is SystemFont)
	var entrance: Button = app.screen.get_node("Multiplayer")
	var button_style := entrance.get_theme_stylebox("normal")
	var text_width := entrance.get_theme_font("font").get_string_size(
		entrance.text, HORIZONTAL_ALIGNMENT_LEFT, -1, entrance.get_theme_font_size("font_size")).x
	assert(text_width <= entrance.size.x - button_style.get_content_margin(SIDE_LEFT) \
		- button_style.get_content_margin(SIDE_RIGHT))
	assert(is_equal_approx(app.music.volume_linear, 0.19))
	var reloaded := Store.new(directory)
	reloaded.load_settings()
	assert(reloaded.settings.MaxRooms == 2 and reloaded.access.HighContrast)
	assert(reloaded.access.FontSize == "xl" and reloaded.access.FontFamily == "serif")
	assert(reloaded.access.LargeUi and reloaded.access.DisableTransparency)
	assert(reloaded.access.Resolution == "1280x800" and reloaded.access.TextureFilter == "linear")
	assert(not reloaded.access.VisualEffects and not app.u.visual_effects)
	_click(135, 820)
	app.preferences_view._page("graphics")
	app.preferences_view._restore_defaults()
	assert(app.texture_filter == CanvasItem.TEXTURE_FILTER_PARENT_NODE)
	_key(KEY_ESCAPE)
	assert(app.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR)
	_click(135, 820)
	app.preferences_view._restore_defaults()
	assert(app.preferences_view._kit.font_size(20) == 20)
	_key(KEY_ESCAPE)
	assert(app.u.font_size(20) == 26 and app.u.high_contrast)
	# La suite du parcours utilise trois salles et aucun son.
	app.store.settings.MaxRooms = 3
	app.store.access.MasterVolume = 0
	app.configure()
	app.creation()
	assert(app.overlay.visible and not app.store.tutorial_offered)
	_key(KEY_ESCAPE)
	assert(not app.store.tutorial_offered)
	app.creation()
	_click(500, 555)
	assert(app.screen.name == "Creation" and app.store.tutorial_offered)
	reloaded.load_settings()
	assert(reloaded.tutorial_offered)
	app.home()
	app.store.tutorial_offered = false
	assert(app.store.save_settings())
	app.creation()
	_click(850, 555)
	assert(app.tutorial and app.screen.name == "Battle" and store.saves().is_empty())
	assert(app.screen.enemies[0].target.get_theme_stylebox("focus") is StyleBoxEmpty)
	assert(app.screen.save_status.text.is_empty())
	for i in 20:
		if app.game.state.phase == "cleared":
			break
		app.screen.attack(0)
	assert(app.game.state.phase == "cleared" and app.screen.tutorial_step == 1)
	app.screen.advance()
	assert(not app.overlay.visible)
	app.game.state.loot = ["AncientCoin", "Heartstone"]
	app.game.state.inventory.append_array(app.game.state.loot)
	app.screen._refresh()
	var loot_buttons: Array = app.screen.get_node("HUD").find_children("*", "Button", true, false)
	var treasure_button: Button = loot_buttons.filter(func(button): return button.text.begins_with("Pièce Ancienne"))[0]
	assert(treasure_button.get_children().any(func(child): return child is Inventory.GearGlyph and child.kind == "Treasure"))
	assert(treasure_button.find_children("*", "Label", true, false).any(
		func(label): return label.text == "Valeur %d" % Inventory.Items.item("AncientCoin").value))
	treasure_button.pressed.emit()
	assert(app.screen.tutorial_step == 2 and app.overlay.visible)
	var tutorial_inventory = app.overlay.get_child(0)
	assert(tutorial_inventory._filter == 0 and tutorial_inventory._selected == tutorial_inventory._bag_buttons.AncientCoin)
	app.close_modal()
	app.screen.tutorial_inventory_options.filter = 2
	loot_buttons = app.screen.get_node("HUD").find_children("*", "Button", true, false)
	var artifact_button: Button = loot_buttons.filter(func(button): return button.text.begins_with("Pierre-Cœur"))[0]
	assert(artifact_button.get_children().any(func(child): return child is Inventory.GearGlyph and child.kind == "Artifact"))
	assert(artifact_button.find_children("*", "Label", true, false).any(
		func(label): return label.text == "Valeur %d" % Inventory.Items.item("Heartstone").value))
	artifact_button.pressed.emit()
	tutorial_inventory = app.overlay.get_child(0)
	assert(tutorial_inventory._filter == 1 and tutorial_inventory._selected == tutorial_inventory._bag_buttons.Heartstone)
	tutorial_inventory._equip(0, "Artifact2")
	assert(app.game.state.equipment.Artifact2 == "CharmOfFocus")
	app.close_modal()
	app.screen.advance()
	assert(app.overlay.visible and store.saves().is_empty())
	app.finish_tutorial()
	assert(not app.tutorial and app.screen.name == "Creation" and store.saves().is_empty())
	app.home()
	app.store.tutorial_offered = false
	assert(app.store.save_settings())
	app.start_tutorial()
	assert(app.tutorial and app.screen.name == "Battle")
	assert(app.store.tutorial_offered)
	reloaded.load_settings()
	assert(reloaded.tutorial_offered)
	var preview_options: Dictionary = app.store.access.duplicate(true)
	preview_options.TextureFilter = "original"
	app._preview(preview_options)
	assert(app.screen.hero.sprite.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST)
	preview_options.TextureFilter = "linear"
	app._preview(preview_options)
	assert(app.screen.hero.sprite.texture_filter == CanvasItem.TEXTURE_FILTER_PARENT_NODE)
	app.u.animated = true
	var practice_enemy = app.screen.enemies[0]
	var child_count: int = practice_enemy.get_child_count()
	app.screen.attack(0)
	var expected_hp: int = app.game.events[0].target_hp
	await create_timer(0.20).timeout
	assert(practice_enemy.hp_caption.text == "%d / 1 PV" % expected_hp)
	assert(practice_enemy.get_child_count() == child_count)
	await create_timer(0.75).timeout
	app.u.animated = false
	app.finish_tutorial()
	assert(not app.tutorial and app.screen.name == "Home" and store.saves().is_empty())
	app.creation()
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
	assert(app.screen.save_status.text.is_empty())
	app.screen.saved = false
	app.screen._show_save_status()
	assert(app.screen.save_status.text == "Échec de la sauvegarde")
	app.screen.saved = true
	app.screen._show_save_status()
	var state: Dictionary = app.game.state
	assert(state.hero.name == "Lune" and state.hero.kind == "Rogue")
	assert(state.room == 1 and state.turn == 0 and state.phase == "fight")
	var target: Vector2 = app.screen.enemies[0].target.get_global_rect().get_center()
	_click(target.x, target.y)
	assert(state.turn == 1 and state.phase == "fight")
	_key(KEY_I)
	assert(app.overlay.visible)
	assert(app.overlay.get_child(0)._filter == 1)
	app.overlay.get_child(0)._set_filter(2)
	_key(KEY_1)
	assert(state.turn == 1)
	_key(KEY_ESCAPE)
	assert(not app.overlay.visible)
	_key(KEY_I)
	assert(app.overlay.get_child(0)._filter == 1)
	_key(KEY_ESCAPE)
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
	assert(store.saves().size() == 1)
	app.free()
	_launch()
	assert(app.store.player_name == "Aurore")
	assert(app.screen.get_node("NewGame").get_theme_font_size("font_size") == 29)
	assert(app.screen.get_node("NewGame").get_theme_font("font") is SystemFont)
	assert(app.screen.get_node("Shade").visible)
	app.history()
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
	app.game.settings.GlobalHeroDamageMultiplier = 3.0
	for room in [2, 3]:
		for i in 200:
			if app.game.state.phase != "fight":
				break
			_key(KEY_1)
		assert(app.game.state.phase == "cleared")
		_key(KEY_ENTER)
	assert(app.game.state.phase == "victory" and app.overlay.visible)
	assert(store.saves().front().phase == "victory")
	_click(506, 718)
	assert(app.screen.name == "Home")
	app.history()
	await process_frame
	await process_frame
	_click(1182, 221)
	assert(app.overlay.visible)
	_click(846, 542)
	assert(store.saves().is_empty())
	app.store.creative_mode = false
	app.store.settings.MaxRooms = 2
	app.store.settings.GlobalHeroHPModifier = 3.0
	assert(app.store.save_settings())
	app.creation()
	assert(not app.screen.classes.Warrior.disabled and app.screen.classes.Rogue.disabled)
	assert(not app.screen.traits.Standard.disabled and app.screen.traits.Brave.disabled)
	assert(not app.screen.artifacts.RingOfVigor.disabled and app.screen.artifacts.CharmOfFocus.disabled)
	app.begin("Normale", "Warrior", "Standard", "RingOfVigor")
	assert(not app.game.state.creative and app.game.state.max_rooms == 200)
	assert(app.game.state.hero.max_hp == 115)
	app.game.state.enemies.clear()
	app.game.state.phase = "cleared"
	app.game.state.inventory = ["AncientCoin"]
	app.screen._refresh()
	app.screen.inventory()
	var sale_inventory = app.overlay.get_child(0)
	assert(sale_inventory._sell_item.is_valid())
	sale_inventory._sell(0)
	assert(app.screen.saved and app.game.state.inventory.is_empty())
	assert(app.store.gold() == Inventory.Items.item("AncientCoin").value)
	app.close_modal()
	app.home()
	app.store.creative_mode = true
	assert(app.store.save_settings())
	app.home()
	assert(not app.screen.find_children("*", "Label", true, false).any(func(label): return label.text == "Mode Créatif"))
	app.begin("Libre", "Warrior", "Standard", "RingOfVigor")
	assert(app.game.state.creative and app.game.state.max_rooms == 2 and app.game.state.hero.max_hp == 345)
	app.screen.inventory()
	assert(not app.overlay.get_child(0)._sell_item.is_valid())
	app.close_modal()
	assert(app.screen.get_node("HUD").find_children("*", "Label", true, false).any(func(label): return label.text == "Mode Créatif"))
	app.game.state.score = 99999
	app.screen.checkpoint()
	app.home()
	var home_labels: Array = app.screen.find_children("*", "Label", true, false)
	assert(not home_labels.any(func(label): return label.text.contains("Record du profil")))
	assert(not home_labels.any(func(label): return label.text.contains("99999")))
	app.history()
	assert(app.screen.find_children("*", "Label", true, false).any(func(label): return label.text.contains("Mode Créatif")))
	var creative: Dictionary = app.store.saves().filter(func(game): return game.hero.name == "Libre")[0]
	var normal: Dictionary = app.store.saves().filter(func(game): return game.hero.name == "Normale")[0]
	app.store.creative_mode = false
	assert(app.store.save_settings())
	app.free()
	_launch()
	assert(not app.store.creative_mode)
	creative = app.store.saves().filter(func(game): return game.hero.name == "Libre")[0]
	normal = app.store.saves().filter(func(game): return game.hero.name == "Normale")[0]
	app.resume(creative)
	assert(app.game.state.creative and app.game.settings.MaxRooms == 2)
	app.home()
	app.store.creative_mode = true
	app.resume(normal)
	assert(not app.game.state.creative and app.game.settings.MaxRooms == 200)
	app.home()
	app.begin("Potion", "Alchemist", "Standard", "RingOfVigor")
	app.game.state.hero.hp = 10
	app.screen._refresh()
	app.screen._ability()
	assert(app.game.state.potion_used and app.game.state.hero.hp > 10)
	app.home()
	app.begin("Allié", "Necromancer", "Standard", "RingOfVigor")
	app.game.settings.EnableExtraTurns = false
	app.game.settings.GlobalHeroDamageMultiplier = 3.0
	app.game.state.hero.damage_min = 300
	app.game.state.hero.damage_max = 300
	var defeated := Actors.enemy("Wolf", "Standard", 1, {}, app.game.rng)
	defeated.hp = 1
	defeated.initiative = 0.0
	var survivor := Actors.enemy("Goblin", "Standard", 1, {}, app.game.rng)
	survivor.max_hp = 2000
	survivor.hp = 2000
	survivor.soak = 999
	survivor.stun = 0.0
	survivor.initiative = 0.0
	app.game.state.enemies = [defeated, survivor]
	app.game.rng.seed = 42
	app.screen._refresh()
	app.u.animated = true
	app.screen.attack(0)
	await create_timer(2.0).timeout
	assert(not app.screen.busy and not app.game.state.corpse.is_empty())
	app.screen._ability()
	await create_timer(2.0).timeout
	assert(not app.screen.busy and not app.game.state.ally.is_empty())
	assert(is_instance_valid(app.screen.ally) and app.screen.saved)
	var saved_ally: Dictionary = app.store.saves().filter(func(game): return game.hero.name == "Allié")[0]
	app.home()
	app.resume(saved_ally)
	assert(not app.game.state.ally.is_empty() and is_instance_valid(app.screen.ally))
	app.u.animated = false
	app.home()
	root.size = Vector2i(3440, 1440)
	await process_frame
	await process_frame
	assert(app.size.is_equal_approx(Vector2(2150, 900)))
	var screen_area: Control = app.get_node("Screen")
	assert(screen_area.position.is_equal_approx(Vector2(355, 0)))
	assert(app.screen.get_node("Background").get_global_rect().is_equal_approx(Rect2(Vector2.ZERO, app.size)))
	assert(app.screen._menu_shade.get_global_rect().is_equal_approx(Rect2(Vector2.ZERO, app.size)))
	assert(app.screen._floor_shade.get_global_rect().position.x == 0 and app.screen._floor_shade.size.x == app.size.x)
	assert(app.screen.get_node("Shade").get_global_rect().position.x == 0)
	_click(355 + 135, 80)
	assert(app.overlay.visible and app.get_node("Dimmer").visible)
	assert(app.overlay.position.is_equal_approx(screen_area.position))
	assert(app.get_node("Dimmer").size.is_equal_approx(app.size))
	app.close_modal()
	app.creation()
	assert(app.screen.get_node("Background").get_global_rect().is_equal_approx(Rect2(Vector2.ZERO, app.size)))
	assert(app.screen.get_node("Shade").get_global_rect().is_equal_approx(Rect2(Vector2.ZERO, app.size)))
	app.begin("Large", "Warrior", "Standard", "RingOfVigor")
	assert(app.screen.get_node("Background").get_global_rect().is_equal_approx(Rect2(Vector2.ZERO, app.size)))
	for layer in [app.screen.get_node("Header"), app.screen.get_node("Footer"), app.screen._top_shade,
			app.screen._bottom_shade, app.screen._header_rule, app.screen._footer_rule]:
		assert(is_equal_approx(layer.get_global_rect().position.x, 0) and is_equal_approx(layer.size.x, app.size.x))
	app.screen._refresh()
	assert(is_equal_approx(app.screen._top_shade.get_global_rect().position.x, 0))
	assert(is_equal_approx(app.screen._footer_rule.size.x, app.size.x))
	var wide_target: Vector2 = app.screen.enemies[0].target.get_global_rect().get_center()
	_click(wide_target.x, wide_target.y)
	assert(app.game.state.turn == 1)
	root.size = Vector2i(1280, 800)
	await process_frame
	await process_frame
	assert(app.size.is_equal_approx(Vector2(1440, 900)))
	assert(is_equal_approx(app.screen.get_node("Header").size.x, 1440))
	assert(is_equal_approx(app.screen._bottom_shade.size.x, 1440))
	for save in app.store.saves():
		assert(app.store.erase(save))
	app.free()
	var path := ProjectSettings.globalize_path(directory)
	for file in ["settings.json", "settings.json.bak", "saves/player", "saves", ""]:
		assert(DirAccess.remove_absolute(path.path_join(file)) == OK)
	print("OK — profil, options, plein écran, création, clics, combat, pause, reprise après relance, fuite, victoire et suppression")
	quit(0)
