extends SceneTree

const Loader = preload("res://models/v3_loader.gd")
const Actors = preload("res://core/actors.gd")
const Merchants = preload("res://core/merchant_catalog.gd")


func _initialize() -> void:
	quit(1)
	var catalog := Loader.load_catalog()
	assert(not catalog.is_empty())
	assert(catalog.heroes.size() == 7)
	assert(catalog.enemies.size() == 6)
	var rng := RandomNumberGenerator.new()
	for id in catalog.enemies:
		var kind: String = id.capitalize()
		var name := Actors.enemy_name(kind, rng)
		assert(name.begins_with("La " if id in ["LICH", "SUCCUBUS"] else "Le "))
		assert(" " + Actors.ENEMY_LABELS[kind] + " " in name)
		assert(Actors.ENEMY_LANGUAGE[kind].suffixes.size() == 24)
	assert(catalog.items.size() == 138)
	assert(not catalog.items.has("DoomCoin"))
	assert(catalog.affinities.Blunt.Cut == 1.5)
	assert(catalog.affinities.Cut.Blunt == 0.75)
	assert(catalog.affinities.Standard.is_empty())
	assert(catalog.heroes.HUNTER.stats.Accuracy == 120)
	assert(catalog.enemies.ASSASSIN.stats.Dodge == 30)
	assert(catalog.enemies.LICH.stats.RegenChance == 30)
	assert(catalog.heroes.ALCHEMIST.damage_type == "Toxic")
	var loadout := Merchants.hero_combat_stats(catalog, "WARRIOR",
		{"Weapon": "Longsword", "Armor": "WornChainshirt", "Artifact1": "HeavyRing"})
	assert(loadout.damageType == "Cut" and loadout.stats.DamageMin == 14 and loadout.stats.DamageMax == 22)
	assert(loadout.stats.Stun == 27 and is_equal_approx(loadout.stats.Speed, 4.536))
	assert(is_equal_approx(loadout.modifiers.Cut, 1.2))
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
