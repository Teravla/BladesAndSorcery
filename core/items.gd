extends RefCounted
## Les sauvegardes ne stockent que les identifiants du catalogue. Chaque
## occurrence d'un identifiant dans le sac représente un exemplaire.

const SLOTS := {
	"MainWeapon": "Arme principale",
	"SideWeapon": "Arme secondaire",
	"Armor": "Armure",
	"Apparel": "Tenue",
	"Artifact1": "Artefact I",
	"Artifact2": "Artefact II",
	"Artifact3": "Artefact III",
}
const COMPATIBLE := {
	"Weapon": ["MainWeapon", "SideWeapon"],
	"Armor": ["Armor"],
	"Apparel": ["Apparel"],
	"Artifact": ["Artifact1", "Artifact2", "Artifact3"],
	"Treasure": [],
}
const STARTING_WEAPONS := {
	"Warrior": "CrackedClub", "Rogue": "RustyDagger", "Sorcerer": "ApprenticeStaff",
	"Alchemist": "ApprenticeStaff", "Archer": "HunterBow", "Necromancer": "ApprenticeStaff",
}
const TYPES := {
	"Weapon": "Arme", "Armor": "Armure", "Apparel": "Tenue",
	"Artifact": "Artefact", "Treasure": "Trésor",
}
const DAMAGE := {
	"Standard": "neutres", "Blunt": "contondants", "Cut": "tranchants",
	"Magical": "magiques", "Toxic": "toxiques", "Dark": "obscurs",
	"Light": "lumineux", "Elemental": "élémentaires",
}
const FLAT_STATS := ["max_hp", "damage_min", "damage_max", "soak", "regen_value"]
const Skills = preload("res://core/skills.gd")
const STAT_SYMBOLS := {
	"max_hp": "+", "regen_value": "↗", "regen_chance": "↗", "life_drain": "◊",
	"damage_min": "×", "damage_max": "×", "damage": "×", "accuracy": "○",
	"crit_chance": "☀", "stun": "!", "agility": "↔", "speed": "↑",
	"dodge": "↙", "soak": "□", "resistance": "●",
}
const LABELS := {
	"max_hp": "PV max", "damage_min": "dégâts min.", "damage_max": "dégâts max.",
	"soak": "absorption", "regen_value": "PV régénérés", "regen_chance": "régénération",
	"life_drain": "vol de vie", "accuracy": "précision", "dodge": "esquive",
	"speed": "vitesse", "stun": "étourdissement", "agility": "agilité", "crit_chance": "critique",
}

static var _catalogue: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/items.json"))


static func has_item(id: String) -> bool:
	if _catalogue.has(id):
		return true
	var parts := id.split("~")
	if parts.size() != 2 or not _catalogue.has(parts[0]) or _catalogue[parts[0]].type != "Weapon":
		return false
	return parts[1] in ["+1", "+2", "+3", "+4", "+5", "-1", "-2", "-3", "-4", "-5"]


static func _base_id(id: String) -> String:
	return id.get_slice("~", 0)


static func variant_percent(id: String) -> int:
	return int(id.get_slice("~", 1)) if has_item(id) and "~" in id else 0


static func class_slots(kind: String) -> Array:
	match kind:
		"Warrior", "Rogue":
			return ["MainWeapon", "SideWeapon", "Armor", "Apparel", "Artifact1", "Artifact2"]
		"Sorcerer", "Alchemist", "Archer", "Necromancer":
			return ["MainWeapon", "Armor", "Apparel", "Artifact1", "Artifact2", "Artifact3"]
	return []


static func slots_for(id: String, kind := "") -> Array:
	if not has_item(id):
		return []
	var slots: Array = COMPATIBLE[_catalogue[_base_id(id)].type]
	if kind.is_empty():
		return slots.duplicate()
	return slots.filter(func(slot): return slot in class_slots(kind))


