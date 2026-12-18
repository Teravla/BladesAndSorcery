extends RefCounted
## Moteur côté serveur : l'appelant authentifie l'identifiant et sérialise les appels.
## Une action de combat par héros vivant, puis une riposte de chaque ennemi.
## Chaque héros peut être relevé par un allié une fois par aventure.
## La répartition, les votes et les départs font partie du journal rejouable.
## Le serveur externe suspend les appels durant une déconnexion et doit protéger
## cette instance, ses options et son RNG contre les accès directs des clients.

const Actors = preload("res://core/actors.gd")
const Items = preload("res://core/items.gd")
const Adventure = preload("res://core/adventure.gd")
const Store = preload("res://core/store.gd")
const Skills = preload("res://core/skills.gd")

var _rng := RandomNumberGenerator.new()
var _combat = Adventure.new()
var _state: Dictionary = {}
var _settings: Dictionary = {}
var _pending: Array = []
# Les indices des sprites restent ceux du début de l’action, même si
# plusieurs adversaires sont retirés avant la riposte.
var _positions := []
var events: Array = []
# Rejouer les anciennes commandes uniquement lors de la migration d’une sauvegarde.
var legacy := false
# Les journaux antérieurs à la collecte automatique contiennent les votes
# de petits coffres. Les rejouer avant d’activer la nouvelle règle.
var manual_loot := false
# Les anciens journaux sont rejoués avec leurs règles avant leur migration.
var classic_economy := false
var require_ready := true
var gradual_difficulty := true
var weapon_variants := true


func start(players: Array, options: Dictionary, shared_seed: int = -1) -> bool:
	if players.is_empty() or players.size() > 4:
		return false
	var ids := {}
	for player in players:
		if not player is Dictionary:
			return false
		for key in ["id", "name", "kind", "personality", "artifact"]:
			if not player.get(key) is String:
				return false
		if player.id.strip_edges().is_empty() or player.name.strip_edges().is_empty() \
				or ids.has(player.id) or player.kind not in Actors.HEROES \
				or player.personality not in Actors.personalities \
				or (not player.artifact.is_empty() and "Artifact1" not in Items.slots_for(player.artifact)):
			return false
		if not Skills.valid_tree(player.kind, player.get("skills", {}), 200):
			return false
		ids[player.id] = true
	if shared_seed >= 0:
		_rng.seed = shared_seed
	_settings = Store.new()._normalize(options, Store.GAMEPLAY)
	_combat.settings = _settings
	_combat.rng = _rng
	_state = {
		"host": players[0].id, "escape_votes": [], "ready_votes": [], "escape_cost": 3,
		"shared": [], "shared_revision": 0, "picks": [], "loot_plan": [],
		"loot_votes": [], "loot_revision": 0,
		"room": 0, "max_rooms": _settings.MaxRooms, "phase": "fight",
		"dungeon": "", "description": "", "background": "", "enemies": [],
		"heroes": [], "loot": [], "recent_loot": [], "active_id": "", "log": [], "turn": 0,
		"corpse": {}, "gold_loot": 0, "gold_shares": {}, "common_gold": 0, "score": 0, "kills": 0,
	}
	_combat.state = {"log": _state.log}
	_state.dungeon = _combat._dungeon_name()
	for player in players:
		var entry := {
			"id": player.id, "revived": false,
			"hero": Actors.hero(player.name.strip_edges(), player.kind, player.personality, _settings),
			"equipment": Items.starting_equipment(player.kind, player.artifact),
			"inventory": [], "inventory_revision": 0, "potion_used": false, "ally": {},
		}
		if player.has("skills"):
			entry.skills = {}
			for id in player.skills:
				entry.skills[id] = int(player.skills[id])
			entry.special_used = false
		entry.hero.hp = Items.stats(entry).max_hp
		_state.heroes.append(entry)
	_enter_room()
	return true


func snapshot() -> Dictionary:
	return _state.duplicate(true)


