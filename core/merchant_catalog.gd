extends RefCounted

const Loader = preload("res://models/v3_loader.gd")
const RESOURCE_VENDORS := {
	"Blacksmith": ["IronIngot", "ObsidianShard", "MithrilIngot", "DragonScale", "SteelIngot", "BronzeIngot"],
	"Merchant": ["SlimeBall", "Cloth", "SilkThread", "WolfPelt", "GoblinTooth", "WolfFang", "Leather", "Timber"],
	"BlackMarket": ["SanctifiedRelic", "SoulFragment", "FrostCrystal", "EmberCrystal", "StormCrystal",
		"ArcaneDust", "VoidCrystal", "AssassinSeal", "PhoenixFeather", "SuccubusHorn", "ShadowSilk", "LichDust"],
}


static func vendor_for(item: Dictionary) -> String:
	var attributes: Dictionary = item.get("attributes", {})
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
