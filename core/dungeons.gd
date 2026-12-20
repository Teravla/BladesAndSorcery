extends RefCounted

const Loader = preload("res://models/v3_loader.gd")
const LanguageLoader = preload("res://models/loader.gd")
const PATH := "res://models/dungeons.xml"
const LANGUAGE_PATH := "res://language/en/dungeons"
const CONDITION_LANGUAGE_PATH := "res://language/en/dungeon_conditions.xml"
const ENEMIES := ["ASSASSIN", "GOBLIN", "LICH", "SLIME", "SUCCUBUS", "WOLF"]
const IDS := ["D01", "D02", "D03", "D04", "D05", "D06", "D07", "D08", "D09", "D10", "H01"]
const CONDITION_TYPES := [
	"dungeonCompleted", "completedDungeons", "enemyKills", "resourceCollected", "crafted",
	"treasureGold", "flawlessExpeditions", "unlockedHeroes", "distinctArtifacts", "bossKills",
	"equipmentLevel", "bossDefeatedAllAlive",
]


static func load_catalog() -> Dictionary:
	var root := Loader.read_document(PATH)
	if root.is_empty() or root.tag != "Dungeons":
		push_error("Catalogue des donjons illisible.")
		return {}
	var translations := LanguageLoader.load_directory(LANGUAGE_PATH)
	var condition_language: Variant = LanguageLoader.load_xml(CONDITION_LANGUAGE_PATH)
	if not condition_language is Dictionary or not _has_texts(condition_language,
			["available", "any_joiner", "all_joiner"]):
		push_error("Textes des conditions de donjon illisibles.")
		return {}
	var result := {}
	var transports := {}
	for node in Loader.children(root, "Dungeon"):
		var attributes: Dictionary = node.attributes
		var id: String = str(attributes.get("id", ""))
		var transport: String = str(attributes.get("transportId", ""))
		var enemies := Loader.children(node, "Enemies")
		var bosses := Loader.children(node, "Boss")
		var mechanics := Loader.children(node, "Mechanic")
		var conditions := Loader.children(node, "UnlockConditions")
		var texts: Variant = translations.get(id)
		var expected_transport: String = "hell" if id == "H01" else "dungeon_" + id.trim_prefix("D")
		if id not in IDS or transport != expected_transport or result.has(id) or transports.has(transport) \
				or enemies.size() != 1 or bosses.size() != 1 or mechanics.size() != 1 \
				or conditions.size() != 1:
			push_error("Donjon invalide ou dupliqué : %s." % id)
			return {}
		if not texts is Dictionary or not _has_texts(texts,
				["name", "environment", "boss_name", "mechanic_name", "description"]):
			push_error("Textes manquants ou invalides pour le donjon %s." % id)
			return {}
		if not _valid_conditions(conditions[0], texts):
			push_error("Conditions ou textes associés invalides pour le donjon %s." % id)
			return {}
		var pool: Array = []
		for enemy in Loader.children(enemies[0], "Enemy"):
			var enemy_id: String = str(enemy.attributes.get("ref", ""))
			if enemy_id not in ENEMIES or enemy_id in pool:
				push_error("Ennemi invalide dans le donjon %s." % id)
				return {}
			pool.append(enemy_id)
		if pool.is_empty() or (id != "H01" and (attributes.get("world") != "I" \
				or not attributes.get("rooms") is int or attributes.rooms <= 0 \
				or not attributes.get("difficulty") is int or attributes.difficulty < 1 or attributes.difficulty > 10)) \
				or (id == "H01" and (attributes.get("world") != "II" \
				or attributes.get("rooms") != "infinite" or attributes.get("difficulty") != "infinite")) \
				or (id != "D01" and conditions[0].children.is_empty()):
			push_error("Nombre de salles ou liste d'ennemis invalide pour %s." % id)
			return {}
		var boss: Dictionary = bosses[0].duplicate(true)
		var mechanic: Dictionary = mechanics[0].duplicate(true)
		boss.attributes["name"] = texts.boss_name
		mechanic.attributes["name"] = texts.mechanic_name
		mechanic.attributes["description"] = texts.description
		result[id] = {
			"id": id, "transport": transport, "name": texts.name,
			"world": attributes.world, "environment": texts.environment,
			"rooms": attributes.rooms, "difficulty": attributes.difficulty,
			"enemies": pool, "conditions": conditions[0], "boss": boss,
			"mechanic": mechanic, "texts": texts, "condition_language": condition_language,
		}
		transports[transport] = true
	if result.size() != 11 or not result.has("D01") or not result.D01.conditions.children.is_empty():
		push_error("Catalogue des donjons incomplet ou premier donjon verrouillé.")
		return {}
	return result