func act(player_id: String, command: Dictionary) -> bool:
	if _state.is_empty() or not command.get("type") is String:
		return false
	var entry := _find_hero(player_id)
	if entry.is_empty() or _state.phase not in ["fight", "cleared"]:
		return false
	events.clear()
	_positions = range(_state.enemies.size())
	var action: String = command.type
	if action == "depart":
		return _depart(entry, command.get("index", -1))
	if action in ["escape", "agree", "cancel_escape"]:
		return _escape(player_id, action)
	if not _state.escape_votes.is_empty():
		return false
	if action == "revive":
		return _revive(entry, command.get("index"))
	if action in ["pick", "confirm_loot"]:
		return _vote_loot(player_id, command)
	if _state.phase == "cleared" and not legacy and not _state.loot.is_empty():
		return false
	if action in ["ready", "unready"]:
		if _state.phase != "cleared" or entry.hero.hp <= 0:
			return false
		var votes: Array = _state.ready_votes
		if (action == "ready") == (player_id in votes):
			return false
		if action == "ready":
			votes.append(player_id)
		else:
			votes.erase(player_id)
		return true
	if action == "next_room":
		if _state.phase != "cleared" or (not legacy and player_id != _state.host):
			return false
		if require_ready and _state.room < _state.max_rooms \
				and _living().any(func(member): return member.id not in _state.ready_votes):
			return false
		if _state.room == _state.max_rooms:
			_state.phase = "victory"
			_state.active_id = ""
			_finish_gold()
			_record("Le groupe a conquis le donjon.")
		else:
			_enter_room()
		return true
	if entry.hero.hp <= 0:
		return false
	if legacy and action == "claim":
		if _state.phase != "cleared" or not _valid_index(command.get("index"), _state.loot.size()):
			return false
		var index := int(command.index)
		if _state.loot[index] == null:
			return false
		var item := Items.item(_state.loot[index])
		if item.type == "Treasure":
			_state.score += int(item.value)
		entry.inventory.append(_state.loot[index])
		entry.inventory_revision += 1
		_state.loot[index] = null
		_record("%s prend un objet." % entry.hero.name)
		return true
	if _state.phase == "cleared":
		return _gear(entry, command)
	if _state.phase != "fight" or _state.active_id != player_id:
		return false
	match action:
		"attack":
			if not _valid_index(command.get("index"), _state.enemies.size()):
				return false
			_state.turn += 1
			var hero := Items.stats(entry)
			var index := int(command.index)
			var enemy: Dictionary = _state.enemies[index]
			_combat.events.clear()
			_combat._strike(hero, enemy, true, _positions[index])
			_event(entry.id)
			entry.hero.hp = hero.hp
			if enemy.hp == 0:
				_defeat(index)
			_ally_turn(entry)
			_finish_hero_turn()
			return true
		"skill":
			var rank := int(entry.get("skills", {}).get("active", 0))
			if rank <= 0 or entry.get("special_used", false):
				return false
			var hero := Items.stats(entry)
			var healer: bool = hero.kind == "Alchemist"
			if healer and hero.hp >= hero.max_hp:
				return false
			if not healer and not _valid_index(command.get("index"), _state.enemies.size()):
				return false
			entry.special_used = true
			_state.turn += 1
			if healer:
				entry.hero.hp += mini(hero.max_hp - hero.hp, ceili(hero.max_hp * (0.15 + 0.1 * rank)))
				events.append({"potion": true, "player": player_id, "hero_hp": entry.hero.hp})
				_record("%s utilise un élixir vital." % hero.name)
			else:
				var index := int(command.index)
				var enemy: Dictionary = _state.enemies[index]
				_combat.events.clear()
				_combat._strike(hero, enemy, true, _positions[index], true, Skills.active_power(hero, rank))
				_event(entry.id)
				entry.hero.hp = hero.hp
				if enemy.hp == 0:
					_defeat(index)
			_ally_turn(entry)
			_finish_hero_turn()
			return true
		"ability":
			if entry.hero.kind == "Alchemist":
				var hero := Items.stats(entry)
				if entry.potion_used or hero.hp >= hero.max_hp:
					return false
				entry.potion_used = true
				entry.hero.hp += mini(hero.max_hp - hero.hp, ceili(hero.max_hp * 0.25))
				events.append({"potion": true, "player": player_id, "hero_hp": entry.hero.hp})
				_record("%s utilise une potion." % hero.name)
			elif entry.hero.kind == "Necromancer":
				if _state.corpse.is_empty() or not entry.ally.is_empty():
					return false
				entry.ally = _state.corpse.duplicate(true)
				entry.ally.hp = entry.ally.max_hp
				entry.ally.stunned = false
				entry.ally.turns_left = 3
				_state.corpse = {}
				_record("%s réanime un adversaire." % entry.hero.name)
			else:
				return false
			_state.turn += 1
			_ally_turn(entry)
			_finish_hero_turn()
			return true
	return false


