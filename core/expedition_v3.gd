extends RefCounted

const Merchants = preload("res://core/merchant_catalog.gd")
const Loader = preload("res://models/v3_loader.gd")
const Combat = preload("res://core/combat_v3.gd")
const Dungeons = preload("res://core/dungeons.gd")
const Actors = preload("res://core/actors.gd")

const HERO_IDS := [
	"ADVENTURER", "WARRIOR", "ROGUE", "HUNTER", "MAGE", "NECROMANCER", "ALCHEMIST",
]
const DAMAGE_TYPES := ["Standard", "Magical", "Blunt", "Cut", "Toxic", "Dark", "Light"]

var _catalog: Dictionary = {}
var _dungeon: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _state: Dictionary = {}


func start(players: Array, dungeon: String, seed: int) -> bool:
	if players.is_empty() or players.size() > 4:
		push_error("Expédition invalide : un à quatre joueurs requis.")
		return false
	_dungeon = Dungeons.by_transport(Dungeons.load_catalog(), dungeon)
	if _dungeon.is_empty():
		push_error("Donjon introuvable : %s." % dungeon)
		return false
	_catalog = Loader.load_catalog()
	if _catalog.is_empty():
		return false
	var ids := {}
	var ordered := []
	for player in players:
		if not player is Dictionary or not player.get("userId") is String \
				or player.userId.is_empty() or ids.has(player.userId):
			push_error("Identifiant de joueur invalide ou dupliqué.")
			return false
		ids[player.userId] = true
		ordered.append(player.duplicate(true))
	ordered.sort_custom(func(a, b): return a.userId < b.userId)
	var run_id := Crypto.new().generate_random_bytes(16)
	if run_id.size() != 16:
		push_error("Impossible de créer l'identifiant unique de l'expédition.")
		return false
	_rng.seed = seed
	_state = {
		"runId": run_id.hex_encode(), "phase": "selection", "dungeon": dungeon, "room": 0, "round": 0,
		"players": [], "enemies": [], "loot": [], "runLoot": [], "gold": 0,
		"leader": ordered[0].userId, "leaderVotes": {}, "escapeVotes": {},
		"turnOrder": [], "turnIndex": 0, "currentTurn": "", "log": [],
		"endReason": "", "connected": {},
	}
	for player in ordered:
		add_player(player)
	return true


func add_player(player: Dictionary) -> bool:
	if _state.get("phase") != "selection" or _state.players.size() >= 4 \
			or not player.get("userId") is String or player.userId.is_empty() \
			or not _player(player.userId).is_empty():
		return false
	_state.connected[player.userId] = true
	_state.players.append({
		"userId": player.userId,
		"username": str(player.get("username", player.userId)),
		"equipment": {}, "hero": "", "hp": 0, "maxHp": 0, "stats": {}, "modifiers": {},
		"damageType": "", "ability": "", "ready": false, "dead": false,
		"deathRoom": 0, "turnTaken": false, "pendingStun": false,
		"tempResistance": 0, "protectedTurn": false, "bodyguardTarget": "",
		"bodyguardUsed": false, "momentum": false, "potionUsed": false,
		"reanimateUsed": false, "summon": {}, "slowRolls": 0,
		"slowAmount": 0, "kills": {},
	})
	_state.players.sort_custom(func(a, b): return a.userId < b.userId)
	return choose_hero(player.userId, "ADVENTURER")


func remove_player(user_id: String) -> bool:
	if _state.get("phase") != "selection" or _state.players.size() <= 1:
		return false
	var player := _player(user_id)
	if player.is_empty():
		return false
	_state.players.erase(player)
	_state.connected.erase(user_id)
	_state.leaderVotes.erase(user_id)
	for voter in _state.leaderVotes.keys():
		if _state.leaderVotes[voter] == user_id:
			_state.leaderVotes.erase(voter)
	if _state.leader == user_id:
		_state.leader = _state.players[0].userId
	return true


func snapshot() -> Dictionary:
	var result := _state.duplicate(true)
	result["rngState"] = _rng.state
	return result


