extends RefCounted
## Les sauvegardes ne stockent que les identifiants du catalogue. Chaque
## occurrence d'un identifiant dans le sac représente un exemplaire.

const ModelLoader = preload("res://models/loader.gd")
const Actors = preload("res://core/actors.gd")
static var _catalogue: Dictionary = ModelLoader.load_items("res://models/items.xml")
static var _localized_items: Dictionary = ModelLoader.load_directory("res://language/en/items")
static var COMPATIBLE: Dictionary = ModelLoader.load_xml("res://models/slot_compatibility.xml")
static var SLOTS: Dictionary = _language_names("slots")
static var TYPES: Dictionary = _language_names("item_types")
static var DAMAGE: Dictionary = _language_names("damage_types")
static var LABELS: Dictionary = _language_names("stats")
static var FLAT_STATS: Array = ModelLoader.load_xml("res://models/flat_stats.xml").keys()


static func _language_names(category: String) -> Dictionary:
	var entries := ModelLoader.load_directory("res://language/en/" + category)
	var names := {}
	for id in entries:
		names[id] = entries[id].get("name", id)
	return names


static func has_item(id: String) -> bool:
	return _catalogue.has(id)


static func class_slots(kind: String) -> Array:
	return Actors.HEROES.get(kind, {}).get("slots", []).duplicate()


static func slots_for(id: String, kind := "") -> Array:
	if not has_item(id):
		return []
	var slots: Array = COMPATIBLE[_catalogue[id].type]
	if kind.is_empty():
		return slots.duplicate()
	return slots.filter(func(slot): return slot in class_slots(kind))


static func item(id: String) -> Dictionary:
	if not has_item(id):
		return {"name": "Objet inconnu", "slot": "", "description": "", "value": 0, "type": ""}
	var data: Dictionary = _catalogue[id].duplicate(true)
	data.merge(_localized_items.get(id, {}), true)
	var slots := slots_for(id)
	data.slot = "" if slots.is_empty() else slots[0]
	data.value = int(data.value)
	data.description = "  ·  ".join(_effects_text(data))
	return data


static func _effects_text(data: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	if data.type == "Treasure":
		lines.append("+%d points when collected" % data.value)
	for key in data.get("effects", {}):
		var amount: float = data.effects[key]
		if is_zero_approx(amount):
			continue
		if key in FLAT_STATS:
			lines.append("%+d %s" % [int(amount), LABELS[key]])
		else:
			lines.append("%+d %% %s" % [roundi(amount * 100), LABELS[key]])
	for kind in data.get("modifiers", {}):
		var amount := roundi(data.modifiers[kind] * 100)
		lines.append("%+d %% dégâts %s reçus" % [amount, DAMAGE[kind]])
	if lines.is_empty():
		lines.append("No bonus")
	return lines


static func tooltip(id: String) -> String:
	var data := item(id)
	if not has_item(id):
		return data.name
	var lines := PackedStringArray([data.name, "%s  ·  Value %d" % [TYPES[data.type], data.value]])
	if data.type == "Weapon":
		lines.append("Main hand damage: %s" % DAMAGE[data.damage_type])
	lines.append_array(_effects_text(data))
	return "\n".join(lines)


static func starting_equipment(kind: String, artifact: String) -> Dictionary:
	var hero: Dictionary = Actors.HEROES[kind]
	var gear := {"MainWeapon": hero.starting_weapon, "Apparel": hero.starting_apparel}
	if "Artifact1" in slots_for(artifact):
		gear["Artifact1"] = artifact
	return gear


static func roll_loot(rng: RandomNumberGenerator) -> String:
	# Comme RoomsService, tous les types concrets ont la même probabilité.
	var ids := _catalogue.keys()
	return ids[rng.randi_range(0, ids.size() - 1)]


## Appelé une fois à la victoire. Conserver loot pour l'écran de fin de salle.
static func collect(state: Dictionary) -> void:
	for id in state.loot:
		state.inventory.append(id)
		if _catalogue[id].type == "Treasure":
			state.score += int(_catalogue[id].value)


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
	var modifiers: Dictionary = hero.get("modifiers", {})
	for slot in state.equipment:
		var data: Dictionary = _catalogue[state.equipment[slot]]
		if slot == "MainWeapon":
			hero.damage_type = data.damage_type
		for key in data.get("effects", {}):
			var total: float = hero.get(key, 0) + data.effects[key]
			hero[key] = int(total) if key in FLAT_STATS else snappedf(total, 0.01)
		for kind in data.get("modifiers", {}):
			var total: float = modifiers.get(kind, 1.0) + data.modifiers[kind]
			modifiers[kind] = snappedf(total, 0.01)
	hero.modifiers = modifiers
	hero.max_hp = maxi(1, hero.max_hp)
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
