extends RefCounted
## Valeurs initiales des personnages de BladesAndSorceryVII.Common.
## Les multiplicateurs représentent les dégâts reçus (0,7 = résistance de 30 %).

const DAMAGE_TYPES := ["Standard", "Blunt", "Cut", "Magical", "Toxic", "Elemental", "Dark", "Light"]
const HEROES := {
	"Warrior": {
		"max_hp": 115, "regen_value": 8, "damage_type": "Blunt", "damage_min": 12, "damage_max": 16,
		"accuracy": 0.9, "agility": 0.20, "speed": 0.45, "soak": 3, "dodge": 0.05, "stun": 0.25,
		"regen_chance": 0.20, "crit_chance": 0.10, "modifiers": {"Magical": 1.3, "Blunt": 0.7},
	},
	"Rogue": {
		"max_hp": 90, "regen_value": 6, "damage_type": "Cut", "damage_min": 11, "damage_max": 16,
		"accuracy": 1.05, "agility": 0.25, "speed": 0.60, "soak": 1, "dodge": 0.2, "stun": 0.15,
		"regen_chance": 0.20, "crit_chance": 0.10, "modifiers": {"Blunt": 1.3, "Cut": 0.7},
	},
	"Sorcerer": {
		"max_hp": 75, "regen_value": 10, "damage_type": "Magical", "damage_min": 14, "damage_max": 18,
		"accuracy": 0.95, "agility": 0.15, "speed": 0.55, "soak": 0, "dodge": 0.1, "stun": 0.15,
		"regen_chance": 0.35, "crit_chance": 0.10, "modifiers": {"Cut": 1.3, "Magical": 0.7},
	},
	"Alchemist": {
		"max_hp": 95, "regen_value": 7, "damage_type": "Magical", "damage_min": 10, "damage_max": 15,
		"accuracy": 0.90, "agility": 0.15, "speed": 0.45, "soak": 1, "dodge": 0.10, "stun": 0.10,
		"regen_chance": 0.25, "crit_chance": 0.08, "modifiers": {"Toxic": 0.7, "Blunt": 1.2},
	},
	"Archer": {
		"max_hp": 85, "regen_value": 5, "damage_type": "Standard", "damage_min": 12, "damage_max": 17,
		"accuracy": 1.05, "agility": 0.20, "speed": 0.60, "soak": 0, "dodge": 0.15, "stun": 0.08,
		"regen_chance": 0.15, "crit_chance": 0.15, "modifiers": {"Cut": 0.8, "Blunt": 1.3},
	},
	"Necromancer": {
		"max_hp": 80, "regen_value": 6, "damage_type": "Dark", "damage_min": 11, "damage_max": 16,
		"accuracy": 0.90, "agility": 0.15, "speed": 0.45, "soak": 0, "dodge": 0.08, "stun": 0.10,
		"regen_chance": 0.20, "crit_chance": 0.10, "modifiers": {"Dark": 0.7, "Light": 1.4},
	},
}
const HERO_ART := {"Alchemist": "Sorcerer", "Archer": "Rogue", "Necromancer": "Lich"}
const ENEMY_DEFAULTS := {
	"max_hp": 20, "regen_value": 1, "damage_min": 4, "damage_max": 6, "score": 12,
	"accuracy": 0.70, "agility": 0.05, "speed": 0.40, "soak": 0, "dodge": 0.0, "stun": 0.02,
	"regen_chance": 0.05, "crit_chance": 0.05,
}
const ENEMIES := {
	"Assassin": {
		"max_hp": 24, "damage_type": "Cut", "damage_min": 5, "damage_max": 8, "score": 14,
		"accuracy": 0.8, "agility": 0.1, "speed": 0.45, "dodge": 0.1, "crit_chance": 0.1,
		"modifiers": {"Magical": 1.3, "Blunt": 1.1, "Cut": 0.8},
	},
	"Goblin": {
		"damage_type": "Blunt", "soak": 1, "modifiers": {"Magical": 1.3, "Cut": 0.8, "Blunt": 0.8},
	},
	"Lich": {
		"damage_type": "Magical", "regen_value": 5, "regen_chance": 0.30,
		"dodge": -0.1, "soak": -2, "score": 14, "modifiers": {"Magical": 0.7, "Cut": 0.9, "Blunt": 1.4},
	},
	"Slime": {
		"max_hp": 24, "damage_type": "Toxic", "damage_min": 5, "damage_max": 8, "score": 16,
		"regen_value": 3, "accuracy": 0.65, "speed": 0.3, "soak": 2, "dodge": -0.2,
		"modifiers": {"Magical": 1.4, "Cut": 0.8, "Blunt": 0.8},
	},
	"Succubus": {
		"max_hp": 24, "damage_type": "Magical", "damage_min": 5, "damage_max": 8, "score": 18,
		"speed": 0.45, "dodge": 0.2, "stun": 0.1, "modifiers": {"Magical": 0.7, "Cut": 1.2, "Blunt": 1.2},
	},
	"Wolf": {
		"damage_type": "Cut", "speed": 0.45, "accuracy": 0.75, "agility": 0.1,
		"modifiers": {"Magical": 1.3, "Cut": 0.8, "Blunt": 0.8},
	},
}
const ENEMY_LABELS := {
	"Assassin": "assassin", "Goblin": "gobelin", "Lich": "liche",
	"Slime": "slime", "Succubus": "succube", "Wolf": "loup",
}
const TIERS := {
	"Weak": {"hp": 0.6, "damage": 0.7, "score": 0.8},
	"Standard": {"hp": 1.0, "damage": 1.0, "score": 1.0},
	"Strong": {"hp": 1.5, "damage": 1.3, "score": 1.3},
	"Boss": {"hp": 2.0, "damage": 1.8, "score": 1.6},
}
const INTEGER_STATS := ["max_hp", "regen_value", "damage_min", "damage_max", "soak", "score"]
const RATES := [
	"accuracy", "agility", "speed", "dodge", "stun", "regen_chance", "crit_chance", "life_drain"
]
static var personalities: Dictionary = JSON.parse_string(
	FileAccess.get_file_as_string("res://data/CharacterPersonalityConfig.json"))
static var _names: Dictionary = JSON.parse_string(
	FileAccess.get_file_as_string("res://data/EnemiesNames.json"))


static func portrait(kind: String) -> String:
	return HERO_ART.get(kind, kind)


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
	var gender := "Female" if kind in _names.EnemiesByGender.Female else "Male"
	var prefixes: Array = _names.Common.Prefixes[gender]
	var suffixes: Array = _names.Common.Suffixes[gender]
	return "%s %s %s" % [
		prefixes[rng.randi_range(0, prefixes.size() - 1)], ENEMY_LABELS[kind],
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