func restore(saved: Dictionary) -> bool:
	if not saved.get("players") is Array or saved.players.is_empty() or saved.players.size() > 4 \
			or not saved.get("phase") is String or not saved.get("rngState") is int:
		push_error("État d'expédition invalide.")
		return false
	_catalog = Loader.load_catalog()
	if _catalog.is_empty():
		return false
	_dungeon = Dungeons.by_transport(Dungeons.load_catalog(), str(saved.get("dungeon", "")))
	if _dungeon.is_empty():
		push_error("Donjon de l'expédition introuvable.")
		return false
	for player in saved.players:
		if not player is Dictionary or not _valid_equipment(player.get("equipment", {})):
			return false
	_state = saved.duplicate(true)
	_rng.state = saved.rngState
	return true


func set_connected(user_id: String, connected: bool) -> void:
	if _state.is_empty() or not _state.connected.has(user_id):
		return
	_state.connected[user_id] = connected


func choose_hero(user_id: String, hero_id: String) -> bool:
	if _state.get("phase") != "selection" or hero_id not in HERO_IDS:
		return false
	var player := _player(user_id)
	if player.is_empty():
		return false
	var model: Dictionary = _catalog.heroes[hero_id]
	player.hero = hero_id
	player.stats = model.stats.duplicate(true)
	player.modifiers = model.modifiers.duplicate(true)
	player.damageType = model.damage_type
	var slots: Dictionary = player.get("equipment", {})
	# Les totaux XML incluent déjà les effets de l'arme de départ.
	if slots.has("Weapon"):
		for initial in Loader.children(model.model, "StartingEquipment"):
			for entry in Loader.children(initial, "Item"):
				var starter: Dictionary = _catalog.items.get(entry.attributes.ref, {})
				if starter.get("attributes", {}).get("type") == "Weapon":
					_apply_item(player, starter, -1)
		_apply_item(player, _catalog.items[slots.Weapon])
	for slot in Merchants.EQUIPMENT_SLOTS:
		if slot == "Weapon" or not slots.has(slot):
			continue
		if slot == "Artifact3" and model.model.attributes.equipmentProfile not in ["FLEXIBLE", "SINGLE_WEAPON"]:
			continue
		_apply_item(player, _catalog.items[slots[slot]])
	player.stats.DamageMax = maxi(player.stats.DamageMin, player.stats.DamageMax)
	player.ability = model.ability.attributes.id
	player.maxHp = int(player.stats.MaxHP)
	player.hp = player.maxHp
	player.ready = false
	_log("%s choisit %s." % [_display_name(player), hero_id])
	return true


func set_equipment(user_id: String, slots: Variant) -> bool:
	var player := _player(user_id)
	if _state.get("phase") != "selection" or player.is_empty() or player.ready or not _valid_equipment(slots):
		return false
	player.equipment = slots.duplicate()
	return choose_hero(user_id, player.hero)


func _valid_equipment(slots: Variant) -> bool:
	if not slots is Dictionary or slots.size() > Merchants.EQUIPMENT_SLOTS.size():
		return false
	for slot in slots:
		var id: Variant = slots[slot]
		var kind: String = "Artifact" if slot in Merchants.ARTIFACT_SLOTS else str(slot)
		if slot not in Merchants.EQUIPMENT_SLOTS or slots.values().count(id) != 1 \
				or not id is String or not _catalog.items.has(id) \
				or _catalog.items[id].attributes.type != kind:
			return false
	return true


func _apply_item(player: Dictionary, item: Dictionary, direction := 1) -> void:
	if item.attributes.type == "Weapon":
		player.damageType = item.attributes.damageType
	for effects in Loader.children(item, "Effects"):
		for effect in effects.children:
			var key: String = effect.tag
			var amount: float = effect.value
			match key:
				"Speed":
					player.stats.Speed *= pow(1.0 + amount, direction)
				"LifeDrain":
					player.stats.LifeDrain = player.stats.get(key, 0.0) + direction * amount
				"Accuracy", "CritChance", "Dodge", "Stun", "RegenChance":
					player.stats[key] += direction * roundi(amount * 100)
				"DamageMin", "DamageMax", "Soak", "MaxHP", "RegenValue":
					player.stats[key] += direction * int(amount)
	for modifiers in Loader.children(item, "Modifiers"):
		for modifier in modifiers.children:
			var kind: String = modifier.attributes.damageType
			player.modifiers[kind] = maxf(0.01, player.modifiers.get(kind, 1.0) + direction * modifier.attributes.value)


