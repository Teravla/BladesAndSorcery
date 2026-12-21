extends RefCounted
## Adaptation des modèles XML aux unités et identifiants des aventures locales.

const Loader = preload("res://models/v3_loader.gd")

static var heroes := {}
static var enemies := {}
static var traits := {}
static var tiers := {}
static var damage_types := []
static var items := {}
static var loot := []
static var starting_artifacts := []


static func _static_init() -> void:
	var catalog := Loader.load_catalog()
	if catalog.is_empty():
		push_error("Modèles XML de l’aventure indisponibles.")
		return
	damage_types = catalog.affinities.keys()
	for tier in Loader.children(Loader.read_document("res://models/tier.xml"), "Tier"):
		tiers[tier.attributes.id] = tier.attributes
	for trait_node in Loader.children(Loader.read_document("res://models/traits.xml"), "Trait"):
		traits[trait_node.attributes.id] = _effects(trait_node)
	_load_items(catalog)
	for artifact in _local_choices(catalog.item_models.Artifact, "Item"):
		starting_artifacts.append(artifact.attributes.id)
	var profiles := {}
	for group in Loader.children(catalog.hero_model, "EquipmentProfiles"):
		for profile in Loader.children(group, "EquipmentProfile"):
			profiles[profile.attributes.id] = Loader.children(profile, "Slot").map(
				func(slot): return slot.attributes.ref)
	for entry in _local_choices(catalog.hero_model, "Hero"):
		var choice: Dictionary = entry.attributes
		var hero := _actor(catalog.heroes[choice.id], choice.localAgility / 100.0)
		hero.slots = profiles[choice.get("localEquipmentProfile", choice.equipmentProfile)]
		hero.starting_equipment = {"Apparel": catalog.hero_model.attributes.localApparel}
		for group in Loader.children(entry, "StartingEquipment"):
			for gear in Loader.children(group, "Item"):
				# Certaines armes de départ n'ont pas encore de fiche objet.
				if gear.attributes.ref in items and gear.attributes.slot in hero.slots:
					hero.starting_equipment[gear.attributes.slot] = gear.attributes.ref
		heroes[choice.localKind] = hero
	for id in catalog.enemies:
		var enemy: Dictionary = catalog.enemies[id]
		enemies[id.capitalize()] = _actor(enemy, enemy.model.attributes.localAgility)


static func _local_choices(root: Dictionary, tag: String) -> Array:
	var choices := Loader.children(root, tag).filter(func(node): return node.attributes.has("localOrder"))
	choices.sort_custom(func(a, b): return a.attributes.localOrder < b.attributes.localOrder)
	return choices


static func _actor(model: Dictionary, agility: float) -> Dictionary:
	var actor := {"agility": agility, "damage_type": model.damage_type,
		"modifiers": model.modifiers, "ability": model.ability.attributes.id}
	for key in model.stats:
		var value: Variant = model.stats[key]
		if key in Loader.ENEMY_CHANCES:
			# Le chargeur V3 a déjà normalisé les deux camps en points de pourcentage.
			value = float(value) / 100.0
		elif key == "Speed":
			value = float(value) / 10.0
		actor[key.to_snake_case()] = value
	return actor


static func _effects(node: Dictionary) -> Dictionary:
	var effects := {}
	for group in Loader.children(node, "Effects"):
		for effect in group.children:
			effects[effect.tag.to_snake_case()] = effect.value
	return effects


static func _load_items(catalog: Dictionary) -> void:
	var names := {}
	for label in Loader.children(Loader.read_document("res://language/fr/items.xml"), "Item"):
		names[label.attributes.id] = label.attributes.name
	for node in catalog.items.values():
		if node.attributes.type != "Resource":
			loot.append(node.attributes.id)
			_load_item(node, names)
	for node in Loader.children(catalog.item_models.Artifact, "RetiredItem"):
		_load_item(node, names)


static func _load_item(node: Dictionary, names: Dictionary) -> void:
	var attrs: Dictionary = node.attributes
	var modifiers := {}
	for group in Loader.children(node, "Modifiers"):
		for modifier in group.children:
			modifiers[modifier.attributes.damageType] = modifier.attributes.value
	items[attrs.id] = {
		"name": names.get(attrs.id, attrs.id), "type": attrs.type, "value": attrs.value,
		"damage_type": attrs.get("damageType", ""), "effects": _effects(node), "modifiers": modifiers,
	}
