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