func set_ready(user_id: String, ready: bool) -> bool:
	if _state.get("phase") != "selection":
		return false
	var player := _player(user_id)
	if player.is_empty():
		return false
	if ready and player.hero.is_empty() and not choose_hero(user_id, "ADVENTURER"):
		return false
	player.ready = ready
	if ready and _all_ready():
		_begin_expedition()
	return true


func vote_leader(user_id: String, target_id: String) -> bool:
	if _state.get("phase") != "selection" or _player(target_id).is_empty():
		return false
	if _player(user_id).is_empty():
		return false
	_state.leaderVotes[user_id] = target_id
	return true


func finish_selection() -> void:
	if _state.get("phase") == "selection":
		_begin_expedition()


func apply_action(user_id: String, command: Dictionary) -> bool:
	if command.is_empty() or not command.get("type") is String:
		return false
	var player := _player(user_id)
	if player.is_empty():
		return false
	match command.type:
		"start_solo":
			if _state.phase != "selection" or _state.players.size() != 1:
				return false
			_state.leader = user_id
			_begin_expedition()
			return true
		"equipment":
			return set_equipment(user_id, command.get("slots"))
		"select":
			return choose_hero(user_id, str(command.get("hero", "")))
		"ready":
			return set_ready(user_id, true)
		"unready":
			return set_ready(user_id, false)
		"leader":
			return vote_leader(user_id, str(command.get("target", "")))
		"escape":
			return _escape_vote(user_id, true)
		"continue":
			return _escape_vote(user_id, false)
		"next_room":
			return next_room(user_id)
	if _state.get("phase") != "combat" or player.dead or _state.currentTurn != "P:" + user_id:
		return false
	match command.type:
		"attack":
			var enemy := _enemy(str(command.get("target", "")))
			if enemy.is_empty():
				return false
			_attack(player, enemy)
			_check_room_clear()
			_end_protection(player)
			_advance()
			return true
		"bodyguard":
			if player.ability != "bodyguard" or player.bodyguardUsed:
				return false
			var ally := _player(str(command.get("target", "")))
			if ally.is_empty() or ally.dead or ally.userId == user_id:
				return false
			player.bodyguardTarget = ally.userId
			player.bodyguardUsed = true
			_log("%s protège %s." % [_display_name(player), _display_name(ally)])
			return true
		"potion":
			return _potion(player, str(command.get("target", user_id)))
		"reanimate":
			return _reanimate(player)
	return false


func _player(user_id: String) -> Dictionary:
	for player in _state.get("players", []):
		if player.userId == user_id:
			return player
	return {}


func _enemy(enemy_id: String) -> Dictionary:
	for enemy in _state.get("enemies", []):
		if enemy.id == enemy_id and enemy.hp > 0:
			return enemy
	return {}


func _all_ready() -> bool:
	if _state.players.size() != 4:
		return false
	for player in _state.players:
		if not player.ready or player.hero.is_empty():
			return false
	return true


func _begin_expedition() -> void:
	_resolve_leader()
	for player in _state.players:
		if player.hero.is_empty():
			choose_hero(player.userId, "ADVENTURER")
	_state.phase = "combat"
	_state.room = 1
	_enter_room()


func _resolve_leader() -> void:
	var votes: Dictionary = _state.leaderVotes
	var counts := {}
	for voter in votes:
		counts[votes[voter]] = int(counts.get(votes[voter], 0)) + 1
	if counts.is_empty():
		return
	var best := 0
	for target in counts:
		best = maxi(best, int(counts[target]))
	var tied: Array = counts.keys().filter(func(id): return counts[id] == best)
	tied.sort()
	_state.leader = tied[0]