static func _has_texts(texts: Dictionary, keys: Array) -> bool:
	for key in keys:
		if not texts.get(key) is String or texts[key].strip_edges().is_empty():
			return false
	return true


static func _valid_conditions(node: Dictionary, texts: Dictionary) -> bool:
	for child in node.children:
		if child.tag in ["All", "Any"]:
			if child.children.is_empty() or not _valid_conditions(child, texts):
				return false
		elif child.tag == "Condition":
			var attributes: Dictionary = child.attributes
			var kind: String = str(attributes.get("type", ""))
			var target: String = str(attributes.get("target", ""))
			var needs_target := kind in ["dungeonCompleted", "enemyKills", "resourceCollected",
				"crafted", "equipmentLevel", "bossDefeatedAllAlive"]
			if kind not in CONDITION_TYPES or not attributes.get("minimum") is int \
					or attributes.minimum <= 0 or not attributes.get("labelKey") is String \
					or not _has_texts(texts, [attributes.labelKey]) \
					or needs_target != not target.is_empty() \
					or (kind == "dungeonCompleted" and (target not in IDS or target == "H01")) \
					or (kind == "enemyKills" and target not in ENEMIES) \
					or (kind == "crafted" and target not in ["weapon", "armor"]) \
					or (kind == "equipmentLevel" and target not in ["weapon", "armor", "any"]):
				return false
		else:
			return false
	return true


static func is_unlocked(dungeon: Dictionary, progress: Dictionary) -> bool:
	return _group_met(dungeon.conditions, progress)


static func _group_met(group: Dictionary, progress: Dictionary) -> bool:
	for node in group.children:
		var met := false
		if node.tag == "Any":
			for alternative in node.children:
				if _node_met(alternative, progress):
					met = true
					break
		else:
			met = _node_met(node, progress)
		if not met:
			return false
	return true


static func _node_met(node: Dictionary, progress: Dictionary) -> bool:
	if node.tag in ["All", "Any"]:
		if node.tag == "All":
			return _group_met(node, progress)
		for child in node.children:
			if _node_met(child, progress):
				return true
		return false
	var condition: Dictionary = node.attributes
	var kind: String = condition.type
	var target: String = str(condition.get("target", ""))
	var value := 0
	match kind:
		"dungeonCompleted":
			value = int(progress.get("completed", {}).get(target, false))
		"completedDungeons":
			value = progress.get("completed", {}).size()
		"enemyKills":
			value = int(progress.get("kills", {}).get(target, 0))
		"resourceCollected":
			value = int(progress.get("resources", {}).get(target, 0))
		"crafted":
			value = int(progress.get("crafted", {}).get(target, 0))
		"equipmentLevel":
			var levels: Dictionary = progress.get("equipmentLevels", {})
			value = maxi(maxi(int(levels.get("weapon", 0)), int(levels.get("armor", 0))), \
				maxi(int(levels.get("apparel", 0)), int(levels.get("artifact", 0)))) \
				if target == "any" else int(levels.get(target, 0))
		"bossDefeatedAllAlive":
			value = int(progress.get("flawlessBosses", {}).get(target, 0))
		_:
			value = int(progress.get(kind, 0))
	return value >= int(condition.minimum)


static func describe_conditions(dungeon: Dictionary) -> String:
	var descriptions: Array[String] = []
	for node in dungeon.conditions.children:
		descriptions.append(_describe(node, dungeon.texts, dungeon.condition_language))
	return dungeon.condition_language.available if descriptions.is_empty() else "\n".join(descriptions)


static func _describe(node: Dictionary, texts: Dictionary, condition_language: Dictionary) -> String:
	if node.tag == "Condition":
		var template: String = texts[node.attributes.labelKey]
		return template.format({"minimum": node.attributes.minimum, "target": node.attributes.get("target", "")})
	var descriptions: Array[String] = []
	for child in node.children:
		descriptions.append(_describe(child, texts, condition_language))
	var joiner: String = condition_language.any_joiner if node.tag == "Any" else condition_language.all_joiner
	return "(" + joiner.join(descriptions) + ")"


static func by_transport(catalog: Dictionary, transport: String) -> Dictionary:
	for dungeon in catalog.values():
		if dungeon.transport == transport:
			return dungeon
	return {}
