extends RefCounted
## Personnages des aventures locales issus des modèles XML.
## Les multiplicateurs représentent les dégâts reçus (0,7 = résistance de 30 %).

const ModelLoader = preload("res://models/v3_loader.gd")
const Models = preload("res://models/adventure_loader.gd")
static var HEROES: Dictionary = Models.heroes
static var ENEMIES: Dictionary = Models.enemies
static var TIERS: Dictionary = Models.tiers
static var DAMAGE_TYPES: Array = Models.damage_types
const INTEGER_STATS := ["max_hp", "regen_value", "damage_min", "damage_max", "soak", "score"]
const RATES := ["accuracy", "agility", "speed", "dodge", "stun", "regen_chance", "crit_chance", "life_drain"]
static var personalities: Dictionary = Models.traits
static var ENEMY_LANGUAGE: Dictionary = _enemy_language()
static var ENEMY_LABELS: Dictionary = _enemy_labels()


static func portrait(kind: String) -> String:
	return kind


static func _enemy_language() -> Dictionary:
	var root := ModelLoader.read_document("res://models/enemy_names.xml")
	var words := {}
	for section in ModelLoader.children(root, "Common"):
		for group in section.children:
			words[group.tag] = {}
			for gender in group.children:
				words[group.tag][gender.tag] = gender.children.map(func(word): return word.value)
	var result := {}
	for section in ModelLoader.children(root, "EnemiesByGender"):
		for gender in section.children:
			for enemy in gender.children:
				result[enemy.attributes.id] = {
					"label": enemy.attributes.label,
					"prefixes": words.Prefixes[gender.tag],
					"suffixes": words.Suffixes[gender.tag],
				}
	return result


static func _enemy_labels() -> Dictionary:
	var labels := {}
	for kind in ENEMY_LANGUAGE:
		labels[kind] = ENEMY_LANGUAGE[kind].get("label", kind)
	return labels


static func ability(kind: String) -> Dictionary:
	var hero: Dictionary = HEROES.get(kind, {})
	return hero if hero.has("ability") else {}


static func has_ability(kind: String, ability_id: String) -> bool:
	return HEROES.get(kind, {}).get("ability", "") == ability_id


static func hero(hero_name: String, kind: String, personality: String, settings: Dictionary) -> Dictionary:
	var actor: Dictionary = HEROES[kind].duplicate(true)
	actor.name = hero_name
	actor.kind = kind
	_apply_personality(actor, personality)
	_apply_settings(actor, "GlobalHero", settings)
	# Les totaux XML incluent l'arme initiale. Items.stats appliquera la tenue une seule fois.
	if actor.starting_equipment.has("MainWeapon"):
		var starter: Dictionary = Models.items[actor.starting_equipment.MainWeapon]
		for key in starter.effects:
			actor[key] -= starter.effects[key]
		for key in starter.modifiers:
			actor.modifiers[key] -= starter.modifiers[key]
	return actor


static func tier_for_room(roll: float, room: int, settings: Dictionary, gradual := true) -> String:
	var depth := mini(room, settings.get("DangerLimit", 200)) if settings.get("EnableRoomScaling", true) and gradual else 0
	var weak := maxf(0.0, 0.3 - depth * 0.003)
	var strong := minf(0.8, 0.2 + depth * 0.0045)
	return "Weak" if roll < weak else ("Strong" if roll >= 1.0 - strong else "Standard")


static func enemy(kind: String, tier: String, room: int, settings: Dictionary, rng: RandomNumberGenerator,
		gradual := false) -> Dictionary:
	var actor: Dictionary = ENEMIES[kind].duplicate(true)
	actor.kind = kind
	actor.tier = tier
	actor.name = enemy_name(kind, rng)
	_apply_personality(actor, personalities.keys()[rng.randi_range(0, personalities.size() - 1)])
	var factors: Dictionary = TIERS[tier]
	if not gradual:
		actor.max_hp = int(actor.max_hp * factors.hp)
		actor.damage_min = int(actor.damage_min * factors.damage)
		actor.damage_max = int(actor.damage_max * factors.damage)
		actor.score = int(actor.score * factors.score)
	if settings.get("EnableRoomScaling", true):
		var danger := mini(room, settings.get("DangerLimit", 200))
		var early := mini(danger, 10)
		var late := danger - early
		if gradual:
			actor.max_hp += early + floori(late * 1.5)
			actor.score += danger
			actor.regen_value += floori(danger / 20.0)
			actor.soak += mini(6, floori(danger / 5.0))
			for key in ["damage_min", "damage_max"]:
				actor[key] += floori(early * 0.65 + late / 10.0)
			for key in RATES:
				actor[key] = snappedf(actor[key] + minf(0.10, danger * 0.001), 0.001)
		else:
			for key in INTEGER_STATS:
				actor[key] += early
			actor.max_hp += late
			actor.score += late
			actor.damage_min += floori(late / 6.0)
			actor.damage_max += floori(late / 6.0)
			for key in RATES:
				actor[key] = snappedf(actor[key] + 0.01 * early, 0.01)
	if gradual:
		actor.max_hp = int(actor.max_hp * factors.hp)
		actor.damage_min = int(actor.damage_min * factors.damage)
		actor.damage_max = int(actor.damage_max * factors.damage)
		actor.score = int(actor.score * factors.score)
	_apply_settings(actor, "GlobalEnemy", settings)
	return actor


static func enemy_name(kind: String, rng: RandomNumberGenerator) -> String:
	var language: Dictionary = ENEMY_LANGUAGE[kind]
	var prefixes: Array = language.prefixes
	var suffixes: Array = language.suffixes
	return "%s %s %s" % [
		prefixes[rng.randi_range(0, prefixes.size() - 1)], language.label,
		suffixes[rng.randi_range(0, suffixes.size() - 1)]
	]


static func _apply_personality(actor: Dictionary, personality: String) -> void:
	actor.personality = personality
	actor.stunned = false
	actor.life_drain = 0.0
	for damage_type in DAMAGE_TYPES:
		if not actor.modifiers.has(damage_type):
			actor.modifiers[damage_type] = 1.0
	var effect: Dictionary = personalities[personality]
	actor.max_hp = int((actor.max_hp + effect.get("max_hp", 0)) * (1.0 + effect.get("hp_multiplier", 0.0)))
	actor.regen_value += int(effect.get("regen_value", 0))
	actor.soak += int(effect.get("soak", 0))
	for key in ["damage_min", "damage_max"]:
		var base: int = actor[key] + int(effect.get(key, 0))
		actor[key] = int(base * (1.0 + effect.get("damage_multiplier", 0.0)))
	for key in RATES:
		actor[key] += float(effect.get(key, 0.0))


static func _apply_settings(actor: Dictionary, prefix: String, settings: Dictionary) -> void:
	actor.max_hp = maxi(1, roundi(actor.max_hp * settings.get(prefix + "HPModifier", 1.0)))
	actor.hp = actor.max_hp
	actor.regen_value += int(settings.get(prefix + "RegenValueModifier", 0))
	actor.regen_chance += settings.get(prefix + "RegenChanceModifier", 0.0)
	actor.accuracy += settings.get(prefix + "AccuracyModifier", 0.0)
	actor.soak += int(settings.get(prefix + "SoakBonus", 0))
	actor.dodge += settings.get(prefix + "DodgeModifier", 0.0)
	actor.crit_chance += settings.get(prefix + "CritChanceModifier", 0.0)
	for damage_type in DAMAGE_TYPES:
		actor.modifiers[damage_type] -= settings.get("GlobalDamageResistanceModifier", 0.0)
