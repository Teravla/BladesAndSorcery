extends RefCounted

const Loader = preload("res://models/v3_loader.gd")
const GEAR_TYPES := ["Weapon", "Armor", "Apparel", "Artifact"]
const ARTIFACT_SLOTS := ["Artifact1", "Artifact2", "Artifact3"]
const EQUIPMENT_SLOTS := ["Weapon", "Armor", "Apparel", "Artifact1", "Artifact2", "Artifact3"]
const RESOURCE_VENDORS := {
	"Blacksmith": ["IronIngot", "ObsidianShard", "MithrilIngot", "DragonScale", "SteelIngot", "BronzeIngot"],
	"Merchant": ["SlimeBall", "Cloth", "SilkThread", "WolfPelt", "GoblinTooth", "WolfFang", "Leather", "Timber"],
	"BlackMarket": ["SanctifiedRelic", "SoulFragment", "FrostCrystal", "EmberCrystal", "StormCrystal",
		"ArcaneDust", "VoidCrystal", "AssassinSeal", "PhoenixFeather", "SuccubusHorn", "ShadowSilk", "LichDust"],
}


static func vendor_for(item: Dictionary) -> String:
	var attributes: Dictionary = item.get("attributes", {})
	match attributes.get("vendor"):
		"merchant":
			return "Merchant"
		"blacksmith":
			return "Blacksmith"
		"cagliostro_black_market":
			return "BlackMarket"
	match attributes.get("type"):
		"Weapon", "Armor":
			return "Blacksmith"
		"Apparel", "Artifact":
			return "BlackMarket"
		"Resource":
			for vendor in RESOURCE_VENDORS:
				if attributes.get("id") in RESOURCE_VENDORS[vendor]:
					return vendor
	return ""


static func items_for(catalog: Dictionary, vendor: String) -> Array:
	var items: Array = []
	for item in catalog.get("items", {}).values():
		if vendor_for(item) == vendor:
			items.append(item)
	items.sort_custom(func(a, b): return a.attributes.id < b.attributes.id)
	return items


static func cost(item: Dictionary) -> Dictionary:
	var costs := Loader.children(item, "Cost")
	if costs.size() != 1:
		return {}
	var amount: Variant = costs[0].attributes.get("amount")
	if not amount is int or amount < 0:
		return {}
	var materials := {}
	for material in Loader.children(costs[0], "Material"):
		var id: Variant = material.attributes.get("ref")
		var quantity: Variant = material.attributes.get("quantity")
		if not id is String or id.is_empty() or not quantity is int or quantity <= 0 or materials.has(id):
			return {}
		materials[id] = quantity
	return {"gold": amount, "materials": materials}


static func missing_cost(price: Dictionary, gold: int, inventory: Dictionary) -> String:
	if price.is_empty():
		return "Recette indisponible."
	var missing := PackedStringArray()
	if gold < price.gold:
		missing.append("%d or" % (price.gold - gold))
	for id in price.materials:
		var count: Variant = inventory.get(id, 0)
		if not valid_count(count):
			return "Inventaire invalide."
		if count < price.materials[id]:
			missing.append("%s × %d" % [id, price.materials[id] - int(count)])
	return "" if missing.is_empty() else "Il manque " + ", ".join(missing) + "."


static func valid_count(count: Variant) -> bool:
	return (count is int or count is float) and is_finite(float(count)) \
		and count >= 0 and count <= 9007199254740991 and count == floorf(count)


static func equipped(profile: Dictionary, hero: String) -> Dictionary:
	var slots: Variant = profile.get("equipmentByHero", {}).get(hero, {})
	var inventory: Variant = profile.get("merchant_inventory", {})
	var result := {}
	if slots is Dictionary and inventory is Dictionary:
		for slot in EQUIPMENT_SLOTS:
			var id: Variant = slots.get(slot)
			if id is String and valid_count(inventory.get(id)) and inventory[id] > 0:
				result[slot] = id
	return result


static func hero_combat_stats(catalog: Dictionary, hero: String, slots: Dictionary) -> Dictionary:
	var model: Dictionary = catalog.heroes[hero]
	var result := {"stats": model.stats.duplicate(true), "modifiers": model.modifiers.duplicate(true),
		"damageType": model.damage_type}
	if slots.has("Weapon"):
		for initial in Loader.children(model.model, "StartingEquipment"):
			for entry in Loader.children(initial, "Item"):
				var starter: Dictionary = catalog.items.get(entry.attributes.ref, {})
				if starter.get("attributes", {}).get("type") == "Weapon":
					_apply_item(result, starter, -1)
		if catalog.items.has(slots.Weapon) and catalog.items[slots.Weapon].tag == "Item":
			_apply_item(result, catalog.items[slots.Weapon])
		else:
			push_error("Arme équipée introuvable : " + str(slots.Weapon))
	for slot in EQUIPMENT_SLOTS:
		if slot == "Weapon" or not slots.has(slot):
			continue
		if slot == "Artifact3" and model.model.attributes.equipmentProfile not in ["FLEXIBLE", "SINGLE_WEAPON"]:
			continue
		if catalog.items.has(slots[slot]) and catalog.items[slots[slot]].tag == "Item":
			_apply_item(result, catalog.items[slots[slot]])
		else:
			push_error("Objet équipé introuvable ou retiré : " + str(slots[slot]))
	result.stats.DamageMax = maxi(result.stats.DamageMin, result.stats.DamageMax)
	return result


static func _apply_item(player: Dictionary, item: Dictionary, direction := 1) -> void:
	if item.attributes.type == "Weapon":
		player.damageType = item.attributes.damageType
	for effects in Loader.children(item, "Effects"):
		for effect in effects.children:
			var key: String = effect.tag
			var amount: float = effect.value
			if key == "Speed":
				player.stats.Speed *= pow(1.0 + amount, direction)
			elif key in ["Accuracy", "CritChance", "Dodge", "Stun", "RegenChance", "BaseStunResistance"]:
				player.stats[key] += direction * roundi(amount * 100)
			elif key in ["DamageMin", "DamageMax", "Soak", "MaxHP", "RegenValue"]:
				player.stats[key] += direction * int(amount)
			else:
				player.stats[key] = player.stats.get(key, 0) + direction * amount
	for modifiers in Loader.children(item, "Modifiers"):
		for modifier in modifiers.children:
			var kind: String = modifier.attributes.damageType
			player.modifiers[kind] = maxf(0.01, player.modifiers.get(kind, 1.0) + direction * modifier.attributes.value)


# Les objets fabriqués restent dans l'inventaire, même une fois retirés.
static func crafted_counts(catalog: Dictionary, inventory: Dictionary) -> Dictionary:
	var counts := {"weapon": 0, "armor": 0, "apparel": 0, "artifact": 0}
	for id in inventory:
		if not valid_count(inventory[id]) or inventory[id] < 1:
			continue
		var item: Dictionary = catalog.get("items", {}).get(id, {})
		var kind: String = item.get("attributes", {}).get("type", "")
		if kind in GEAR_TYPES and not cost(item).get("materials", {}).is_empty():
			counts[kind.to_lower()] += 1
	return counts