func _revive(rescuer: Dictionary, index: Variant) -> bool:
	if rescuer.hero.hp <= 0 or not _valid_index(index, _state.heroes.size()):
		return false
	if _state.phase == "fight" and _state.active_id != rescuer.id:
		return false
	var fallen: Dictionary = _state.heroes[int(index)]
	if fallen.id == rescuer.id or fallen.hero.hp > 0 or fallen.revived:
		return false
	fallen.revived = true
	fallen.hero.stunned = false
	fallen.hero.hp = ceili(Items.stats(fallen).max_hp * 0.5)
	_record("%s ressuscite %s avec %d PV." % [rescuer.hero.name, fallen.hero.name, fallen.hero.hp])
	if _state.phase == "fight":
		# Le héros relevé jouera à partir du prochain tour du groupe.
		_state.turn += 1
		events.append({"player": fallen.id, "revive": true, "hero_hp": fallen.hero.hp})
		_ally_turn(rescuer)
		_finish_hero_turn()
	return true


func _gear(entry: Dictionary, cmd: Dictionary) -> bool:
	if not classic_economy and cmd.type not in ["equip_shared", "unequip_shared", "swap"]:
		return false
	var shared: bool = cmd.type in ["equip_shared", "unequip_shared", "withdraw"]
	var version: int = _state.shared_revision if shared else entry.inventory_revision
	if not legacy and cmd.get("revision") != version:
		return false
	var slot: Variant = cmd.get("slot", "")
	if not slot is String:
		return false
	# Un remplacement remet l’ancien objet dans le sac d’origine.
	var source: Dictionary = entry.duplicate() if shared else entry
	if shared:
		source.inventory = _state.shared
	match cmd.type:
		"equip", "equip_shared", "withdraw", "deposit":
			if not _valid_index(cmd.get("index"), source.inventory.size()):
				return false
			var index := int(cmd.index)
			if cmd.type == "deposit":
				_state.shared.append(entry.inventory.pop_at(index))
			elif cmd.type == "withdraw":
				entry.inventory.append(_state.shared.pop_at(index))
			elif not Items.equip(source, index, slot):
				return false
		"unequip", "unequip_shared":
			if not Items.unequip(source, slot):
				return false
		"swap":
			if not cmd.get("target") is String or not Items.swap(entry, slot, cmd.target):
				return false
		_:
			return false
	if shared or cmd.type == "deposit":
		_state.shared_revision += 1
	entry.inventory_revision += 1
	_record("%s modifie le sac commun." % entry.hero.name if shared or cmd.type == "deposit" else "%s change son équipement." % entry.hero.name)
	return true


func _escape(id: String, action: String) -> bool:
	if _state.phase != "fight" or _state.room >= _state.max_rooms:
		return false
	var votes: Array = _state.escape_votes
	if action == "cancel_escape":
		if votes.is_empty():
			return false
		votes.clear()
		_record("%s annule la fuite." % id)
		return true
	if not legacy:
		if action == "escape":
			if id != _state.host or not votes.is_empty():
				return false
		elif votes.is_empty() or id in votes:
			return false
		votes.append(id)
		if votes.size() < _state.heroes.size():
			return true
	votes.clear()
	_state.turn += 1
	var cost: int = Adventure.ESCAPE_COST if legacy else _state.escape_cost
	for member in _living():
		member.hero.hp = maxi(0, member.hero.hp - cost)
	_record("Fuite du groupe · −%d PV par héros." % cost)
	if _living().is_empty():
		_state.phase = "dead"
		_state.active_id = ""
		_state.gold_loot = 0
		_finish_gold()
	else:
		_enter_room()
	return true


