extends RefCounted
## Chaque participant rejoue les mêmes commandes avec la même graine.
## Aucun état de combat, prix ou montant n'est accepté depuis le réseau.

const Coop = preload("res://core/coop.gd")
const Store = preload("res://core/store.gd")
const Skills = preload("res://core/skills.gd")
const ACTIONS := ["attack", "ability", "escape", "claim", "equip", "sell", "next_room", "unequip", "swap",
	"agree", "cancel_escape", "pick", "confirm_loot", "deposit", "withdraw", "equip_shared", "unequip_shared", "depart", "revive",
	"ready", "unready", "skill"]

var engine := Coop.new()
var data := {}
var state := {}
var digest := ""


static func valid_hero(hero: Variant, progress: Variant = null) -> bool:
	if not hero is Dictionary or hero.size() not in [4, 5] or not hero.get("name") is String \
			or hero.name.strip_edges().is_empty() or hero.name.length() > 20 or "\n" in hero.name:
		return false
	for category in Store.UNLOCK_ORDER:
		var order: Array = Store.UNLOCK_ORDER[category]
		var index := order.find(hero.get(category))
		if index < 0:
			return false
		if progress != null and not Store.profile_choice_unlocked(category, hero[category], progress):
			return false
	if hero.size() == 5 and not hero.has("skills"):
		return false
	var tree: Variant = hero.get("skills", {})
	if not Skills.valid_tree(hero.kind, tree, 200):
		return false
	if progress != null:
		var owned: Dictionary = progress.get("skill_trees", {}).get(hero.kind, {})
		for id in tree:
			if int(tree[id]) > int(owned.get(id, 0)):
				return false
	return true


static func valid_party(party: Variant) -> bool:
	if not party is Array or party.is_empty() or party.size() > 4:
		return false
	var ids := {}
	var names := {}
	for p in party:
		if not p is Dictionary or p.size() != 3 or not p.get("uid") is String or p.uid.length() != 36 \
				or not p.get("name") is String or p.name.is_empty() or p.name.length() > 32 \
				or ids.has(p.uid) or names.has(p.name) or not valid_hero(p.get("hero")):
			return false
		ids[p.uid] = true
		names[p.name] = true
	return true


func start(code: String, party: Array, shared_seed: int, gradual_difficulty := true, weapon_variants := true) -> bool:
	if not valid_party(party) or party.size() < 2:
		return false
	var heroes := []
	for p in party:
		var hero: Dictionary = p.hero.duplicate()
		hero.id = p.name
		heroes.append(hero)
	engine.legacy = false
	engine.manual_loot = false
	engine.classic_economy = false
	engine.require_ready = true
	engine.gradual_difficulty = gradual_difficulty
	engine.weapon_variants = weapon_variants
	if not engine.start(heroes, Store.GAMEPLAY, shared_seed):
		return false
	data = {"code": code, "party": party.duplicate(true), "seed": shared_seed, "moves": [],
		"legacy_moves": 0, "manual_loot_moves": 0, "common_moves": 0, "ready_moves": 0,
		"difficulty_moves": 0, "initial_gradual": gradual_difficulty,
		"variant_moves": 0, "initial_variants": weapon_variants,
		"host": party[0].name, "active": party.map(func(p): return p.name)}
	state = engine.snapshot()
	digest = JSON.stringify(state).sha256_text()
	return true


func restore(saved: Dictionary) -> bool:
	if not saved.get("code") is String or not saved.get("party") is Array or not saved.get("moves") is Array \
			or not (saved.get("seed") is float or saved.get("seed") is int):
		return false
	var difficulty_count := int(saved.get("difficulty_moves", saved.moves.size()))
	var initial_gradual: Variant = saved.get("initial_gradual", false)
	var variant_count := int(saved.get("variant_moves", saved.moves.size()))
	var initial_variants: Variant = saved.get("initial_variants", false)
	if difficulty_count < 0 or not initial_gradual is bool or variant_count < 0 or not initial_variants is bool:
		return false
	if not start(saved.code, saved.party, int(saved.seed), initial_gradual, initial_variants):
		return false
	# Les anciens journaux ont une fuite immédiate et des prises individuelles.
	var old_count := int(saved.get("legacy_moves", saved.moves.size()))
	if old_count < 0:
		return false
	var manual_count := int(saved.get("manual_loot_moves", saved.moves.size()))
	if manual_count < old_count:
		return false
	var common_count := int(saved.get("common_moves", saved.moves.size()))
	if common_count < manual_count:
		return false
	var ready_count := int(saved.get("ready_moves", saved.moves.size()))
	if ready_count < 0:
		return false
	data.legacy_moves = old_count
	data.manual_loot_moves = manual_count
	data.common_moves = common_count
	data.ready_moves = ready_count
	data.difficulty_moves = difficulty_count
	data.variant_moves = variant_count
	engine.classic_economy = common_count > 0
	for i in saved.moves.size():
		engine.legacy = i < old_count
		engine.manual_loot = i < manual_count
		engine.require_ready = i >= ready_count
		engine.gradual_difficulty = i >= difficulty_count
		engine.weapon_variants = i >= variant_count
		if not apply(saved.moves[i]):
			return false
		if i + 1 == old_count:
			engine.legacy = false
			engine.prepare_loot()
			state = engine.snapshot()
		if i + 1 == manual_count:
			engine.manual_loot = false
			if engine.collect_short_loot():
				state = engine.snapshot()
		if i + 1 == common_count:
			engine.migrate_common_economy()
			state = engine.snapshot()
	engine.legacy = saved.moves.size() < old_count
	engine.manual_loot = saved.moves.size() < manual_count
	engine.require_ready = saved.moves.size() >= ready_count
	engine.gradual_difficulty = saved.moves.size() >= difficulty_count
	engine.weapon_variants = saved.moves.size() >= variant_count
	digest = JSON.stringify(state).sha256_text()
	return true


