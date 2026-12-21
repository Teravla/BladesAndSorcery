extends RefCounted

const HERO_PATH := "res://models/entities/heroes.xml"
const ENEMY_PATH := "res://models/entities/ennemies.xml"
const DAMAGE_TYPE_PATH := "res://models/damage_types.xml"
const ITEM_PATHS := [
	"res://models/items/apparel.xml",
	"res://models/items/armor.xml",
	"res://models/items/weapon.xml",
	"res://models/items/artifact.xml",
	"res://models/items/treasure.xml",
	"res://models/items/resource.xml",
]
const HERO_CHANCES := ["RegenChance", "Dodge", "Stun", "CritChance", "BaseStunResistance"]
const ENEMY_CHANCES := ["RegenChance", "Accuracy", "Dodge", "Stun", "CritChance", "BaseStunResistance"]
const STATS := [
	"MaxHP", "DamageMin", "DamageMax", "RegenValue", "RegenChance", "Accuracy",
	"Speed", "Soak", "Dodge", "Stun", "CritChance", "BaseStunResistance",
]
const DAMAGE_TYPES := ["Standard", "Magical", "Blunt", "Cut", "Toxic", "Dark", "Light"]
const HERO_ABILITIES := {
	"ADVENTURER": "versatility", "WARRIOR": "bodyguard", "ROGUE": "momentum",
	"HUNTER": "deadeye", "MAGE": "arcane_penetration", "NECROMANCER": "reanimate",
	"ALCHEMIST": "healing_potion",
}
const ENEMY_ABILITIES := {
	"ASSASSIN": "ambush", "GOBLIN": "scrap_shield", "LICH": "death_mark",
	"SLIME": "sticky_residue", "SUCCUBUS": "life_drain", "WOLF": "pack_hunt",
}


static func load_catalog() -> Dictionary:
	var heroes_root := read_document(HERO_PATH)
	var enemies_root := read_document(ENEMY_PATH)
	var damage_root := read_document(DAMAGE_TYPE_PATH)
	if heroes_root.is_empty() or enemies_root.is_empty() or damage_root.is_empty():
		return {}
	var affinities := _damage_affinities(damage_root)
	if affinities.is_empty():
		return {}
	if heroes_root.tag != "Heroes" or enemies_root.tag != "Enemies":
		push_error("Racine XML V3 de héros ou d'ennemis invalide.")
		return {}
	if heroes_root.attributes.get("chanceEncoding") != "percentage_points":
		push_error("Format des probabilités des héros V3 invalide.")
		return {}
	var enemy_rules := children(enemies_root, "CombatRules")
	if enemy_rules.size() != 1 or enemy_rules[0].attributes.get("probabilityEncoding") != "fraction_0_to_1":
		push_error("Format des probabilités des ennemis V3 invalide.")
		return {}
	var heroes := _entities(heroes_root, "Hero", false)
	var enemies := _entities(enemies_root, "Enemy", true)
	if heroes.size() != 7 or enemies.size() != 6:
		push_error("Catalogue V3 incomplet : sept héros et six ennemis sont requis.")
		return {}
	var items := {}
	var item_roots := {}
	for path in ITEM_PATHS:
		var root := read_document(path)
		if root.is_empty():
			return {}
		if root.tag != "Items" or not root.attributes.has("category") \
				or root.attributes.get("chanceEncoding") != "fraction":
			push_error("Catalogue d'objets V3 invalide : %s" % path)
			return {}
		var category: String = root.attributes.category
		if item_roots.has(category):
			push_error("Catégorie d'objets V3 dupliquée : %s" % category)
			return {}
		item_roots[category] = root
		for node in children(root, "Item"):
			var id: Variant = node.attributes.get("id")
			if not id is String or id.is_empty() or items.has(id) \
					or node.attributes.get("type") != category:
				push_error("Objet V3 invalide ou dupliqué dans %s." % path)
				return {}
			items[id] = node
	for node in items.values():
		for cost in children(node, "Cost"):
			for material in children(cost, "Material"):
				var ref: Variant = material.attributes.get("ref")
				if not items.has(ref) or items[ref].attributes.get("type") != "Resource":
					push_error("Ressource de fabrication V3 introuvable : %s" % str(ref))
					return {}
	return {
		"affinities": affinities,
		"heroes": heroes,
		"enemies": enemies,
		"items": items,
		"hero_model": heroes_root,
		"enemy_model": enemies_root,
		"item_models": item_roots,
	}


static func _damage_affinities(root: Dictionary) -> Dictionary:
	if root.tag != "DamageTypes":
		return {}
	var result := {}
	for entry in children(root, "DamageType"):
		var id: Variant = entry.attributes.get("id")
		if not id is String or id.is_empty() or result.has(id):
			return {}
		result[id] = {}
		for effect in children(entry, "Effectiveness"):
			var target: Variant = effect.attributes.get("against")
			var multiplier: Variant = effect.attributes.get("multiplier")
			if not target is String or target.is_empty() or result[id].has(target) \
					or not (multiplier is int or multiplier is float):
				return {}
			var value := float(multiplier)
			if not is_finite(value) or value < 0.01 or value > 10.0 \
					or not is_equal_approx(value * 100.0, float(roundi(value * 100.0))):
				return {}
			result[id][target] = value
	for targets in result.values():
		for target in targets:
			if not result.has(target):
				return {}
	return result