func _depart(entry: Dictionary, successor: Variant) -> bool:
	if _state.heroes.size() <= 2:
		return false
	if entry.id == _state.host:
		if not _valid_index(successor, _state.heroes.size()) or _state.heroes[int(successor)] == entry:
			return false
		_state.host = _state.heroes[int(successor)].id
	elif successor != -1:
		return false
	_state.heroes.erase(entry)
	_state.ready_votes.erase(entry.id)
	_state.shared.append_array(entry.inventory)
	_state.shared.append_array(entry.equipment.values())
	_state.shared_revision += 1
	_state.escape_votes.clear()
	for choices in _state.picks:
		choices.erase(entry.id)
	_replan()
	_record("%s quitte la partie. Hôte · %s" % [entry.id, _state.host])
	if _living().is_empty():
		_state.phase = "dead"
		_state.active_id = ""
		_pending.clear()
		_finish_gold()
	elif _state.active_id == entry.id:
		_finish_hero_turn()
	else:
		_pending.erase(entry.id)
	return true


func _vote_loot(id: String, cmd: Dictionary) -> bool:
	if _state.phase != "cleared" or _state.loot.is_empty():
		return false
	if cmd.type == "pick":
		if not _valid_index(cmd.get("index"), _state.picks.size()):
			return false
		var choices: Array = _state.picks[int(cmd.index)]
		if id in choices:
			choices.erase(id)
		else:
			choices.append(id)
		_replan()
		return true
	if _state.loot_plan.is_empty() or id in _state.loot_votes or cmd.get("revision") != _state.loot_revision:
		return false
	_state.loot_votes.append(id)
	if _state.loot_votes.size() == _state.heroes.size():
		_collect()
	return true


# Couplage entre joueurs et objets pour respecter autant de préférences
# que possible. L’ordre de départ alterne d’une salle à l’autre.
func _match_item(id: String, seen: Array) -> bool:
	for i in _state.picks.size():
		if i in seen or id not in _state.picks[i]:
			continue
		seen.append(i)
		if _state.loot_plan[i] == "" or _match_item(_state.loot_plan[i], seen):
			_state.loot_plan[i] = id
			return true
	return false


func _replan() -> void:
	_state.loot_revision += 1
	_state.loot_votes.clear()
	var plan: Array = _state.loot_plan
	plan.clear()
	if _state.picks.is_empty() or _state.picks.any(func(choices): return choices.is_empty()):
		return
	var players := []
	for i in _state.heroes.size():
		var id: String = _state.heroes[(i + _state.room - 1) % _state.heroes.size()].id
		if not _state.picks.any(func(choices): return id in choices):
			return
		players.append(id)
	plan.resize(_state.picks.size())
	plan.fill("")
	if plan.size() < players.size():
		return # Toutes les récompenses iront dans le sac commun.
	for id in players:
		_match_item(id, [])
	for id in players:
		if id not in plan:
			plan[plan.find("")] = id
	for i in plan.size():
		if plan[i] != "":
			continue
		for id in players:
			if id in _state.picks[i] and (plan[i] == "" or plan.count(id) < plan.count(plan[i])):
				plan[i] = id


func _collect(to_shared := false) -> void:
	for i in _state.loot.size():
		var id: String = _state.loot[i]
		var item := Items.item(id)
		if item.type == "Treasure":
			_state.score += int(item.value)
		var receiver: String = "" if to_shared else _state.loot_plan[i]
		if receiver.is_empty():
			_state.shared.append(id)
			_state.shared_revision += 1
		else:
			var member := _find_hero(receiver)
			member.inventory.append(id)
			member.inventory_revision += 1
	_state.loot.clear()
	_state.picks.clear()
	_replan()
	if to_shared:
		_record("Butin déposé dans le sac commun.")
	else:
		_record("Butin distribué. Vous pouvez vous équiper.")


func collect_short_loot() -> bool:
	if _state.phase != "cleared" or _state.loot.is_empty() or _state.loot.size() >= _state.heroes.size():
		return false
	_collect(true)
	return true


