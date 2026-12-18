extends SceneTree

const Inventory = preload("res://ui/inventory.gd")
const Adventure = preload("res://core/adventure.gd")
const Kit = preload("res://ui/kit.gd")
const Store = preload("res://core/store.gd")

var edits := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(12.0).timeout.connect(func(): quit(1))
	var kit := Kit.new()
	kit.configure({})
	var game := Adventure.new()
	game.rng.seed = 123
	game.start("Yvain", "Warrior", "Standard", "RingOfVigor", {})
	game.state.inventory = ["SoulReaverScythe", "Heartstone", "AncientCoin", "AncientCoin"]
	var view := Inventory.new()
	var options := {}
	root.add_child(view)
	view.theme = kit.theme
	view.changed.connect(func(): edits += 1)
	view.setup(kit, game, options)
	# Le conteneur doit avoir disposé les piles avant de simuler la souris.
	await process_frame
	await process_frame
	assert(view._filter == 1 and view._bag_buttons.size() == 2)
	var initial: Dictionary = game.state.duplicate(true)
	var without_ring: Dictionary = initial.duplicate(true)
	assert(Inventory.Items.unequip(without_ring, "Artifact1"))
	view._slots.Artifact1.pressed.emit()
	assert(view._preview_source == "Artifact1" and game.state == initial)
	assert(view._slot_names.Artifact1.text == "Retrait prévu · Anneau de Vigueur")
	assert(not view._slot_names.Artifact1.tooltip_text.is_empty())
	var expected: Dictionary = Inventory.Items.stats(without_ring)
	assert(view._stats_panel.find_children("*", "Label", true, false).any(
		func(label): return label.text == "%d / %d" % [expected.hp, expected.max_hp]))
	assert(view._stats_panel.find_children("*", "Label", true, false).any(func(label): return label.text == "APERÇU"))
	view._drag_source = "Artifact1"
	assert(view._can_drop(Vector2.ZERO, {"id": "RingOfVigor", "index": -1, "slot": "Artifact1"}, "Artifact2"))
	assert(view._slot_names.Artifact2.text == "Anneau de Vigueur" and game.state == initial)
	view._notification(Control.NOTIFICATION_DRAG_END)
	assert(view._preview_source.is_empty() and view._slot_names.Artifact1.text == "Anneau de Vigueur")
	assert(game.state == initial)
	var ring_position: Vector2 = view._slots.Artifact1.get_global_rect().get_center()
	var other_position: Vector2 = view._slots.Artifact2.get_global_rect().get_center()
	_begin_drag(ring_position, other_position)
	assert(view._drag_source == "Artifact1" and view._preview_target == "Artifact2")
	assert(view._slot_names.Artifact2.text == "Anneau de Vigueur" and game.state == initial)
	var move_away := InputEventMouseMotion.new()
	move_away.position = Vector2(1430, 890)
	move_away.relative = move_away.position - other_position
	move_away.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(move_away, true)
	_release_drag(Vector2(1430, 890))
	assert(view._drag_source.is_empty() and view._preview_source.is_empty() and game.state == initial)
	var source: Vector2 = view._bag_buttons.SoulReaverScythe.get_global_rect().get_center()
	var target: Vector2 = view._slots.SideWeapon.get_global_rect().get_center()
	_drag(source, view._slots.Armor.get_global_rect().get_center())
	assert(edits == 0 and not game.state.equipment.has("Armor"))
	_drag(source, target)
	assert(edits == 1 and game.state.equipment.SideWeapon == "SoulReaverScythe")
	_drag(target, view._slots.MainWeapon.get_global_rect().get_center())
	assert(edits == 2 and game.state.equipment.MainWeapon == "SoulReaverScythe")
	assert(game.state.equipment.SideWeapon == "CrackedClub")
	for button in view._details.find_children("*", "Button", true, false):
		if button.text.begins_with("Échanger"):
			button.pressed.emit()
			break
	assert(edits == 3 and game.state.equipment.MainWeapon == "CrackedClub")
	assert(game.state.equipment.SideWeapon == "SoulReaverScythe")
	_drag(target, source)
	assert(edits == 4 and not game.state.equipment.has("SideWeapon"))
	view._set_filter(2)
	assert(view._bag_buttons.keys() == ["AncientCoin"])
	view._set_filter(1)
	assert(view._bag_buttons.size() == 2)
	view._bag_buttons.Heartstone.mouse_entered.emit()
	assert(view._comparison.visible)
	var captions: Array = view._comparison.find_children("*", "Label", true, false).map(func(label): return label.text)
	assert("Pierre-Cœur" in captions and "Anneau de Vigueur" in captions and "Emplacement libre" in captions)
	assert(captions.has(Inventory.Items.STAT_SYMBOLS.max_hp + " Pv Max"))
	var backgrounds := view._comparison.find_children("*", "Panel", false, false)
	assert(backgrounds.size() == 3)
	assert(backgrounds[0].get_theme_stylebox("panel").border_color != backgrounds[1].get_theme_stylebox("panel").border_color)
	assert("+30" in captions and "+10" in captions and "Δ +20" in captions and "Δ +30" in captions)
	var positive := view._comparison.find_children("*", "Label", true, false).filter(func(label): return label.text == "Δ +20")
	assert(positive.size() == 1 and positive[0].get_theme_color("font_color") == Inventory.GOOD)
	assert(view._bonus_color(-0.15, true) == Inventory.GOOD and view._bonus_color(0.15, true) == Kit.RED)
	assert(Inventory._bonus_text(0.0303, "agility", false) == "+3.03 %")
	assert(Inventory._bonus_text(0.0003, "agility", false) == "+0.03 %")
	for control in view._comparison.find_children("*", "Control", true, false):
		assert(control.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	game.state.equipment.Artifact1 = "Heartstone"
	view._show_comparison("RingOfVigor")
	var negative := view._comparison.find_children("*", "Label", true, false).filter(func(label): return label.text == "Δ -20")
	assert(negative.size() == 1 and negative[0].get_theme_color("font_color") == Kit.RED)
	game.state.equipment.Artifact1 = "RingOfVigor"
	view._show_comparison("CursedLeather")
	var labels := view._comparison.find_children("*", "Label", true, false)
	var vulnerability: Array = labels.filter(func(label): return label.text == "Δ +15 %")
	var resistance: Array = labels.filter(func(label): return label.text == "Δ -25 %")
	assert(vulnerability.any(func(label): return label.get_theme_color("font_color") == Kit.RED))
	assert(resistance.all(func(label): return label.get_theme_color("font_color") == Inventory.GOOD) and not resistance.is_empty())
	view._bag_buttons.Heartstone.mouse_exited.emit()
	assert(not view._comparison.visible)
	view._bag_buttons.Heartstone.pressed.emit()
	view._details.get_child(-1).pressed.emit()
	assert(edits == 5 and game.state.equipment.Artifact2 == "Heartstone")
	assert(game.stats().max_hp == 155)
	for button in view._details.find_children("*", "Button", true, false):
		if button.text == "Retirer":
			button.pressed.emit()
			break
	assert(edits == 6 and game.stats().max_hp == 125 and view._filter == 1)
	game.state.inventory = ["RustyDagger", "Heartstone", "SoulReaverScythe", "AncientCoin", "CrackedClub"]
	view._set_filter(0)
	assert(view._bag_buttons.keys() == ["SoulReaverScythe", "RustyDagger", "CrackedClub", "Heartstone", "AncientCoin"])
	var sort: OptionButton = view._scroll.get_parent().find_children("*", "OptionButton", true, false)[0]
	sort.select(1)
	sort.item_selected.emit(1)
	assert(view._bag_buttons.keys() == ["SoulReaverScythe", "Heartstone", "AncientCoin", "RustyDagger", "CrackedClub"])
	view._set_sort(2)
	assert(view._bag_buttons.keys() == ["RustyDagger", "SoulReaverScythe", "CrackedClub", "Heartstone", "AncientCoin"])
	view._set_filter(2)
	view.free()
	view = Inventory.new()
	root.add_child(view)
	view.setup(kit, game, options)
	assert(view._filter == 1 and view._sort == 2 and not view._bag_buttons.has("AncientCoin"))
	view._set_filter(2)
	assert(view._bag_buttons.keys() == ["AncientCoin"])
	view.free()
	view = Inventory.new()
	root.add_child(view)
	view.setup(kit, game, options, "Heartstone")
	assert(view._filter == 1 and view._selected == view._bag_buttons.Heartstone)
	view.free()
	options.filter = 1
	view = Inventory.new()
	root.add_child(view)
	view.setup(kit, game, options, "AncientCoin")
	assert(view._filter == 0 and view._selected == view._bag_buttons.AncientCoin)
	view.free()
	view = Inventory.new()
	root.add_child(view)
	view.setup(kit, game, options, "RingOfVigor")
	assert(view._selected == view._slots.Artifact1)
	view.free()
	game.state.inventory = Inventory.Items._catalogue.keys()
	options.filter = 0
	options.sort = 2
	view = Inventory.new()
	root.add_child(view)
	view.setup(kit, game, options)
	var last: String = view._bag_buttons.keys()[-1]
	view.free()
	view = Inventory.new()
	root.add_child(view)
	view.setup(kit, game, options, last)
	await process_frame
	await process_frame
	assert(view._selected == view._bag_buttons[last] and view._scroll.scroll_vertical > 0)
	assert(view._scroll.get_global_rect().encloses(view._bag_buttons[last].get_global_rect()))
	assert(Adventure.is_valid(game.state))
	view.free()
	var mage := Adventure.new()
	mage.start("Magicienne", "Sorcerer", "Standard", "RingOfVigor", {})
	mage.state.inventory = ["CharmOfFocus", "Heartstone"]
	view = Inventory.new()
	root.add_child(view)
	view.setup(kit, mage, {})
	assert(not view._slots.has("SideWeapon") and view._slots.has("Artifact3") and view._slots.size() == 6)
	view._show_comparison("Heartstone")
	var comparison_titles: Array = view._comparison.find_children("*", "Label", true, false).map(func(label): return label.text)
	assert(comparison_titles.any(func(text): return text.begins_with("Artefact III")))
	assert(view._comparison.find_children("*", "Control", true, false).all(
		func(control): return control.position.x + control.size.x <= view._comparison.size.x))
	view._bag_buttons.CharmOfFocus.pressed.emit()
	var equip_third: Array = view._details.find_children("*", "Button", true, false).filter(
		func(button): return button.text == "Équiper  ·  Artefact III")
	assert(equip_third.size() == 1 and equip_third[0].position.x + equip_third[0].size.x <= view._details.size.x)
	equip_third[0].pressed.emit()
	assert(mage.state.equipment.Artifact3 == "CharmOfFocus")
	assert(is_equal_approx(mage.stats().accuracy, mage.state.hero.accuracy + 0.05))
	assert(Adventure.is_valid(mage.state))
	view.free()
	var store := Store.new("res://.godot/test-inventory-gold-" + Crypto.new().generate_random_bytes(8).hex_encode())
	store.load_settings()
	var trader := Adventure.new()
	trader.start("Marchand", "Warrior", "Standard", "RingOfVigor", {"GlobalHeroTurnChance": 1.0})
	trader.state.inventory = ["AncientCoin", "AncientCoin"]
	assert(store.save(trader.state))
	view = Inventory.new()
	root.add_child(view)
	var sell := func(index: int): return store.sell(trader.state, index)
	view.setup(kit, trader, {"filter": 0}, "AncientCoin", {"balance": store.gold, "sell": sell})
	assert(view._details.find_children("*", "Button", true, false).all(func(button): return not button.text.begins_with("Vendre")))
	trader.state.enemies.clear()
	trader.state.phase = "cleared"
	assert(store.save(trader.state))
	view._refresh("", "AncientCoin")
	var sale_buttons: Array = view._details.find_children("*", "Button", true, false).filter(func(button): return button.text.begins_with("Vendre"))
	assert(sale_buttons.size() == 1)
	sale_buttons[0].pressed.emit()
	assert(trader.state.inventory == ["AncientCoin"] and store.gold() == Inventory.Items.item("AncientCoin").value)
	assert(not view._notice_error and view._notice.contains("vendu"))
	view._slots.Artifact1.pressed.emit()
	assert(view._details.find_children("*", "Button", true, false).all(func(button): return not button.text.begins_with("Vendre")))
	print("OK — tri, filtres, comparaison, échanges et glisser-déposer")
	quit(0)


func _drag(source: Vector2, target: Vector2) -> void:
	_begin_drag(source, target)
	_release_drag(target)


func _begin_drag(source: Vector2, target: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.position = source
	press.button_index = MOUSE_BUTTON_LEFT
	press.button_mask = MOUSE_BUTTON_MASK_LEFT
	press.pressed = true
	root.push_input(press, true)
	for step in [0.5, 1.0]:
		var move := InputEventMouseMotion.new()
		move.position = source.lerp(target, step)
		move.relative = (target - source) * 0.5
		move.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(move, true)


func _release_drag(target: Vector2) -> void:
	var release := InputEventMouseButton.new()
	release.position = target
	release.button_index = MOUSE_BUTTON_LEFT
	root.push_input(release, true)
