extends RefCounted
## Une action va jusqu'au prochain choix du joueur. Aucun minuteur ni nœud
## graphique ne participe aux calculs, y compris pendant une reprise de partie.

const Actors = preload("res://core/actors.gd")
const Items = preload("res://core/items.gd")
const Skills = preload("res://core/skills.gd")
const ESCAPE_COST := 3
const MAX_CHAIN := 3
const ROOMS := {
	"DungeonClassic": "Les murs de pierre froide suintent d’humidité, éclairés par des torches vacillantes.",
	"MossyCave": "L’air humide et lourd transporte une odeur de mousse et de moisissure.",
	"ForgottenForge": "De vieilles enclumes rouillées et des outils brisés jonchent le sol.",
	"FallenChapel": "Des vitraux brisés laissent passer une lumière colorée et sinistre.",
	"SacrificeRoom": "Des symboles occultes et des traces de sang séché recouvrent le sol.",
	"FrozenCrypt": "Une fine couche de glace recouvre chaque surface, dans un froid mordant.",
	"MagmaCore": "Le sol vibre et la chaleur des fissures incandescentes fait trembler l’air.",
}

var state: Dictionary = {}
var settings: Dictionary = {}
var rng := RandomNumberGenerator.new()
## Résolutions visuelles de la dernière action. L'indice est celui de
## l'ennemi au début de l'action, même si sa mort a modifié la liste.
var events: Array = []


func preview(kind: String, personality: String, artifact: String, options: Dictionary, skills: Dictionary = {}) -> Dictionary:
	var result := Items.stats({
		"hero": Actors.hero("", kind, personality, options),
		"equipment": Items.starting_equipment(kind, artifact),
		"skills": skills,
	})
	result.hp = result.max_hp
	return result


func start(hero_name: String, kind: String, personality: String, artifact: String, options: Dictionary,
		creative := false, economy_enabled := true, skills: Dictionary = {}) -> void:
	events.clear()
	settings = options
	state = {
		"hero": Actors.hero(hero_name.strip_edges(), kind, personality, settings),
		"equipment": Items.starting_equipment(kind, artifact),
		"loadout_version": 1,
		"inventory": [], "score": 0, "kills": 0, "log": [], "turn": 0, "creative": creative,
		"gold_earned": 0, "gold_loot": 0, "economy_disabled": not economy_enabled,
		"starting_artifact": artifact,
		"gradual_difficulty": true,
		"weapon_variants": true,
		"skills": skills.duplicate(true), "special_used": false,
		"potion_used": false, "corpse": {}, "ally": {},
		"dungeon": _dungeon_name(), "room": 0, "max_rooms": clampi(settings.get("MaxRooms", 200), 1, 200),
	}
	state.hero.hp = stats().max_hp
	_enter_room()


func restore(data: Dictionary, options: Dictionary) -> bool:
	if not is_valid(data):
		return false
	events.clear()
	settings = options
	state = data.duplicate(true)
	if not state.has("loadout_version"):
		if "SideWeapon" not in Items.class_slots(state.hero.kind) and state.equipment.has("SideWeapon"):
			state.inventory.append(state.equipment.SideWeapon)
			state.equipment.erase("SideWeapon")
			state.hero.hp = mini(int(state.hero.hp), Items.stats(state).max_hp)
			_record("Ancienne arme secondaire transférée dans le sac.")
		state.loadout_version = 1
	if not state.has("potion_used"):
		state.potion_used = false
	if not state.has("special_used"):
		state.special_used = false
	if not state.has("corpse"):
		state.corpse = {}
	if not state.has("ally"):
		state.ally = {}
	for key in ["gold_earned", "gold_loot"]:
		state[key] = int(state.get(key, 0))
	# Les nombres JSON sont relus en flottants, même pour les entiers.
	for key in ["room", "max_rooms", "turn", "score", "kills", "chain"]:
		state[key] = int(state[key])
	for actor in state.enemies + [state.hero]:
		for key in Actors.INTEGER_STATS + ["hp"]:
			if actor.has(key):
				actor[key] = int(actor[key])
	for actor in [state.corpse, state.ally]:
		if not actor.is_empty():
			for key in Actors.INTEGER_STATS + ["hp", "turns_left"]:
				if actor.has(key):
					actor[key] = int(actor[key])
	rng.state = int(state.rng_state)
	return true


