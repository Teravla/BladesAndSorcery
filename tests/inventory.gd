extends SceneTree

const Inventory = preload("res://ui/inventory.gd")
const Adventure = preload("res://core/adventure.gd")
const Kit = preload("res://ui/kit.gd")

var edits := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var kit := Kit.new()
	kit.configure({})
	var game := Adventure.new()
	game.rng.seed = 123
	game.start("Yvain", "Warrior", "Standard", "RingOfVigor", {})
	game.state.inventory = ["SoulReaverScythe", "Heartstone", "AncientCoin", "AncientCoin"]
	var view := Inventory.new()
	root.add_child(view)
	view.theme = kit.theme
	view.changed.connect(func(): edits += 1)
	view.setup(kit, game)
	# Le conteneur doit avoir disposé les piles avant de simuler la souris.
	await process_frame
	await process_frame
	quit(1)
	assert(view._bag_buttons.size() == 3)
	var source: Vector2 = view._bag_buttons.SoulReaverScythe.get_global_rect().get_center()
	var target: Vector2 = view._slots.SideWeapon.get_global_rect().get_center()
	_drag(source, view._slots.Armor.get_global_rect().get_center())
	assert(edits == 0 and not game.state.equipment.has("Armor"))
	_drag(source, target)
	assert(edits == 1 and game.state.equipment.SideWeapon == "SoulReaverScythe")
	_drag(target, source)
	assert(edits == 2 and not game.state.equipment.has("SideWeapon"))
	view._set_filter(2)
	assert(view._bag_buttons.keys() == ["AncientCoin"])
	view._set_filter(1)
	assert(view._bag_buttons.size() == 2)
	view._bag_buttons.Heartstone.pressed.emit()
	view._details.get_child(-1).pressed.emit()
	assert(edits == 3 and game.state.equipment.Artifact2 == "Heartstone")
	assert(game.stats().max_hp == 155)
	view._details.get_child(-1).pressed.emit()
	assert(edits == 4 and game.stats().max_hp == 125)
	assert(Adventure.is_valid(game.state))
	print("OK — sélection, piles, filtres et glisser-déposer")
	quit(0)


func _drag(source: Vector2, target: Vector2) -> void:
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
	var release := InputEventMouseButton.new()
	release.position = target
	release.button_index = MOUSE_BUTTON_LEFT
	root.push_input(release, true)