func members() -> Array:
	var result := []
	for p in data.party:
		if p.name == state.host:
			result.push_front(p)
		elif p.name in data.active:
			result.append(p)
	return result


func finished() -> bool:
	return state.get("phase") in ["dead", "victory"]


func encode(actor: String, command: Dictionary) -> Array:
	var action := ACTIONS.find(command.get("type"))
	if action < 0 or command.type == "claim" or (command.type == "sell" and command.get("game") != data.code):
		return []
	for i in data.party.size():
		if data.party[i].uid == actor:
			if command.type == "swap":
				return [i, action, -1, command.get("slot", ""), command.get("revision", -1), command.get("target", "")]
			return [i, action, command.get("index", -1), command.get("slot", ""), command.get("revision", -1)]
	return []


func apply(move: Variant, profile: Dictionary = {}, username := "") -> bool:
	if not move is Array or move.size() not in [5, 6] or not move[3] is String or move[3].length() > 24:
		return false
	for i in [0, 1, 2, 4]:
		var n: Variant = move[i]
		if not (n is int or n is float) or not is_finite(n) or n != floor(n) or n < -1 or n > 1000000:
			return false
	if move[0] < 0 or move[0] >= data.party.size() or move[1] < 0 or move[1] >= ACTIONS.size():
		return false
	var player: String = data.party[int(move[0])].name
	var action: String = ACTIONS[int(move[1])]
	var was_classic: bool = engine.classic_economy
	if action == "swap":
		if move.size() != 6 or not move[5] is String or move[5].length() > 24:
			return false
	elif move.size() != 5:
		return false
	var gold := 0
	if action == "sell":
		var quote := engine.sale_quote(player, move[2], move[4])
		if quote.is_empty() or not engine.complete_sale(player, quote):
			return false
		if engine.classic_economy and username == player:
			gold = quote.value
	elif not engine.act(player, {"type": action, "index": int(move[2]), "slot": move[3], "revision": int(move[4]),
			"target": move[5] if action == "swap" else ""}):
		return false
	var previous: String = state.phase
	state = engine.snapshot()
	var completed_state := state
	data.moves.append(move)
	if data.moves.size() == data.ready_moves:
		engine.require_ready = true
	if data.moves.size() == data.difficulty_moves:
		engine.gradual_difficulty = true
	if data.moves.size() == data.variant_moves:
		engine.weapon_variants = true
	if action == "depart":
		data.host = state.host
		data.active = state.heroes.map(func(member): return member.id)
	if not profile.is_empty() and data.moves.size() == data.legacy_moves and engine.legacy:
		engine.legacy = false
		engine.prepare_loot()
		state = engine.snapshot()
	if not profile.is_empty() and data.moves.size() == data.manual_loot_moves and engine.manual_loot:
		engine.manual_loot = false
		if engine.collect_short_loot():
			state = engine.snapshot()
	if not profile.is_empty() and was_classic and data.moves.size() == data.common_moves:
		engine.migrate_common_economy()
		state = engine.snapshot()
	if profile.is_empty():
		return true # Reprise sans recréditer le butin ni les résultats.
	digest = JSON.stringify(state).sha256_text()
	if previous == "fight" and completed_state.phase == "cleared":
		for p in data.party:
			if p.name == username and username in data.active:
				if not profile.has("skill_records"):
					profile.skill_records = {}
				profile.skill_records[p.hero.kind] = maxi(int(profile.skill_records.get(p.hero.kind, 0)), int(completed_state.room))
				break
	if was_classic and previous == "fight" and state.phase == "cleared":
		gold = int(completed_state.gold_shares.get(username, 0))
	elif not was_classic and finished() and previous not in ["dead", "victory"]:
		gold = int(state.gold_shares.get(username, 0))
	profile.wallet = int(profile.wallet) + gold
	if finished():
		profile.games += 1
		profile.wins += int(state.phase == "victory")
		profile.best_floor = maxi(int(profile.best_floor), state.room)
		for p in data.party:
			if p.name == username and state.room >= 30:
				for category in Store.UNLOCK_ORDER:
					var key: String = category + "_" + p.hero[category]
					profile.earned[key] = int(profile.earned.get(key, 0)) + 1
	return true