func stats() -> Dictionary:
	return Items.stats(state)


func _pick(values: Array) -> String:
	return values[rng.randi_range(0, values.size() - 1)]


func _dungeon_name() -> String:
	var place := _pick(["antre", "crypte", "forteresse", "caverne", "citadelle", "ruine"])
	var masculine := place == "antre"
	var prefix := _pick(
		["L’effroyable", "L’ombreux", "Le maudit", "Le terrifiant", "L’antique"] if masculine else
		["L’effroyable", "L’ombreuse", "La maudite", "La terrifiante", "L’antique"])
	var suffix := _pick(
		["oublié", "endiablé", "sanglant", "perdu", "de cristal", "du néant"] if masculine else
		["oubliée", "endiablée", "sanglante", "perdue", "de cristal", "du néant"])
	var owner := _pick(["de Dracula", "du Roi Déchu", "du Démon Rouge", "du Nécromancien", "des Âmes Perdues"])
	return "%s %s %s %s" % [prefix, place, suffix, owner]


func _enter_room() -> void:
	state.room += 1
	state.phase = "fight"
	state.background = _pick(ROOMS.keys())
	state.description = ROOMS[state.background]
	state.loot = []
	state.gold_loot = 0
	state.enemies = []
	state.chain = 0
	state.potion_used = false
	state.special_used = false
	state.corpse = {}
	state.ally = {}
	var available: Array = settings.get("AllowedEnemyTypes", Actors.ENEMIES.keys())
	if available.is_empty():
		available = Actors.ENEMIES.keys()
	var boss := rng.randf() < 0.1
	var count := 1 if boss else rng.randi_range(1, 3)
	var hero := stats()
	state.hero.initiative = hero.speed * rng.randf_range(1.0, 1.15) + settings.get("GlobalHeroTurnChance", 0.0)
	for i in count:
		var tier := "Boss"
		if not boss:
			var roll := rng.randf()
			tier = Actors.tier_for_room(roll, state.room, settings, state.get("gradual_difficulty", false))
		var enemy := Actors.enemy(_pick(available), tier, state.room, settings, rng, state.get("gradual_difficulty", false))
		enemy.initiative = enemy.speed * rng.randf_range(1.0, 1.15)
		state.enemies.append(enemy)
	state.enemies.sort_custom(func(a, b): return a.initiative > b.initiative)
	var encounter := "Un adversaire." if count == 1 else "%d adversaires." % count
	_record("Salle %d · %s" % [state.room, "Un boss vous attend." if boss else encounter])
	_enemy_turns(hero, state.enemies, true)
	_finish_action(hero)


func attack(index: int) -> void:
	events.clear()
	if state.phase != "fight" or index < 0 or index >= state.enemies.size():
		return
	var roster: Array = state.enemies.duplicate()
	var enemy: Dictionary = roster[index]
	var hero := stats()
	state.turn += 1
	_strike(hero, enemy, true, index)
	if enemy.hp == 0:
		_defeat(enemy, roster, index)
	_ally_turn(roster)
	_end_player_action(hero, roster)


func use_skill(index: int) -> bool:
	events.clear()
	var rank := int(state.get("skills", {}).get("active", 0))
	if state.phase != "fight" or rank <= 0 or state.get("special_used", false):
		return false
	var healer: bool = state.hero.kind == "Alchemist"
	if not healer and (index < 0 or index >= state.enemies.size()):
		return false
	var hero := stats()
	if healer and hero.hp >= hero.max_hp:
		return false
	var roster: Array = state.enemies.duplicate()
	state.turn += 1
	state.special_used = true
	if healer:
		hero.hp += mini(hero.max_hp - hero.hp, ceili(hero.max_hp * (0.15 + 0.1 * rank)))
		events.append({"potion": true, "hero_hp": hero.hp})
		_record("%s utilise un élixir vital." % hero.name)
	else:
		var enemy: Dictionary = roster[index]
		_strike(hero, enemy, true, index, true, Skills.active_power(hero, rank))
		if enemy.hp == 0:
			_defeat(enemy, roster, index)
	_ally_turn(roster)
	_end_player_action(hero, roster)
	return true


