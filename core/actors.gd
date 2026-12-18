extends RefCounted
## Valeurs initiales des personnages de BladesAndSorceryVII.Common.
## Les multiplicateurs représentent les dégâts reçus (0,7 = résistance de 30 %).

const ModelLoader = preload("res://models/loader.gd")
static var HEROES: Dictionary = ModelLoader.load_directory("res://models/heroes")
static var ENEMIES: Dictionary = ModelLoader.load_directory("res://models/enemies")
static var ENEMY_DEFAULTS: Dictionary = ModelLoader.load_xml("res://models/enemy_defaults.xml")
static var TIERS: Dictionary = ModelLoader.load_directory("res://models/tiers")
static var DAMAGE_TYPES: Array = ModelLoader.load_directory("res://models/damage_types").keys()
static var _actor_rules: Dictionary = ModelLoader.load_xml("res://models/actor_rules.xml")
static var INTEGER_STATS: Array = _actor_rules.integer_stats
static var RATES: Array = _actor_rules.rates
static var personalities: Dictionary = ModelLoader.load_directory("res://models/personalities")
static var ENEMY_LANGUAGE: Dictionary = ModelLoader.load_directory("res://language/en/enemies")
static var ENEMY_LABELS: Dictionary = _enemy_labels()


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
	actor.modifiers.merge({"Dark": 1.8, "Toxic": 1.4})
	_apply_personality(actor, personality)
	_apply_settings(actor, "GlobalHero", settings)
	return actor


static func tier_for_room(roll: float, room: int, settings: Dictionary, gradual := true) -> String:
	var depth := mini(room, settings.get("DangerLimit", 200)) if settings.get("EnableRoomScaling", true) and gradual else 0
	var weak := maxf(0.0, 0.3 - depth * 0.003)
	var strong := minf(0.8, 0.2 + depth * 0.0045)
	return "Weak" if roll < weak else ("Strong" if roll >= 1.0 - strong else "Standard")


static func enemy(kind: String, tier: String, room: int, settings: Dictionary, rng: RandomNumberGenerator,
		gradual := false) -> Dictionary:
	var actor: Dictionary = ENEMIES[kind].duplicate(true)
	actor.merge(ENEMY_DEFAULTS)
	actor.kind = kind
	actor.tier = tier
	actor.name = _enemy_name(kind, rng)
	actor.modifiers.merge({"Light": 1.8, "Elemental": 1.4})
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


static func _enemy_name(kind: String, rng: RandomNumberGenerator) -> String:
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
	var effect: Dictionary = personalities[personality].stats
	actor.max_hp = int((actor.max_hp + int(effect.baseHP)) * (1.0 + float(effect.hpMultiplier)))
	actor.regen_value += int(effect.regenHPValue)
	actor.soak += int(effect.soak)
	for key in ["damage_min", "damage_max"]:
		var base: int = actor[key] + int(effect[key.to_camel_case()])
		actor[key] = int(base * (1.0 + float(effect.damageMultiplier)))
	for key in RATES:
		actor[key] += float(effect.get(key.to_camel_case(), 0.0))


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