static func read_document(path: String) -> Dictionary:
	var parser := XMLParser.new()
	var error := parser.open(path)
	if error != OK:
		push_error("Impossible d'ouvrir le modèle V3 %s : erreur %d." % [path, error])
		return {}
	error = parser.read()
	while error == OK:
		if parser.get_node_type() == XMLParser.NODE_ELEMENT:
			return _read_element(parser, path)
		error = parser.read()
	push_error("Racine XML introuvable dans %s : erreur %d." % [path, error])
	return {}


static func _read_element(parser: XMLParser, path: String) -> Dictionary:
	var tag := parser.get_node_name()
	var attributes := {}
	for i in parser.get_attribute_count():
		attributes[parser.get_attribute_name(i)] = _scalar(parser.get_attribute_value(i))
	var node := {"tag": tag, "attributes": attributes, "children": [], "value": null}
	if parser.is_empty():
		return node
	var text := ""
	var error := parser.read()
	while error == OK:
		match parser.get_node_type():
			XMLParser.NODE_ELEMENT:
				var child := _read_element(parser, path)
				if child.is_empty():
					return {}
				node.children.append(child)
			XMLParser.NODE_TEXT, XMLParser.NODE_CDATA:
				text += parser.get_node_data()
			XMLParser.NODE_ELEMENT_END:
				if parser.get_node_name() != tag:
					push_error("Fermeture XML inattendue dans %s : %s." % [path, tag])
					return {}
				if not text.strip_edges().is_empty():
					node.value = _scalar(text.strip_edges())
				return node
		error = parser.read()
	push_error("XML incomplet dans %s, élément %s : erreur %d." % [path, tag, error])
	return {}


static func _scalar(text: String) -> Variant:
	if text == "true":
		return true
	if text == "false":
		return false
	if text.is_valid_int():
		return int(text)
	if text.is_valid_float():
		return float(text)
	return text


static func children(node: Dictionary, tag: String) -> Array:
	return node.get("children", []).filter(func(child): return child.tag == tag)


static func _entities(root: Dictionary, tag: String, enemy: bool) -> Dictionary:
	var result := {}
	for node in children(root, tag):
		var id: Variant = node.attributes.get("id")
		var stats_nodes := children(node, "Stats")
		var modifier_nodes := children(node, "Modifiers")
		var ability_nodes := children(node, "Ability")
		if not id is String or id.is_empty() or result.has(id) \
				or stats_nodes.size() != 1 or modifier_nodes.size() != 1 or ability_nodes.size() != 1:
			push_error("Entité V3 invalide ou dupliquée : %s." % str(id))
			return {}
		var stats := {}
		for entry in stats_nodes[0].children:
			if stats.has(entry.tag) or not (entry.value is int or entry.value is float):
				push_error("Statistique V3 invalide pour %s : %s." % [id, entry.tag])
				return {}
			stats[entry.tag] = entry.value
		for field in STATS:
			if not stats.has(field):
				push_error("Statistique V3 manquante pour %s : %s." % [id, field])
				return {}
			if not enemy or field not in ENEMY_CHANCES:
				if not stats[field] is int:
					push_error("Statistique entière V3 invalide pour %s : %s." % [id, field])
					return {}
		if stats.MaxHP <= 0 or stats.DamageMin < 0 or stats.DamageMax < stats.DamageMin \
				or stats.RegenValue < 0 or stats.RegenValue > stats.MaxHP \
				or stats.Speed < 0 or stats.Soak < 0 or stats.Accuracy < 0:
			push_error("Bornes de statistiques V3 invalides pour %s." % id)
			return {}
		if enemy:
			for field in ENEMY_CHANCES:
				var scaled: float = float(stats[field]) * 100.0
				if scaled < 0.0 or scaled > 100.0 or not is_equal_approx(scaled, roundf(scaled)):
					push_error("Probabilité ennemie non entière en points pour %s : %s." % [id, field])
					return {}
				stats[field] = roundi(scaled)
			if not stats.get("Score") is int or stats.Score < 0:
				push_error("Score ennemi V3 invalide pour %s." % id)
				return {}
		else:
			for field in HERO_CHANCES:
				if stats[field] < 0 or stats[field] > 100:
					push_error("Probabilité de héros invalide pour %s : %s." % [id, field])
					return {}
		var modifiers := {}
		for modifier in children(modifier_nodes[0], "Modifier"):
			var kind: Variant = modifier.attributes.get("damageType")
			var value: Variant = modifier.attributes.get("value")
			if not kind is String or kind not in DAMAGE_TYPES or modifiers.has(kind) \
					or not (value is int or value is float) or value <= 0:
				push_error("Modificateur V3 invalide pour %s." % id)
				return {}
			modifiers[kind] = float(value)
		if modifiers.size() != 7:
			push_error("Modificateurs V3 incomplets pour %s." % id)
			return {}
		var abilities := ENEMY_ABILITIES if enemy else HERO_ABILITIES
		if not abilities.has(id) or ability_nodes[0].attributes.get("id") != abilities[id] \
				or ability_nodes[0].children.size() != 1 \
				or node.attributes.get("damageType") not in DAMAGE_TYPES:
			push_error("Capacité ou type de dégâts V3 invalide pour %s." % id)
			return {}
		result[id] = {
			"id": id,
			"damage_type": node.attributes.get("damageType"),
			"stats": stats,
			"modifiers": modifiers,
			"ability": ability_nodes[0],
			"model": node,
		}
	return result
