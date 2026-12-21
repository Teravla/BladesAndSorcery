extends SceneTree

const Loader = preload("res://models/v3_loader.gd")


func _initialize() -> void:
	quit(1)
	var catalog := Loader.load_catalog()
	assert(not catalog.is_empty())
	assert(catalog.heroes.size() == 7)
	assert(catalog.enemies.size() == 6)
	assert(catalog.items.size() == 138)
	assert(catalog.affinities.Blunt.Cut == 1.5)
	assert(catalog.affinities.Cut.Blunt == 0.75)
	assert(catalog.affinities.Standard.is_empty())
	assert(catalog.heroes.HUNTER.stats.Accuracy == 120)
	assert(catalog.enemies.ASSASSIN.stats.Dodge == 30)
	assert(catalog.enemies.LICH.stats.RegenChance == 30)
	assert(catalog.heroes.ALCHEMIST.damage_type == "Toxic")
	assert(catalog.enemies.LICH.damage_type == "Dark")
	assert(is_equal_approx(catalog.enemies.SLIME.modifiers.Magical, 1.0))
	assert(catalog.heroes.ROGUE.ability.attributes.id == "momentum")
	var momentum: Dictionary = Loader.children(catalog.heroes.ROGUE.ability, "Momentum")[0]
	assert(momentum.attributes.diceCount == 2 and momentum.attributes.dieSides == 6)
	var shield: Dictionary = Loader.children(catalog.enemies.GOBLIN.ability, "ScrapShield")[0]
	assert(shield.attributes.bonusSoak == 3 and shield.attributes.initialCharges == 1)
	var dagger: Dictionary = catalog.items.BalancedDagger
	var cost: Dictionary = Loader.children(dagger, "Cost")[0]
	var material: Dictionary = Loader.children(cost, "Material")[0]
	assert(cost.attributes.amount == 20)
	assert(material.attributes.ref == "IronIngot" and material.attributes.quantity == 1)
	var lens: Dictionary = catalog.items.SoulLens
	var unresolved: Dictionary = Loader.children(lens, "Unresolved")[0]
	assert(unresolved.attributes.field == "CritChance" and unresolved.attributes.status == "incomplete")
	assert(not catalog.items.has("OldSword"))
	assert(not catalog.items.has("BoneWand"))
	assert(not catalog.items.has("CrackedFlask"))
	print("OK — modèles V3 : héros, ennemis et 138 objets")
	quit(0)