func use_potion() -> bool:
	events.clear()
	if state.phase != "fight" or state.hero.kind != "Alchemist" or state.potion_used:
		return false
	var hero := stats()
	if hero.hp >= hero.max_hp:
		return false
	state.turn += 1
	state.potion_used = true
	var healed := mini(hero.max_hp - hero.hp, ceili(hero.max_hp * 0.25))
	hero.hp += healed
	events.append({"potion": true, "hero_hp": hero.hp})
	_record("Potion d’alchimiste : +%d PV." % healed)
	_end_player_action(hero, state.enemies.duplicate())
	return true


func reanimate() -> bool:
	events.clear()
	if state.phase != "fight" or state.hero.kind != "Necromancer" \
			or state.corpse.is_empty() or not state.ally.is_empty():
		return false
	var hero := stats()
	state.turn += 1
	state.ally = state.corpse.duplicate(true)
	state.ally.hp = state.ally.max_hp
	state.ally.stunned = false
	state.ally.turns_left = 3
	state.corpse = {}
	_record("%s rejoint votre équipe pour trois tours." % state.ally.name)
	var roster: Array = state.enemies.duplicate()
	_ally_turn(roster)
	_end_player_action(hero, roster)
	return true


func _defeat(enemy: Dictionary, roster: Array, index: int) -> void:
	var live_index := 0
	for i in index:
		if roster[i] != null:
			live_index += 1
	state.enemies.remove_at(live_index)
	roster[index] = null
	state.kills += 1
	state.score += enemy.score
	if not state.get("creative", false) and not state.get("economy_disabled", false):
		state.gold_loot += int(enemy.score)
	if state.hero.kind == "Necromancer":
		state.corpse = enemy.duplicate(true)
	_record("%s succombe. +%d points." % [enemy.name, enemy.score])
	if rng.randf() < 0.70:
		state.loot.append(Items.roll_loot(rng, state.room, state.get("weapon_variants", false)))


func _ally_turn(roster: Array) -> void:
	if state.ally.is_empty():
		return
	for index in roster.size():
		if roster[index] == null or roster[index].hp <= 0:
			continue
		var ally: Dictionary = state.ally
		var enemy: Dictionary = roster[index]
		if ally.stunned:
			ally.stunned = false
			_record("%s passe son tour." % ally.name)
		else:
			_strike(ally, enemy, true, index)
			events[-1].ally = true
			events[-1].ally_actor = ally.duplicate(true)
			if enemy.hp == 0:
				_defeat(enemy, roster, index)
		ally.turns_left -= 1
		if ally.turns_left == 0:
			_record("%s quitte votre équipe." % ally.name)
			state.ally = {}
		return


func _end_player_action(hero: Dictionary, roster: Array) -> void:
	if state.enemies.is_empty():
		state.phase = "cleared"
		state.ally = {}
		state.corpse = {}
		Items.collect(state)
		_record("Salle sécurisée. Butin récupéré." if state.loot else "Salle sécurisée. Aucun butin.")
		if state.gold_loot > 0:
			state.gold_earned += state.gold_loot
			_record("+%d pièces d’or récupérées." % state.gold_loot)
			state.gold_loot = 0
	elif _extra_turn(hero, true, state.chain):
		state.chain += 1
		_record("Vous rejouez !")
	else:
		state.chain = 0
		_enemy_turns(hero, roster, false)
	_finish_action(hero)


func escape() -> void:
	events.clear()
	if state.phase != "fight" or state.room >= state.max_rooms:
		return
	state.hero.hp = maxi(0, state.hero.hp - ESCAPE_COST)
	_record("Fuite. Vous perdez %d PV et abandonnez le butin." % ESCAPE_COST)
	state.loot.clear()
	state.gold_loot = 0
	if state.hero.hp == 0:
		_finish_action(state.hero)
	else:
		_enter_room()


func next_room() -> void:
	events.clear()
	if state.phase != "cleared":
		return
	if state.room >= state.max_rooms:
		state.phase = "victory"
		_record("Vous avez conquis le donjon !")
	else:
		_enter_room()