static func item(id: String) -> Dictionary:
	if not has_item(id):
		return {"name": "Objet inconnu", "slot": "", "description": "", "value": 0, "type": ""}
	var data: Dictionary = _catalogue[_base_id(id)].duplicate(true)
	var percent := variant_percent(id)
	if percent != 0:
		data.name += " · T%d (%+d %%)" % [absi(percent), percent]
		data.variant_percent = percent
		for key in data.get("effects", {}):
			var amount: float = data.effects[key]
			if key in FLAT_STATS and not is_zero_approx(amount):
				var difference := maxi(1, roundi(absf(amount) * absi(percent) / 100.0))
				data.effects[key] = int(amount) + signi(percent) * signi(int(amount)) * difference
			else:
				data.effects[key] = snappedf(amount * (1.0 + percent / 100.0), 0.0001)
		for kind in data.get("modifiers", {}):
			data.modifiers[kind] = snappedf(float(data.modifiers[kind]) * (1.0 + percent / 100.0), 0.0001)
	var slots := slots_for(id)
	data.slot = "" if slots.is_empty() else slots[0]
	data.value = int(data.value)
	data.description = "  ·  ".join(_effects_text(data))
	return data


static func _effects_text(data: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	if data.type == "Treasure":
		lines.append("+%d points à la collecte" % data.value)
	for key in data.get("effects", {}):
		var amount: float = data.effects[key]
		if is_zero_approx(amount):
			continue
		if key in FLAT_STATS:
			lines.append("%s %+d %s" % [STAT_SYMBOLS[key], int(amount), LABELS[key]])
		else:
			lines.append("%s %s %% %s" % [STAT_SYMBOLS[key], percent_text(amount), LABELS[key]])
	for kind in data.get("modifiers", {}):
		lines.append("%s %s %% dégâts %s reçus" % [STAT_SYMBOLS.resistance, percent_text(data.modifiers[kind]), DAMAGE[kind]])
	if lines.is_empty():
		lines.append("Aucun bonus")
	return lines


static func percent_text(value: float) -> String:
	var amount := snappedf(value * 100.0, 0.01)
	return "%+d" % roundi(amount) if is_equal_approx(amount, roundf(amount)) else "%+.2f" % amount


static func tooltip(id: String) -> String:
	var data := item(id)
	if not has_item(id):
		return data.name
	var lines := PackedStringArray([data.name, "%s  ·  Valeur %d" % [TYPES[data.type], data.value]])
	if data.type == "Weapon":
		lines.append("%s En main principale, dégâts %s" % [STAT_SYMBOLS.damage, DAMAGE[data.damage_type]])
	lines.append_array(_effects_text(data))
	return "\n".join(lines)


static func starting_equipment(kind: String, artifact: String) -> Dictionary:
	var gear := {"MainWeapon": STARTING_WEAPONS[kind], "Apparel": "RaggedCloth"}
	if "Artifact1" in slots_for(artifact):
		gear["Artifact1"] = artifact
	return gear


static func roll_loot(rng: RandomNumberGenerator, room := 0, variants := false) -> String:
	# Comme RoomsService, tous les types concrets ont la même probabilité.
	var ids := _catalogue.keys()
	var id: String = ids[rng.randi_range(0, ids.size() - 1)]
	if variants and _catalogue[id].type == "Weapon":
		var tier := 1
		var chance := minf(0.8, 0.1 + maxi(room, 0) * 0.0035)
		while tier < 5 and rng.randf() < chance:
			tier += 1
		var sign := "+" if rng.randi_range(0, 1) == 1 else "-"
		id += "~%s%d" % [sign, tier]
	return id


## Appelé une fois à la victoire. Conserver loot pour l'écran de fin de salle.
static func collect(state: Dictionary) -> void:
	for id in state.loot:
		state.inventory.append(id)
		if item(id).type == "Treasure":
			state.score += int(item(id).value)


static func equip(state: Dictionary, index: int, slot: String = "") -> bool:
	var bag: Array = state.inventory
	var gear: Dictionary = state.equipment
	if index < 0 or index >= bag.size():
		return false
	var id: String = bag[index]
	var slots := slots_for(id, state.hero.kind)
	if slots.is_empty():
		return false
	if slot.is_empty():
		slot = slots[0]
		for candidate in slots:
			if not gear.has(candidate):
				slot = candidate
				break
	if slot not in slots:
		return false
	if gear.has(slot):
		bag[index] = gear[slot]
	else:
		bag.remove_at(index)
	gear[slot] = id
	state.hero.hp = stats(state).hp
	return true


static func unequip(state: Dictionary, slot: String) -> bool:
	if not state.equipment.has(slot):
		return false
	state.inventory.append(state.equipment[slot])
	state.equipment.erase(slot)
	state.hero.hp = stats(state).hp
	return true


static func can_swap(state: Dictionary, source: String, target: String) -> bool:
	var gear: Dictionary = state.equipment
	var kind: String = state.hero.kind
	if source == target or source not in class_slots(kind) or not gear.has(source) \
			or target not in slots_for(gear[source], kind):
		return false
	return not gear.has(target) or source in slots_for(gear[target], kind)


static func swap(state: Dictionary, source: String, target: String) -> bool:
	if not can_swap(state, source, target):
		return false
	var gear: Dictionary = state.equipment
	var id: String = gear[source]
	if gear.has(target):
		gear[source] = gear[target]
	else:
		gear.erase(source)
	gear[target] = id
	state.hero.hp = stats(state).hp
	return true


## Repartir des valeurs de base évite d'appliquer les bonus plusieurs fois
## après chaque échange ou reprise de la partie.
static func stats(state: Dictionary) -> Dictionary:
	var hero: Dictionary = state.hero.duplicate(true)
	if not state.get("skills", {}).is_empty():
		Skills.apply(hero, state.skills)
	var modifiers: Dictionary = hero.get("modifiers", {})
	var precision := 0.01
	for equipped in state.equipment.values():
		if variant_percent(equipped) != 0:
			precision = 0.0001
			break
	for slot in state.equipment:
		var data := item(state.equipment[slot])
		if slot == "MainWeapon":
			hero.damage_type = data.damage_type
		for key in data.get("effects", {}):
			var total: float = hero.get(key, 0) + data.effects[key]
			hero[key] = int(total) if key in FLAT_STATS else snappedf(total, precision)
		for kind in data.get("modifiers", {}):
			var total: float = modifiers.get(kind, 1.0) + data.modifiers[kind]
			modifiers[kind] = snappedf(total, precision)
	hero.modifiers = modifiers
	hero.max_hp = maxi(1, hero.max_hp)
	hero.damage_min = maxi(0, hero.damage_min)
	hero.damage_max = maxi(hero.damage_min, hero.damage_max)
	hero.hp = clampi(hero.get("hp", hero.max_hp), 0, hero.max_hp)
	return hero


static func is_valid(state: Dictionary) -> bool:
	for key in ["inventory", "loot"]:
		if not state.get(key) is Array:
			return false
		for id in state[key]:
			if not id is String or not has_item(id):
				return false
	if not state.get("equipment") is Dictionary:
		return false
	if not state.get("hero") is Dictionary or class_slots(state.hero.get("kind", "")).is_empty():
		return false
	if state.has("skills") and not Skills.valid_tree(state.hero.kind, state.skills, 200):
		return false
	if state.has("loadout_version"):
		var version: Variant = state.loadout_version
		if not (version is int or version is float) or version != 1:
			return false
	var allowed := class_slots(state.hero.kind) if state.has("loadout_version") else [
		"MainWeapon", "SideWeapon", "Armor", "Apparel", "Artifact1", "Artifact2"]
	for slot in state.equipment:
		var id: Variant = state.equipment[slot]
		if not id is String or slot not in allowed or slot not in slots_for(id):
			return false
	return true