func prepare_loot() -> void:
	_state.picks.clear()
	if _state.phase == "cleared":
		_state.loot = _state.loot.filter(func(item): return item != null)
		if not classic_economy:
			_state.recent_loot = _state.loot.duplicate()
			if _state.loot.is_empty():
				_replan()
			else:
				_collect(true)
			return
		if not manual_loot and collect_short_loot():
			return
		for item in _state.loot:
			_state.picks.append([])
	_replan()


## Utilisé uniquement par le serveur ; aucun prix ou propriétaire fourni par le client.
func sale_quote(player_id: String, index: Variant, revision: Variant) -> Dictionary:
	var entry := _find_hero(player_id)
	var inventory: Array = entry.get("inventory", []) if classic_economy else _state.shared
	var current_revision: int = entry.get("inventory_revision", -1) if classic_economy else _state.shared_revision
	if _state.get("phase") != "cleared" or (not legacy and not _state.loot.is_empty()) or entry.is_empty() or entry.hero.hp <= 0 \
			or not _valid_index(index, inventory.size()) \
			or not (revision is int or revision is float) or not is_finite(revision) \
			or revision != current_revision:
		return {}
	var item_id: Variant = inventory[int(index)]
	if not item_id is String or not Items.has_item(item_id):
		return {}
	return {"index": int(index), "revision": int(revision), "item": item_id,
		"value": int(Items.item(item_id).value)}


func complete_sale(player_id: String, quote: Dictionary) -> bool:
	events.clear()
	var current := sale_quote(player_id, quote.index, quote.revision)
	if current != quote:
		return false
	var entry := _find_hero(player_id)
	if classic_economy:
		entry.inventory.remove_at(quote.index)
		entry.inventory_revision += 1
	else:
		_state.shared.remove_at(quote.index)
		_state.shared_revision += 1
		_state.common_gold += quote.value
	_record("%s vend %s pour %d pièces." % [entry.hero.name, Items.item(quote.item).name, quote.value])
	return true


func _valid_index(value: Variant, size: int) -> bool:
	return (value is int or value is float) and is_finite(value) \
			and value == floor(value) and value >= 0 and value < size


func _find_hero(id: String) -> Dictionary:
	for entry in _state.heroes:
		if entry.id == id:
			return entry
	return {}


func _living() -> Array:
	return _state.heroes.filter(func(entry): return entry.hero.hp > 0)


func _record(line: String) -> void:
	_combat._record(line)


func _enter_room() -> void:
	_state.room += 1
	_state.ready_votes.clear()
	_state.escape_cost = Adventure.ESCAPE_COST + 5 * floori(_state.room / 10.0)
	_state.phase = "fight"
	_state.background = _combat._pick(Adventure.ROOMS.keys())
	_state.description = Adventure.ROOMS[_state.background]
	_state.enemies = []
	_state.loot = []
	_state.recent_loot = []
	_state.gold_loot = 0
	_state.gold_shares = {}
	_state.corpse = {}
	for entry in _state.heroes:
		entry.potion_used = false
		if entry.has("skills"):
			entry.special_used = false
		entry.ally = {}
		entry.hero.stunned = false
	var boss := _rng.randf() < 0.1
	var count: int = 1 if boss else _rng.randi_range(1, 3) * _state.heroes.size()
	for i in count:
		var tier := "Boss"
		if not boss:
			var roll := _rng.randf()
			tier = Actors.tier_for_room(roll, _state.room, _settings, gradual_difficulty)
		var enemy := Actors.enemy(_combat._pick(_settings.AllowedEnemyTypes), tier, _state.room, _settings, _rng, gradual_difficulty)
		if boss:
			enemy.max_hp *= _state.heroes.size()
			enemy.hp = enemy.max_hp
			enemy.damage_min *= _state.heroes.size()
			enemy.damage_max *= _state.heroes.size()
		_state.enemies.append(enemy)
	_record("Salle %d · %d adversaire(s)." % [_state.room, count])
	_new_round(false)


func _defeat(index: int) -> void:
	var enemy: Dictionary = _state.enemies[index]
	_state.gold_loot += int(enemy.score)
	_state.score += int(enemy.score)
	_state.kills += 1
	if index < _positions.size():
		_positions.remove_at(index)
	_state.corpse = enemy.duplicate(true)
	_state.enemies.remove_at(index)
	_record("%s succombe." % enemy.name)
	if _rng.randf() < 0.7:
		_state.loot.append(Items.roll_loot(_rng, _state.room, weapon_variants))