func _enter_room() -> void:
	_state.phase = "combat"
	_state.roomCleared = false
	_state.escapeVotes = {}
	_state.loot = []
	_state.enemies = []
	_state.corpses = []
	_log("Salle %d : %s." % [_state.room, _room_name()])
	for player in _state.players:
		player.potionUsed = false
		player.reanimateUsed = false
		player.summon = {}
		player.pendingStun = false
		player.tempResistance = 0
		player.protectedTurn = false
		player.slowRolls = 0
		player.slowAmount = 0
	var count := 2 + floori(float(_state.room - 1) / 5.0) if _state.dungeon == "hell" \
		else mini(3, 1 + floori(float(_state.room) / 3.0))
	var scale := 1.0 + float(_state.room - 1) * 0.08
	var alive: int = _state.players.filter(func(player): return not player.dead and int(player.hp) > 0).size()
	scale *= _group_scale(alive, count)
	for i in range(count):
		var id: String = _dungeon.enemies[_rng.randi_range(0, _dungeon.enemies.size() - 1)]
		var model: Dictionary = _catalog.enemies[id]
		var stats: Dictionary = model.stats.duplicate(true)
		stats.MaxHP = roundi(float(stats.MaxHP) * scale)
		stats.DamageMin = roundi(float(stats.DamageMin) * scale)
		stats.DamageMax = roundi(float(stats.DamageMax) * scale)
		var enemy := _combatant(model, stats)
		enemy.id = "%s_%d_%d" % [id, _state.room, i]
		enemy.type = id
		var name_rng := RandomNumberGenerator.new()
		name_rng.seed = hash([_rng.state, enemy.id])
		enemy.name = Actors.enemy_name(id.capitalize(), name_rng)
		enemy.score = int(stats.Score)
		enemy.shieldIntact = id == "GOBLIN"
		enemy.markState = "ready"
		enemy.markedTarget = ""
		enemy.summon = false
		enemy.originalStats = stats.duplicate(true)
		_state.enemies.append(enemy)
	_start_round()


static func _group_scale(players: int, enemies: int) -> float:
	var ratio := float(maxi(1, players)) / float(maxi(1, enemies))
	return clampf(pow(ratio, 1.8 if ratio > 1.0 else 0.85), 0.3, 1.8)


func _combatant(model: Dictionary, stats: Dictionary) -> Dictionary:
	return {
		"stats": stats,
		"modifiers": model.modifiers.duplicate(true),
		"damageType": model.damage_type,
		"ability": model.ability.attributes.id,
		"hp": int(stats.MaxHP),
		"maxHp": int(stats.MaxHP),
		"turnTaken": false,
		"pendingStun": false,
		"tempResistance": 0,
		"protectedTurn": false,
		"slowRolls": 0,
		"slowAmount": 0,
	}


func _room_name() -> String:
	if _state.dungeon == "hell":
		return "Enfers — profondeur %d" % _state.room
	return _dungeon.name


func _start_round() -> void:
	_build_round()
	_advance()


func _build_round() -> void:
	_state.round += 1
	var entries := []
	for player in _state.players:
		player.turnTaken = false
		player.bodyguardUsed = false
		if not player.dead:
			entries.append({"token": "P:" + player.userId, "initiative": _initiative(player)})
		if not player.summon.is_empty() and player.summon.hp > 0:
			player.summon.turnTaken = false
			entries.append({"token": "S:" + player.userId, "initiative": _initiative(player.summon)})
	for enemy in _state.enemies:
		enemy.turnTaken = false
		if enemy.hp > 0:
			entries.append({"token": "E:" + enemy.id, "initiative": _initiative(enemy)})
	entries.sort_custom(func(a, b): return a.initiative > b.initiative)
	var randomized := []
	var start := 0
	while start < entries.size():
		var end := start + 1
		while end < entries.size() and entries[end].initiative == entries[start].initiative:
			end += 1
		var tied: Array = entries.slice(start, end)
		_shuffle(tied)
		randomized.append_array(tied)
		start = end
	_state.turnOrder = randomized.map(func(entry): return entry.token)
	_state.turnIndex = 0


func _initiative(entity: Dictionary) -> float:
	var speed := float(entity.stats.Speed)
	if int(entity.slowRolls) > 0:
		speed = maxf(0, speed - int(entity.slowAmount))
		entity.slowRolls -= 1
	var first := _rng.randi_range(1, 6)
	var second := first
	if entity.get("ability", "") == "momentum" and entity.get("momentum", false):
		second = _rng.randi_range(1, 6)
		entity.momentum = false
	return speed + maxi(first, second)


func _shuffle(items: Array) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var value: Variant = items[i]
		items[i] = items[j]
		items[j] = value


