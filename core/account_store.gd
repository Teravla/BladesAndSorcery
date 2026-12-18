extends "res://core/store.gd"
## Les préférences restent locales. Seul un compte authentifié possède des aventures.

signal sync_changed
var session
var syncing := false
var sync_failed := false
var _pending := {}
var _dirty := false
var _local_name := ""
const Skills = preload("res://core/skills.gd")


func load_settings() -> void:
	super.load_settings()
	_local_name = player_name
	player_name = "Invité"


func attach(client) -> void:
	session = client
	player_name = client.profile.get("display_name", client.username)
	client.profile.get_or_add("solo", {})
	_pending = {}
	_dirty = false
	sync_failed = false
	sync_changed.emit()


func detach() -> void:
	session = null
	player_name = "Invité"
	_pending = {}
	_dirty = false
	sync_failed = false
	sync_changed.emit()


func is_guest() -> bool:
	return session == null


func save_settings() -> bool:
	var display := player_name
	if not _local_name.is_empty():
		player_name = _local_name
	var ok := super.save_settings()
	player_name = display
	if ok and not is_guest() and session.profile.get("display_name", session.username) != display:
		session.profile.display_name = display
		_queue_sync()
	return ok


func gold() -> int:
	return 0 if is_guest() else int(session.profile.wallet)


func starting_choice(category: String) -> String:
	return DEFAULT_STARTERS[category] if is_guest() else session.profile.get("starters", DEFAULT_STARTERS).get(category, DEFAULT_STARTERS[category])


func skill_record(kind: String) -> int:
	return 0 if is_guest() else int(session.profile.get("skill_records", {}).get(kind, 0))


func skill_tree(kind: String) -> Dictionary:
	return {} if is_guest() else session.profile.get("skill_trees", {}).get(kind, {}).duplicate(true)


func learn_skill(kind: String, id: String) -> bool:
	if is_guest() or sync_failed or syncing:
		return false
	var tree := skill_tree(kind)
	if not Skills.can_learn(kind, tree, skill_record(kind), id):
		return false
	tree[id] = int(tree.get(id, 0)) + 1
	session.profile.get_or_add("skill_trees", {})[kind] = tree
	_queue_sync()
	return true


func unlock_progress(category: String, id: String) -> int:
	var order: Array = UNLOCK_ORDER[category]
	var index := order.find(id)
	if is_guest() or index < 0 or id == starting_choice(category):
		return 0
	return mini(2, int(session.profile.earned.get(category + "_" + order[posmod(index - 1, order.size())], 0)))


func saves() -> Array:
	if is_guest():
		return []
	var games: Array = session.adventures.values().duplicate(true)
	games.sort_custom(func(a, b): return a.updated_unix > b.updated_unix)
	return games


func save(state: Dictionary) -> bool:
	_game_written = false
	if is_guest() or not Adventure.is_valid(state):
		return false
	var id: String = state.get("id", "")
	if id.is_empty():
		id = Crypto.new().generate_random_bytes(16).hex_encode()
	elif not session.adventures.has(id):
		return false
	var now := Time.get_datetime_string_from_system(false, true)
	state.merge({"id": id, "created_at": state.get("created_at", now), "updated_at": now,
		"updated_unix": Time.get_unix_time_from_system()}, true)
	var profile: Dictionary = session.profile
	var previous: Dictionary = session.adventures.get(id, {})
	if not state.get("creative", false):
		profile.best_floor = maxi(int(profile.best_floor), int(state.room))
		if state.phase in ["cleared", "victory"]:
			var records: Dictionary = profile.get_or_add("skill_records", {})
			records[state.hero.kind] = maxi(int(records.get(state.hero.kind, 0)), int(state.room))
		var delta := int(state.get("gold_earned", 0)) - int(previous.get("gold_earned", 0))
		profile.wallet = int(profile.wallet) + maxi(0, delta)
		if state.room >= 30 and previous.get("room", 0) < 30:
			for category in UNLOCK_ORDER:
				var choice: String = state.starting_artifact if category == "artifact" else state.hero[category]
				var key := str(category) + "_" + choice
				profile.earned[key] = int(profile.earned.get(key, 0)) + 1
		if state.phase in ["dead", "victory"] and previous.get("phase") not in ["dead", "victory"]:
			profile.games += 1
			profile.wins += int(state.phase == "victory")
	session.adventures[id] = state.duplicate(true)
	profile.solo[id] = state.updated_unix
	_pending[id] = session.adventures[id]
	_game_written = true
	_queue_sync()
	return true


func erase(game: Dictionary) -> bool:
	if is_guest() or not session.adventures.erase(game.id):
		return false
	session.profile.solo.erase(game.id)
	_pending[game.id] = {}
	_queue_sync()
	return true


func _queue_sync() -> void:
	_dirty = true
	if not syncing:
		flush()


func flush() -> bool:
	while syncing:
		await sync_changed
	if not _dirty:
		return true
	syncing = true
	sync_failed = false
	sync_changed.emit()
	while _dirty:
		_dirty = false
		var batch := _pending
		_pending = {}
		# La révision change même si deux tours ont les mêmes statistiques.
		session.profile.revision = Crypto.new().generate_random_bytes(12).hex_encode()
		if not await session.save_profile(batch):
			_pending.merge(batch, false)
			_dirty = true
			sync_failed = true
			break
	syncing = false
	sync_changed.emit()
	return not sync_failed