func _event(player: String, ally: Dictionary = {}) -> void:
	var event: Dictionary = _combat.events.back()
	event.player = player
	if not ally.is_empty():
		event.ally = true
		event.ally_actor = ally.duplicate(true)
	events.append(event)


func _ally_turn(entry: Dictionary) -> void:
	if entry.ally.is_empty() or _state.enemies.is_empty():
		return
	var ally: Dictionary = entry.ally
	if ally.stunned:
		ally.stunned = false
	else:
		_combat.events.clear()
		_combat._strike(ally, _state.enemies[0], true, _positions[0])
		_event(entry.id, ally)
		if _state.enemies[0].hp == 0:
			_defeat(0)
	ally.turns_left -= 1
	if ally.turns_left <= 0:
		entry.ally = {}


func _finish_hero_turn() -> void:
	if _state.enemies.is_empty():
		if classic_economy:
			var count: int = _state.heroes.size()
			var quotient: int = _state.gold_loot / count
			var remainder: int = _state.gold_loot % count
			for i in count:
				_state.gold_shares[_state.heroes[i].id] = quotient + int(i < remainder)
		else:
			_state.common_gold += _state.gold_loot
			_state.gold_loot = 0
		_state.phase = "cleared"
		_state.active_id = ""
		_pending.clear()
		_state.corpse = {}
		for entry in _state.heroes:
			entry.ally = {}
		if not legacy:
			prepare_loot()
		_record("Salle sécurisée.")
		return
	_pending.pop_front()
	if _pending.is_empty():
		_enemy_round()
		if _state.phase == "fight":
			_new_round(true)
	else:
		_state.active_id = _pending[0]


func _new_round(allow_stun_skip: bool) -> void:
	_pending.clear()
	for entry in _living():
		if allow_stun_skip and entry.hero.stunned:
			entry.hero.stunned = false
			_record("%s passe son tour." % entry.hero.name)
		else:
			entry.hero.stunned = false
			_pending.append(entry.id)
	if _pending.is_empty():
		_enemy_round()
		if _state.phase != "fight":
			return
		# Une équipe entièrement étourdie ne peut bloquer le serveur indéfiniment.
		_new_round(false)
	else:
		_state.active_id = _pending[0]


func _enemy_round() -> void:
	for i in _state.enemies.size():
		var enemy: Dictionary = _state.enemies[i]
		if enemy.stunned:
			enemy.stunned = false
			_record("%s passe son tour." % enemy.name)
			continue
		for chain in Adventure.MAX_CHAIN + 1:
			var living := _living()
			if living.is_empty():
				break
			var entry: Dictionary = living[_rng.randi_range(0, living.size() - 1)]
			var target := Items.stats(entry)
			_combat.events.clear()
			_combat._strike(enemy, target, false, _positions[i])
			_event(entry.id)
			entry.hero.hp = target.hp
			entry.hero.stunned = target.stunned
			if not _combat._extra_turn(enemy, false, chain):
				break
	if _living().is_empty():
		_state.phase = "dead"
		_state.active_id = ""
		_pending.clear()
		_state.gold_loot = 0
		_finish_gold()
		_record("Le groupe a succombé.")


func _finish_gold() -> void:
	if classic_economy:
		return
	var count: int = _state.heroes.size()
	var share: int = _state.common_gold / count
	var remainder: int = _state.common_gold % count
	_state.gold_shares.clear()
	for member in _state.heroes:
		_state.gold_shares[member.id] = share + (remainder if member.id == _state.host else 0)


func migrate_common_economy() -> void:
	for member in _state.heroes:
		if not member.inventory.is_empty():
			_state.shared.append_array(member.inventory)
			member.inventory.clear()
			member.inventory_revision += 1
			_state.shared_revision += 1
	classic_economy = false
	_state.gold_shares.clear()
	if _state.phase == "cleared":
		# Cette salle a déjà été créditée sous les anciennes règles.
		_state.gold_loot = 0
		_state.recent_loot = _state.loot.duplicate()
		_collect(true)
