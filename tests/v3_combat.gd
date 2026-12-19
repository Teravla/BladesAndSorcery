extends SceneTree

const Loader = preload("res://models/v3_loader.gd")
const Combat = preload("res://core/combat_v3.gd")


func _initialize() -> void:
	quit(1)
	var catalog := Loader.load_catalog()
	assert(not catalog.is_empty())
	var hunter: Dictionary = catalog.heroes.HUNTER
	var assassin: Dictionary = catalog.enemies.ASSASSIN
	assert(Combat.hit_chance(hunter.stats.Accuracy, assassin.stats.Dodge) == 75)
	assert(Combat.succeeds(74, 75) and not Combat.succeeds(75, 75))
	assert(Combat.hit_chance(hunter.stats.Accuracy, 15) == 100)
	assert(Combat.stun_chance(25, 0, 50) == 0)
	assert(Combat.stun_chance(60, 0, 50) == 10)

	var warrior: Dictionary = catalog.heroes.WARRIOR
	var slime: Dictionary = catalog.enemies.SLIME
	var goblin: Dictionary = catalog.enemies.GOBLIN
	var critical := Combat.damage(12, true, 1.7, 1.0, 1.0, 5, 0)
	assert(critical.after_critical == 21 and critical.damage == 16)
	var resistance := Combat.damage(15, false, 1.7, warrior.modifiers.Blunt, 1.0, warrior.stats.Soak, 0)
	assert(resistance.before_soak == 11 and resistance.damage == 8)
	var weakness := Combat.damage(12, true, 1.7, warrior.modifiers.Magical, 1.0, warrior.stats.Soak, 0)
	assert(weakness.before_soak == 27 and weakness.damage == 24)
	var penetration := Combat.damage(20, false, 1.7, slime.modifiers.Magical, 1.0, slime.stats.Soak, 1)
	assert(penetration.before_soak == 26 and penetration.effective_soak == 5 and penetration.damage == 21)
	var shield := Combat.damage(14, false, 1.7, goblin.modifiers.Standard, 1.0, goblin.stats.Soak + 3, 0)
	assert(shield.damage == 10)
	var blunt := Combat.damage(15, false, 1.7, goblin.modifiers.Blunt, 1.0, goblin.stats.Soak, 0)
	assert(blunt.before_soak == 20 and blunt.damage == 19)
	var deadeye := Combat.damage(13, false, 1.7, assassin.modifiers.Standard, 1.1, assassin.stats.Soak, 0)
	assert(deadeye.damage == 14)
	var floor_result := Combat.damage(8, false, 1.7, 1.0, 1.0, 10, 0)
	assert(floor_result.damage == 0)
	assert(Combat.potion_healing(85, 10, 0.25) == 21)
	assert(Combat.potion_healing(85, 80, 0.25) == 5)
	print("OK — calculs V3 : toucher, critique, résistances, armure et soin")
	quit(0)
