extends SceneTree

const Items = preload("res://core/items.gd")
const STATE := {
	"hero": {
		"max_hp": 115, "hp": 115, "damage_type": "Blunt", "damage_min": 12, "damage_max": 16,
		"soak": 3, "stun": 0.25, "modifiers": {"Blunt": 0.7, "Magical": 1.3},
	},
	"equipment": {}, "inventory": [], "loot": [], "score": 0,
}


func _initialize() -> void:
	# Un échec d'assertion avant la fin doit aussi échouer en ligne de commande.
	quit(1)
	var catalogue: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items.json"))
	assert(catalogue.size() == 121)
	for id in catalogue:
		var data := Items.item(id)
		assert(not data.description.is_empty() and data.value > 0)
		assert(Items.tooltip(id).contains(data.name))
		var test := STATE.duplicate(true)
		test.inventory = [id]
		if data.type == "Treasure":
			assert(data.slot.is_empty() and not Items.equip(test, 0))
		else:
			assert(data.slot in Items.slots_for(id))
			for slot in Items.slots_for(id):
				assert(Items.equip(test, 0, slot))
				assert(test.equipment[slot] == id and test.inventory.is_empty())
				assert(Items.is_valid(test))
				assert(Items.unequip(test, slot))
				assert(test.inventory == [id] and test.equipment.is_empty())

	var starters: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/StartingArtifactsConfig.json"))
	for kind in ["Rogue", "Sorcerer", "Warrior"]:
		for artifact in starters:
			var gear := Items.starting_equipment(kind, artifact)
			assert(gear.Artifact1 == artifact and gear.Apparel == "RaggedCloth")
			assert(Items.item(artifact).name == starters[artifact].displayName)
			assert("MainWeapon" in Items.slots_for(gear.MainWeapon))

	var state := STATE.duplicate(true)
	state.equipment = Items.starting_equipment("Warrior", "RingOfVigor")
	var hero := Items.stats(state)
	assert(hero.max_hp == 125 and hero.damage_min == 14 and hero.damage_max == 19)
	assert(is_equal_approx(hero.stun, 0.28))
	state.hero.hp = 125
	assert(Items.unequip(state, "Artifact1") and state.hero.hp == 115)
	assert(Items.equip(state, 0) and state.hero.hp == 115) # Aucun soin par rééquipement.

	state.loot = ["AncientCoin", "AncientCoin", "RustyDagger", "PaddedVest"]
	Items.collect(state)
	assert(state.score == 40 and state.inventory == state.loot)
	assert(not Items.equip(state, -1) and not Items.equip(state, state.inventory.size()))
	assert(not Items.equip(state, 2, "Armor") and not Items.unequip(state, "SideWeapon"))
	assert(Items.equip(state, 2) and state.equipment.SideWeapon == "RustyDagger")
	assert(Items.stats(state).damage_type == "Blunt")
	assert(Items.equip(state, 2) and state.equipment.Armor == "PaddedVest")
	assert(is_equal_approx(Items.stats(state).modifiers.Blunt, 0.60))
	assert(is_equal_approx(state.hero.modifiers.Blunt, 0.70))
	assert(Items.unequip(state, "SideWeapon") and Items.equip(state, 2, "MainWeapon"))
	assert(state.inventory == ["AncientCoin", "AncientCoin", "CrackedClub"])
	assert(Items.stats(state).damage_type == "Cut")
	assert(Items.is_valid(JSON.parse_string(JSON.stringify(state))))
	state.equipment.Apparel = "RustyDagger"
	assert(not Items.is_valid(state))
	state.equipment.erase("Apparel")
	state.inventory.append("Inconnu")
	assert(not Items.is_valid(state))
	state.inventory.pop_back()
	state.loot.append(null)
	assert(not Items.is_valid(state))

	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	for _draw in 200:
		assert(Items.has_item(Items.roll_loot(rng)))
	print("OK — catalogue, butin, équipement et inventaire")
	quit(0)