func _finish_action(hero: Dictionary) -> void:
	state.hero.hp = hero.hp
	if hero.hp <= 0:
		state.phase = "dead"
		state.ally = {}
		state.corpse = {}
		_record("%s a succombé dans la salle %d." % [hero.name, state.room])
	# Chaîne décimale pour éviter toute perte de précision des 64 bits en JSON.
	state.rng_state = str(rng.state)


func _extra_turn(actor: Dictionary, is_hero: bool, chain: int) -> bool:
	if not settings.get("EnableExtraTurns", true):
		return false
	var side := "Hero" if is_hero else "Enemy"
	var limit := MAX_CHAIN if settings.get("Enable" + side + "ChainAttacks", true) else 1
	var chance: float = actor.agility + settings.get("Global" + side + "ExtraAttackChance", 0.0)
	return chain < limit and rng.randf() < chance


func _enemy_turns(hero: Dictionary, roster: Array, entering: bool) -> void:
	# Tour circulaire par initiative. À l'entrée seuls les plus rapides ont
	# la main. Après le héros viennent les plus lents, puis le tour suivant.
	var before: Array[int] = []
	var after: Array[int] = []
	for index in roster.size():
		if roster[index] == null or roster[index].hp <= 0:
			continue
		if roster[index].initiative > state.hero.initiative:
			before.append(index)
		else:
			after.append(index)
	var order := before if entering else after + before
	# Étourdi, le héros passe un tour. Il reprend ensuite la main, même si
	# une chaîne ennemie inflige de nouveau l'effet pendant le tour sauté.
	for round_index in 2:
		for index in order:
			var enemy: Dictionary = roster[index]
			if enemy.hp <= 0:
				continue
			if enemy.stunned:
				enemy.stunned = false
				_record("%s passe son tour." % enemy.name)
				continue
			for chain in MAX_CHAIN + 1:
				var target := hero
				var target_ally: bool = not state.ally.is_empty() and rng.randf() < 0.5
				if target_ally:
					target = state.ally
				_strike(enemy, target, false, index, round_index == 0)
				if target_ally:
					events[-1].target_ally = true
					if target.hp <= 0:
						_record("%s est vaincu." % target.name)
						state.ally = {}
				elif hero.hp <= 0:
					return
				if not _extra_turn(enemy, false, chain):
					break
		if not hero.stunned or round_index == 1:
			return
		_record("Étourdissement. Vous passez votre tour.")
		hero.stunned = false
		order = after + before


func _strike(attacker: Dictionary, target: Dictionary, is_hero: bool, index: int, can_stun := true, skill_power := 1.0) -> void:
	var initial_hp: int = attacker.hp
	if rng.randf() < attacker.regen_chance:
		attacker.hp = mini(attacker.max_hp, attacker.hp + maxi(attacker.regen_value, 0))
	var hit := rng.randf() < clampf(attacker.accuracy - target.dodge, 0.05, 0.95)
	var critical: bool = hit and rng.randf() < attacker.crit_chance
	var damage := 0
	var stunned := false
	if hit:
		var side := "Hero" if is_hero else "Enemy"
		var power: float = settings.get("Global" + side + "DamageMultiplier", 1.0) * skill_power
		if is_hero and attacker.kind == "Archer":
			power *= 1.2
		if critical:
			power *= settings.get("Global" + side + "CritValue", 1.5)
		var low := maxi(0, attacker.damage_min)
		var roll := rng.randi_range(low, maxi(low, attacker.damage_max))
		var modifier := maxf(0.0, target.modifiers[attacker.damage_type])
		if settings.get("SaveCharacterStatsAfterFightIf" + side + "Attack", true):
			damage = clampi(roundi(roll * power * modifier) - target.soak, 0, target.hp)
		target.hp -= damage
		if damage > 0 and attacker.life_drain > 0:
			attacker.hp = mini(attacker.max_hp, attacker.hp + ceili(damage * attacker.life_drain))
		stunned = can_stun and damage > 0 and target.hp > 0 and rng.randf() < attacker.stun
		if stunned:
			target.stunned = true
	var healed: int = attacker.hp - initial_hp
	events.append({
		"hero": is_hero, "index": index, "hit": hit, "critical": critical, "damage": damage,
		"dead": target.hp == 0, "stunned": stunned, "healed": healed,
		"target_hp": target.hp, "attacker_hp": attacker.hp,
	})
	var line: String = "%s manque sa cible." % attacker.name
	if hit:
		line = "%s → %s  −%d PV." % [attacker.name, target.name, damage]
		if critical:
			line += " Critique !"
		if stunned:
			line += " Étourdissement !"
	if healed > 0:
		line += " +%d PV." % healed
	_record(line)