func _advance() -> void:
	var guard := 0
	while _state.phase == "combat" and guard < 100:
		guard += 1
		if _state.turnIndex >= _state.turnOrder.size():
			_build_round()
			continue
		var token: String = _state.turnOrder[_state.turnIndex]
		_state.turnIndex += 1
		var entity := _entity(token)
		if entity.is_empty() or int(entity.hp) <= 0 or (token.begins_with("P:") and entity.dead):
			continue
		entity.turnTaken = true
		if token.begins_with("P:") and not entity.bodyguardTarget.is_empty():
			entity.bodyguardTarget = ""
		_regenerate(entity)
		if entity.pendingStun:
			entity.pendingStun = false
			entity.tempResistance = 50
			if token.begins_with("E:") and entity.type == "LICH" and entity.markState == "charged":
				entity.markState = "spent"
				entity.markedTarget = ""
			if token.begins_with("S:"):
				_expire_summon(token.trim_prefix("S:"))
			continue
		entity.protectedTurn = int(entity.tempResistance) > 0
		if token.begins_with("P:"):
			_state.currentTurn = token
			return
		if token.begins_with("E:"):
			_enemy_action(entity)
		else:
			_summon_action(entity, token.trim_prefix("S:"))
			_expire_summon(token.trim_prefix("S:"))
		_end_protection(entity)
		if _check_wipe():
			return
		_check_room_clear()


func _entity(token: String) -> Dictionary:
	if token.begins_with("P:"):
		return _player(token.trim_prefix("P:"))
	if token.begins_with("S:"):
		return _player(token.trim_prefix("S:")).get("summon", {})
	if token.begins_with("E:"):
		return _enemy(token.trim_prefix("E:"))
	return {}


func _regenerate(entity: Dictionary) -> void:
	var stats: Dictionary = entity.get("stats", {})
	if _chance(int(stats.get("RegenChance", 0))):
		entity.hp = mini(int(entity.hp) + int(stats.get("RegenValue", 0)), int(entity.maxHp))


func _attack(attacker: Dictionary, target: Dictionary, forced_type := "",
		forced_min := -1, forced_max := -1, allow_critical := true) -> Dictionary:
	var accuracy := int(attacker.stats.Accuracy)
	var dodge := int(target.stats.Dodge)
	var chance := Combat.hit_chance(accuracy, dodge)
	if not _chance(chance):
		_log("%s manque %s." % [_display_name(attacker), _display_name(target)])
		return {"hit": false, "damage": 0}
	var stats: Dictionary = attacker.stats
	var minimum := int(stats.DamageMin) if forced_min < 0 else forced_min
	var maximum := int(stats.DamageMax) if forced_max < 0 else forced_max
	var raw := _rng.randi_range(minimum, maximum)
	var critical_chance := int(stats.CritChance)
	if attacker.get("ability", "") == "ambush" and not target.get("turnTaken", false):
		critical_chance += 15
	var critical := allow_critical and _chance(critical_chance)
	if attacker.get("ability", "") == "pack_hunt":
		for ally in _state.enemies:
			if ally != attacker and ally.type == "WOLF" and int(ally.hp) > 0:
				raw += 2
				break
	if critical and attacker.get("ability", "") == "momentum":
		attacker.momentum = true
	var attack_type: String = forced_type if not forced_type.is_empty() else attacker.damageType
	var target_stats: Dictionary = target.stats
	var soak := int(target_stats.Soak)
	if target.get("ability", "") == "scrap_shield" and target.get("shieldIntact", false):
		if attack_type != "Blunt":
			soak += 3
	if attacker.get("ability", "") == "arcane_penetration":
		soak = maxi(0, soak - 1)
	var bonus := 1.1 if attacker.get("ability", "") == "deadeye" and dodge >= 30 else 1.0
	var affinity := float(_catalog.affinities.get(attack_type, {}).get(target.get("damageType", ""), 1.0))
	var multiplier := maxf(0.01, snappedf(float(target.modifiers.get(attack_type, 1.0)) * affinity, 0.01))
	var result := Combat.damage(raw, critical, 1.7, multiplier, bonus, soak, 0)
	if result.is_empty():
		return {}
	var removed := mini(int(result.damage), int(target.hp))
	target.hp = maxi(0, int(target.hp) - int(result.damage))
	if stats.has("LifeDrain"):
		attacker.hp = mini(int(attacker.maxHp), int(attacker.hp) + roundi(removed * stats.LifeDrain))
	if target.get("ability", "") == "scrap_shield" and target.get("shieldIntact", false):
		target.shieldIntact = false
	_log("%s inflige %d à %s%s." % [
		_display_name(attacker), removed, _display_name(target), " (critique)" if critical else "",
	])
	if int(target.hp) > 0 and _chance(Combat.stun_chance(
			int(stats.Stun), int(target_stats.BaseStunResistance), int(target.tempResistance))):
		target.pendingStun = true
	if int(target.hp) == 0:
		_on_defeat(target, attacker)
	if attacker.get("ability", "") == "life_drain" and removed > 0:
		attacker.hp = mini(int(attacker.maxHp), int(attacker.hp) + 3)
	if attacker.get("ability", "") == "sticky_residue" and removed > 0 and _chance(50):
		target.slowAmount = 2
		target.slowRolls = 2
	return {"hit": true, "damage": removed, "survived": int(target.hp) > 0}


