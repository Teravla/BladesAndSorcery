extends SceneTree

const Items = preload("res://core/items.gd")
const STATE := {
	"hero": {
		"kind": "Warrior", "max_hp": 115, "hp": 115, "damage_type": "Blunt", "damage_min": 12, "damage_max": 16,
		"soak": 3, "stun": 0.25, "modifiers": {"Blunt": 0.7, "Magical": 1.3},
	},
	"equipment": {}, "inventory": [], "loot": [], "score": 0, "loadout_version": 1,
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
		for key in data.get("effects", {}):
			if not is_zero_approx(float(data.effects[key])):
				assert(Items.STAT_SYMBOLS.has(key) and data.description.contains(Items.STAT_SYMBOLS[key]))
		if not data.get("modifiers", {}).is_empty():
			assert(data.description.contains(Items.STAT_SYMBOLS.resistance))
		var test := STATE.duplicate(true)
		test.inventory = [id]
		if data.type == "Treasure":
			assert(data.slot.is_empty() and not Items.equip(test, 0))
		else:
			assert(data.slot in Items.slots_for(id))
			for slot in Items.slots_for(id):
				test.hero.kind = "Sorcerer" if slot == "Artifact3" else "Warrior"
				assert(Items.equip(test, 0, slot))
				assert(test.equipment[slot] == id and test.inventory.is_empty())
				assert(Items.is_valid(test))
				assert(Items.unequip(test, slot))
				assert(test.inventory == [id] and test.equipment.is_empty())

	for id in ["RustyDagger~0", "RustyDagger~+0", "RustyDagger~+6", "RustyDagger~+01", "RingOfVigor~+1", "Missing~-1"]:
		assert(not Items.has_item(id))
	var better := Items.item("RustyDagger~+1")
	var worse := Items.item("RustyDagger~-5")
	assert(better.effects.damage_min == 2 and better.effects.damage_max == 3)
	assert(worse.effects.damage_min == 0 and worse.effects.damage_max == 1)
	assert(is_equal_approx(better.effects.agility, 0.0303))
	assert(better.name.contains("T1 (+1 %)") and Items.tooltip("RustyDagger~+1").contains("+3.03"))
	var variant_state := STATE.duplicate(true)
	variant_state.inventory = ["RustyDagger~+1"]
	assert(Items.equip(variant_state, 0, "MainWeapon") and Items.is_valid(variant_state))
	assert(is_equal_approx(Items.stats(variant_state).agility, 0.0303))
	assert(Items.unequip(variant_state, "MainWeapon") and variant_state.inventory == ["RustyDagger~+1"])
	var counts := []
	for room in [1, 200]:
		var random := RandomNumberGenerator.new()
		random.seed = 111
		var weapons := 0
		var high := 0
		var signs := {}
		for i in 20000:
			var id := Items.roll_loot(random, room, true)
			if Items.item(id).type == "Weapon":
				weapons += 1
				var tier := Items.variant_percent(id)
				signs[signi(tier)] = true
				high += int(absi(tier) >= 4)
		assert(weapons > 1000 and signs.has_all([-1, 1]))
		counts.append(float(high) / weapons)
	assert(counts[0] < 0.01 and counts[1] > 0.2)

	var starters: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/StartingArtifactsConfig.json"))
	for kind in ["Warrior", "Rogue", "Sorcerer", "Alchemist", "Archer", "Necromancer"]:
		var slots := Items.class_slots(kind)
		assert(slots.size() == 6 and ["MainWeapon", "Armor", "Apparel", "Artifact1", "Artifact2"].all(func(slot): return slot in slots))
		assert(("SideWeapon" in slots) == (kind in ["Warrior", "Rogue"]))
		assert(("Artifact3" in slots) == (kind not in ["Warrior", "Rogue"]))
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
	var cursed := STATE.duplicate(true)
	cursed.equipment = {"Artifact1": "DoomCoin", "Artifact2": "DoomCoin"}
	assert(Items.stats(cursed).damage_min == 0 and Items.stats(cursed).damage_max == 86)
	assert(cursed.hero.damage_min == 12)
	cursed.equipment.erase("Artifact2")
	assert(Items.stats(cursed).damage_min == 2)
	cursed.equipment.clear()
	cursed.hero.damage_min = -10
	cursed.hero.damage_max = -5
	assert(Items.stats(cursed).damage_min == 0 and Items.stats(cursed).damage_max == 0)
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
	var inventory: Array = state.inventory.duplicate()
	assert(not Items.swap(state, "MainWeapon", "Armor"))
	assert(not Items.swap(state, "SideWeapon", "MainWeapon"))
	assert(Items.swap(state, "MainWeapon", "SideWeapon"))
	assert(not state.equipment.has("MainWeapon") and state.equipment.SideWeapon == "RustyDagger")
	assert(state.inventory == inventory)
	assert(Items.swap(state, "SideWeapon", "MainWeapon"))
	state.inventory.append("CrackedClub")
	assert(Items.equip(state, state.inventory.size() - 1, "SideWeapon"))
	assert(Items.swap(state, "MainWeapon", "SideWeapon"))
	assert(state.equipment.MainWeapon == "CrackedClub" and state.equipment.SideWeapon == "RustyDagger")
	assert(Items.stats(state).damage_type == "Blunt")
	assert(Items.is_valid(JSON.parse_string(JSON.stringify(state))))
	var mage := STATE.duplicate(true)
	mage.hero.kind = "Sorcerer"
	mage.inventory = ["RustyDagger", "RingOfVigor", "CharmOfFocus", "Heartstone"]
	assert(not Items.equip(mage, 0, "SideWeapon"))
	assert(Items.equip(mage, 1, "Artifact1"))
	assert(Items.equip(mage, 1, "Artifact2"))
	assert(Items.equip(mage, 1, "Artifact3"))
	assert(Items.stats(mage).max_hp == 155 and Items.is_valid(mage))
	assert(Items.swap(mage, "Artifact1", "Artifact3"))
	assert(mage.equipment.Artifact1 == "Heartstone" and Items.stats(mage).max_hp == 155)
	mage.equipment.SideWeapon = "RustyDagger"
	assert(not Items.is_valid(mage))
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