func _record(line: String) -> void:
	state.log.append(line)
	if state.log.size() > 40:
		state.log.pop_front()


static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value)


static func _integer(value: Variant) -> bool:
	return _number(value) and value == floor(value)


static func _valid_actor(actor: Variant, is_hero: bool) -> bool:
	if not actor is Dictionary or not actor.get("name") is String or actor.name.strip_edges().is_empty():
		return false
	if not actor.get("stunned") is bool or actor.get("personality") not in Actors.personalities:
		return false
	if is_hero:
		if actor.get("kind") not in Actors.HEROES:
			return false
	else:
		if actor.get("kind") not in Actors.ENEMIES or actor.get("tier") not in Actors.TIERS:
			return false
	for key in Actors.INTEGER_STATS + ["hp"]:
		if key == "score" and is_hero and not actor.has(key):
			continue
		if not _integer(actor.get(key)):
			return false
	for key in Actors.RATES + ["initiative"]:
		if not _number(actor.get(key)):
			return false
	if actor.get("damage_type") not in Actors.DAMAGE_TYPES or not actor.get("modifiers") is Dictionary:
		return false
	for kind in Actors.DAMAGE_TYPES:
		if not _number(actor.modifiers.get(kind)):
			return false
	return actor.max_hp > 0 and actor.hp >= 0 and (is_hero or (actor.hp > 0 and actor.hp <= actor.max_hp))


static func is_valid(data: Dictionary) -> bool:
	if data.has("creative") and not data.creative is bool:
		return false
	if data.has("gradual_difficulty") and not data.gradual_difficulty is bool:
		return false
	if data.has("weapon_variants") and not data.weapon_variants is bool:
		return false
	if data.has("special_used") and not data.special_used is bool:
		return false
	if data.has("economy_disabled") and not data.economy_disabled is bool:
		return false
	for key in ["gold_earned", "gold_loot"]:
		if data.has(key) and (not _integer(data[key]) or data[key] < 0):
			return false
	if data.has("starting_artifact") and (not data.starting_artifact is String or \
			(not data.starting_artifact.is_empty() and "Artifact1" not in Items.slots_for(data.starting_artifact))):
		return false
	if data.has("potion_used") and not data.potion_used is bool:
		return false
	for key in ["room", "max_rooms", "turn", "score", "kills", "chain"]:
		if not _integer(data.get(key)) or data[key] < 0:
			return false
	if data.room < 1 or data.room > data.max_rooms or data.max_rooms > 200 or data.chain > MAX_CHAIN:
		return false
	if not data.get("rng_state") is String or not data.rng_state.is_valid_int():
		return false
	if not data.get("dungeon") is String or not data.get("description") is String or data.get("background") not in ROOMS:
		return false
	if not data.get("log") is Array or not data.get("enemies") is Array or data.enemies.size() > 3:
		return false
	for line in data.log:
		if not line is String:
			return false
	if not _valid_actor(data.get("hero"), true) or not Items.is_valid(data):
		return false
	for key in ["corpse", "ally"]:
		var actor: Variant = data.get(key, {})
		if not actor is Dictionary:
			return false
		if not actor.is_empty():
			if data.hero.kind != "Necromancer":
				return false
			var check: Dictionary = actor.duplicate(true)
			if key == "corpse":
				if check.get("hp") != 0:
					return false
				check.hp = 1
			elif not _integer(check.get("turns_left")) or check.turns_left < 1 or check.turns_left > 3:
				return false
			if not _valid_actor(check, false):
				return false
	if data.hero.hp > Items.stats(data).max_hp:
		return false
	for enemy in data.enemies:
		if not _valid_actor(enemy, false):
			return false
	match data.get("phase"):
		"dead":
			return data.hero.hp == 0
		"fight":
			return data.hero.hp > 0 and not data.enemies.is_empty()
		"cleared", "victory":
			return data.hero.hp > 0 and data.enemies.is_empty() and (data.phase == "cleared" or data.room == data.max_rooms)
		_:
			return false