func _on_defeat(target: Dictionary, attacker: Dictionary) -> void:
	if target.get("summon", false):
		return
	if target.has("userId"):
		target.dead = true
		target.deathRoom = _state.room
		_log("%s est tombé." % _display_name(target))
		return
	if target.get("type", "") == "BOSS":
		return
	var owner := _player(str(attacker.get("userId", attacker.get("ownerId", ""))))
	if not owner.is_empty() and target.get("type", "") in Dungeons.ENEMIES:
		var kills: Dictionary = owner.get_or_add("kills", {})
		kills[target.type] = int(kills.get(target.type, 0)) + 1
	var corpse := target.duplicate(true)
	corpse.stats = target.get("originalStats", target.stats).duplicate(true)
	_state.corpses.append(corpse)
	_state.gold += int(target.get("score", 0))
	_log("%s est vaincu." % target.type)


func _enemy_action(enemy: Dictionary) -> void:
	if enemy.type == "LICH" and enemy.markState == "charged":
		var target := _marked_target(enemy.markedTarget)
		if target.is_empty() or int(target.hp) <= 0:
			enemy.markState = "spent"
			enemy.markedTarget = ""
			return
		if enemy.markedTarget.begins_with("P:"):
			var guard := _guard_for(target.userId)
			if not guard.is_empty():
				target = guard
				guard.bodyguardTarget = ""
		_attack(enemy, target, "Dark", 16, 19, false)
		enemy.markState = "spent"
		enemy.markedTarget = ""
		return
	var candidates := []
	for player in _state.players:
		if not player.dead and int(player.hp) > 0:
			candidates.append(player)
		if not player.summon.is_empty() and int(player.summon.hp) > 0:
			candidates.append(player.summon)
	if candidates.is_empty():
		return
	var target: Dictionary = candidates[_rng.randi_range(0, candidates.size() - 1)]
	if target.has("userId"):
		var guard := _guard_for(target.userId)
		if not guard.is_empty():
			target = guard
			guard.bodyguardTarget = ""
	var hit := _attack(enemy, target)
	if enemy.type == "LICH" and enemy.markState == "ready" and hit.get("survived", false):
		enemy.markState = "charged"
		enemy.markedTarget = ("P:" + target.userId) if target.has("userId") \
			else "S:" + target.ownerId
		_log("Le Liche marque sa cible.")


func _marked_target(token: String) -> Dictionary:
	if token.begins_with("P:"):
		return _player(token.trim_prefix("P:"))
	if token.begins_with("S:"):
		return _player(token.trim_prefix("S:")).get("summon", {})
	return {}


func _guard_for(target_id: String) -> Dictionary:
	for player in _state.players:
		if player.ability == "bodyguard" and not player.dead \
				and player.bodyguardTarget == target_id:
			return player
	return {}


func _summon_action(summon: Dictionary, owner_id: String) -> void:
	for enemy in _state.enemies:
		if int(enemy.hp) > 0:
			_attack(summon, enemy)
			return


func _expire_summon(owner_id: String) -> void:
	var player := _player(owner_id)
	if player.is_empty() or player.summon.is_empty():
		return
	player.summon.turnsLeft -= 1
	if int(player.summon.turnsLeft) <= 0:
		player.summon = {}


func _potion(player: Dictionary, target_id: String) -> bool:
	if player.ability != "healing_potion" or player.potionUsed:
		return false
	var target := _player(target_id)
	if target.is_empty() or target.dead or int(target.hp) >= int(target.maxHp):
		return false
	var amount := Combat.potion_healing(int(target.maxHp), int(target.hp), 0.25)
	if amount <= 0:
		return false
	target.hp += amount
	player.potionUsed = true
	_log("%s soigne %s de %d PV." % [_display_name(player), _display_name(target), amount])
	_end_player_action(player)
	return true


