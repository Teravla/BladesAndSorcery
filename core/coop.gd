extends RefCounted
## Moteur côté serveur : l'appelant authentifie l'identifiant et sérialise les appels.
## Une action de combat par héros vivant, puis une riposte de chaque ennemi.
## Les héros morts restent morts ; la fuite coûte 3 PV à chaque survivant.
## En salle sécurisée, claim(index) et equip(index, slot facultatif) ne coûtent
## pas de tour. Les cases réclamées restent nulles jusqu'à next_room.
## La progression abandonne le butin restant ; next_room clôt la dernière salle.
## Le serveur externe suspend les appels durant une déconnexion et doit protéger
## cette instance, ses options et son RNG contre les accès directs des clients.

const Actors = preload("res://core/actors.gd")
const Items = preload("res://core/items.gd")
const Adventure = preload("res://core/adventure.gd")
const Store = preload("res://core/store.gd")

var _rng := RandomNumberGenerator.new()
var _combat = Adventure.new()
var _state: Dictionary = {}
var _settings: Dictionary = {}
var _pending: Array = []


func start(players: Array, options: Dictionary) -> bool:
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
		ids[player.id] = true
	_settings = Store.new()._normalize(options, Store.GAMEPLAY)
	_combat.settings = _settings
	_combat.rng = _rng
	_state = {
		"room": 0, "max_rooms": _settings.MaxRooms, "phase": "fight",
		"dungeon": "", "description": "", "background": "", "enemies": [],
		"heroes": [], "loot": [], "active_id": "", "log": [], "turn": 0,
		"corpse": {}, "gold_loot": 0, "gold_shares": {},
	}
	_combat.state = {"log": _state.log}
	_state.dungeon = _combat._dungeon_name()
	for player in players:
		var entry := {
			"id": player.id,
			"hero": Actors.hero(player.name.strip_edges(), player.kind, player.personality, _settings),
			"equipment": Items.starting_equipment(player.kind, player.artifact),
			"inventory": [], "inventory_revision": 0, "potion_used": false, "ally": {},
		}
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
	if entry.is_empty() or entry.hero.hp <= 0:
		return false
	var action: String = command.type
	if action == "claim":
		if _state.phase != "cleared" or not _valid_index(command.get("index"), _state.loot.size()):
			return false
		var index := int(command.index)
		if _state.loot[index] == null:
			return false
		entry.inventory.append(_state.loot[index])
		entry.inventory_revision += 1
		_state.loot[index] = null
		_record("%s prend un objet." % entry.hero.name)
		return true
	if action == "equip":
		if _state.phase != "cleared" or not _valid_index(command.get("index"), entry.inventory.size()) \
				or not command.get("slot", "") is String:
			return false
		if not Items.equip(entry, int(command.index), command.get("slot", "")):
			return false
		entry.inventory_revision += 1
		_record("%s change son équipement." % entry.hero.name)
		return true
	if action == "next_room":
		if _state.phase != "cleared":
			return false
		if _state.room == _state.max_rooms:
			_state.phase = "victory"
			_state.active_id = ""
			_record("Le groupe a conquis le donjon.")
		else:
			_enter_room()
		return true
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
			_combat._strike(hero, enemy, true, index)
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
		"escape":
			if _state.room >= _state.max_rooms:
				return false
			_state.turn += 1
			for member in _state.heroes:
				if member.hero.hp > 0:
					member.hero.hp = maxi(0, member.hero.hp - Adventure.ESCAPE_COST)
			_record("Le groupe fuit et abandonne le butin.")
			if _living().is_empty():
				_state.phase = "dead"
				_state.active_id = ""
				_state.gold_loot = 0
			else:
				_enter_room()
			return true
	return false


## Utilisé uniquement par le serveur ; aucun prix ou propriétaire fourni par le client.
func sale_quote(player_id: String, index: Variant, revision: Variant) -> Dictionary:
	var entry := _find_hero(player_id)
	if _state.get("phase") != "cleared" or entry.is_empty() or entry.hero.hp <= 0 \
			or not _valid_index(index, entry.inventory.size()) \
			or not (revision is int or revision is float) or not is_finite(revision) \
			or revision != entry.inventory_revision:
		return {}
	var item_id: Variant = entry.inventory[int(index)]
	if not item_id is String or not Items.has_item(item_id):
		return {}
	return {"index": int(index), "revision": int(revision), "item": item_id,
		"value": int(Items.item(item_id).value)}


func complete_sale(player_id: String, quote: Dictionary) -> bool:
	var current := sale_quote(player_id, quote.index, quote.revision)
	if current != quote:
		return false
	var entry := _find_hero(player_id)
	entry.inventory.remove_at(quote.index)
	entry.inventory_revision += 1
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
	_state.phase = "fight"
	_state.background = _combat._pick(Adventure.ROOMS.keys())
	_state.description = Adventure.ROOMS[_state.background]
	_state.enemies = []
	_state.loot = []
	_state.gold_loot = 0
	_state.gold_shares = {}
	_state.corpse = {}
	for entry in _state.heroes:
		entry.potion_used = false
		entry.ally = {}
		entry.hero.stunned = false
	var boss := _rng.randf() < 0.1
	var count: int = 1 if boss else _rng.randi_range(1, 3) * _state.heroes.size()
	for i in count:
		var tier := "Boss"
		if not boss:
			var roll := _rng.randf()
			tier = "Weak" if roll < 0.3 else ("Standard" if roll < 0.8 else "Strong")
		var enemy := Actors.enemy(_combat._pick(_settings.AllowedEnemyTypes), tier, _state.room, _settings, _rng)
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
	_state.corpse = enemy.duplicate(true)
	_state.enemies.remove_at(index)
	_record("%s succombe." % enemy.name)
	if _rng.randf() < 0.7:
		_state.loot.append(Items.roll_loot(_rng))


func _ally_turn(entry: Dictionary) -> void:
	if entry.ally.is_empty() or _state.enemies.is_empty():
		return
	var ally: Dictionary = entry.ally
	if ally.stunned:
		ally.stunned = false
	else:
		_combat.events.clear()
		_combat._strike(ally, _state.enemies[0], true, 0)
		if _state.enemies[0].hp == 0:
			_defeat(0)
	ally.turns_left -= 1
	if ally.turns_left <= 0:
		entry.ally = {}


func _finish_hero_turn() -> void:
	if _state.enemies.is_empty():
		var count: int = _state.heroes.size()
		var quotient: int = _state.gold_loot / count
		var remainder: int = _state.gold_loot % count
		for i in count:
			_state.gold_shares[_state.heroes[i].id] = quotient + int(i < remainder)
		_state.phase = "cleared"
		_state.active_id = ""
		_pending.clear()
		_state.corpse = {}
		for entry in _state.heroes:
			entry.ally = {}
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
	for enemy in _state.enemies:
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
			_combat._strike(enemy, target, false, 0)
			entry.hero.hp = target.hp
			entry.hero.stunned = target.stunned
			if not _combat._extra_turn(enemy, false, chain):
				break
	if _living().is_empty():
		_state.phase = "dead"
		_state.active_id = ""
		_pending.clear()
		_record("Le groupe a succombé.")