func _reanimate(player: Dictionary) -> bool:
	if player.ability != "reanimate" or player.reanimateUsed \
			or not player.summon.is_empty() or _state.corpses.is_empty():
		return false
	var corpse: Dictionary = _state.corpses.pop_back()
	var stats: Dictionary = corpse.stats.duplicate(true)
	stats.MaxHP = roundi(float(stats.MaxHP) / 2.0)
	stats.DamageMin = roundi(float(stats.DamageMin) / 2.0)
	stats.DamageMax = roundi(float(stats.DamageMax) / 2.0)
	var summon := corpse.duplicate(true)
	summon.stats = stats
	summon.maxHp = int(stats.MaxHP)
	summon.hp = int(stats.MaxHP)
	summon.damageType = corpse.damageType
	summon.ownerId = player.userId
	summon.summon = true
	summon.turnsLeft = 3
	summon.pendingStun = false
	summon.tempResistance = 0
	player.summon = summon
	player.reanimateUsed = true
	_log("%s réanime un %s." % [_display_name(player), summon.type])
	_end_player_action(player)
	return true


func _end_player_action(player: Dictionary) -> void:
	_end_protection(player)
	_advance()


func _end_protection(entity: Dictionary) -> void:
	if entity.get("protectedTurn", false):
		entity.tempResistance = 0
		entity.protectedTurn = false


func _escape_vote(user_id: String, accept: bool) -> bool:
	if _state.get("phase") not in ["combat", "reward"]:
		return false
	var player := _player(user_id)
	if player.is_empty() or player.dead:
		return false
	_state.escapeVotes[user_id] = accept
	var eligible := 0
	var yes := 0
	for member in _state.players:
		if not member.dead and _state.connected.get(member.userId, false):
			eligible += 1
			if _state.escapeVotes.get(member.userId, false):
				yes += 1
	if yes > eligible / 2 or (yes * 2 == eligible and _state.escapeVotes.get(_state.leader, false)):
		_state.phase = "ended"
		_state.endReason = "extracted"
		_log("Le groupe s'extrait du donjon.")
	elif _state.escapeVotes.size() >= eligible:
		_state.escapeVotes = {}
		_log("Vote d'extraction refusé.")
	return true


func next_room(user_id: String) -> bool:
	if _state.get("phase") != "reward" or user_id != _state.leader:
		return false
	if _dungeon.rooms is int and _state.room >= _dungeon.rooms:
		_state.phase = "ended"
		_state.endReason = "victory"
		_log("Donjon terminé.")
		return true
	_state.room += 1
	_enter_room()
	return true


func _check_room_clear() -> void:
	if _state.phase != "combat":
		return
	for enemy in _state.enemies:
		if int(enemy.hp) > 0:
			return
	_state.phase = "reward"
	_state.roomCleared = true
	var treasure := {"type": "Treasure", "id": "treasure_%d" % _state.room,
		"value": 25 + _state.room * 5, "room": _state.room}
	var resource := {"type": "Resource", "id": "resource_%d" % _state.room,
		"value": 10 + _state.room * 2, "room": _state.room}
	_state.loot = [treasure, resource]
	_state.runLoot.append_array(_state.loot)
	_state.gold += treasure.value
	_log("Salle sécurisée.")


func _check_wipe() -> bool:
	for player in _state.players:
		if not player.dead:
			return false
	_state.phase = "ended"
	_state.endReason = "team_wipe"
	return true


func _player_actionable(player: Dictionary) -> bool:
	return not player.dead and int(player.hp) > 0


func _regenerate_unused(entity: Dictionary) -> void:
	_regenerate(entity)


func _chance(percent: int) -> bool:
	return Combat.succeeds(_rng.randi_range(0, 99), percent)


func _display_name(entity: Dictionary) -> String:
	if entity.has("userId"):
		var username := str(entity.get("username", "")).strip_edges()
		return username if not username.is_empty() else "Joueur"
	return str(entity.get("name", entity.get("type", "revenant")))


func _log(message: String) -> void:
	_state.log.append(message)
	if _state.log.size() > 60:
		_state.log.pop_front()
