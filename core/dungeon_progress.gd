extends RefCounted

const Dungeons = preload("res://core/dungeons.gd")

var path := ""
var runs := {}
var _loaded := false


func load_account(directory: String, account_id: String) -> String:
	path = ""
	runs = {}
	_loaded = false
	if account_id.is_empty() or not account_id.is_valid_filename() or account_id in [".", ".."]:
		return "Identifiant de compte invalide pour la progression locale."
	path = directory.path_join(account_id + ".json")
	if not FileAccess.file_exists(path):
		_loaded = true
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return "Impossible de lire la progression locale."
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return "Progression locale illisible ; le fichier existant a été conservé."
	var data: Variant = json.data
	if not data is Dictionary or data.get("version") != 1 or not data.get("runs") is Dictionary:
		return "Progression locale illisible ; le fichier existant a été conservé."
	for run_id in data.runs:
		var run: Variant = data.runs[run_id]
		if not run_id is String or run_id.is_empty() or not run is Dictionary \
				or run.get("dungeon") not in Dungeons.IDS or not run.get("kills") is Dictionary \
				or not run.get("completed") is bool or not run.get("flawless") is bool:
			return "Progression locale illisible ; le fichier existant a été conservé."
		if run.dungeon == "H01" and run.completed:
			return "Progression locale illisible ; le fichier existant a été conservé."
		if run.has("treasureGold") and not _valid_count(run.treasureGold):
			return "Progression locale illisible ; le fichier existant a été conservé."
		for enemy in run.kills:
			if enemy not in Dungeons.ENEMIES or not _valid_count(run.kills[enemy]):
				return "Progression locale illisible ; le fichier existant a été conservé."
	runs = data.runs
	_loaded = true
	return ""


func summary() -> Dictionary:
	var result := {"completed": {}, "kills": {}, "flawlessExpeditions": 0, "treasureGold": 0}
	for run in runs.values():
		result.treasureGold += int(run.get("treasureGold", 0))
		for enemy in run.kills:
			result.kills[enemy] = int(result.kills.get(enemy, 0)) + int(run.kills[enemy])
		if run.completed:
			result.completed[run.dungeon] = true
		if run.flawless:
			result.flawlessExpeditions += 1
	return result


func record(match_id: String, dungeon_id: String, state: Dictionary, user_id: String, treasure_gold := -1) -> String:
	if not _loaded:
		return "Impossible d'enregistrer : progression locale non chargée."
	if state.get("phase") == "selection":
		return ""
	if path.is_empty() or match_id.is_empty() or dungeon_id not in Dungeons.IDS or not state.get("players") is Array:
		return "Impossible d'enregistrer la progression : expédition invalide."
	var player := {}
	var all_alive: bool = state.players.size() == 4
	for member in state.players:
		if not member is Dictionary or not member.get("dead") is bool:
			return "Impossible d'enregistrer la progression : joueur invalide."
		if member.dead:
			all_alive = false
		if member.get("userId") == user_id:
			player = member
	if player.is_empty() or not player.get("kills", {}) is Dictionary:
		return "Impossible d'enregistrer la progression : joueur introuvable."
	var previous: Dictionary = runs.get(match_id, {})
	if not previous.is_empty() and previous.dungeon != dungeon_id:
		return "Impossible d'enregistrer la progression : donjon incohérent."
	if treasure_gold >= 0 and (state.get("phase") != "ended" or
			(previous.has("treasureGold") and int(previous.treasureGold) != treasure_gold)):
		return "Impossible d'enregistrer la progression : récompense incohérente."
	var kills: Dictionary = previous.get("kills", {}).duplicate()
	for enemy in player.get("kills", {}):
		var count: Variant = player.kills[enemy]
		if enemy not in Dungeons.ENEMIES or not _valid_count(count):
			return "Impossible d'enregistrer la progression : compteur invalide."
		kills[enemy] = maxi(int(kills.get(enemy, 0)), int(count))
	var victory: bool = state.get("phase") == "ended" and state.get("endReason") == "victory"
	if victory and dungeon_id == "H01":
		return "Impossible d'enregistrer une victoire dans un donjon infini."
	var ended_safely: bool = state.get("phase") == "ended" and state.get("endReason") in ["victory", "extracted"]
	var updated := {
		"dungeon": dungeon_id, "kills": kills,
		"completed": bool(previous.get("completed", false)) or (victory and not player.dead),
		"flawless": bool(previous.get("flawless", false)) or (ended_safely and all_alive),
	}
	if treasure_gold >= 0:
		updated.treasureGold = treasure_gold
	elif previous.has("treasureGold"):
		updated.treasureGold = previous.treasureGold
	if updated == previous or (previous.is_empty() and kills.is_empty() and not victory and not ended_safely):
		return ""
	var next := runs.duplicate(true)
	next[match_id] = updated
	var error := _write(next)
	if error.is_empty():
		runs = next
	return error


func _write(next: Dictionary) -> String:
	var directory := ProjectSettings.globalize_path(path.get_base_dir())
	if DirAccess.make_dir_recursive_absolute(directory) != OK:
		return "Impossible de créer le dossier de progression locale."
	var temporary := path + ".tmp-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return "Impossible d'écrire la progression locale."
	file.store_string(JSON.stringify({"version": 1, "runs": next}))
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return "Impossible d'écrire la progression locale."
	error = DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary), ProjectSettings.globalize_path(path))
	if error != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return "Impossible de remplacer la progression locale."
	return ""


static func _valid_count(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) \
		and float(value) >= 0 and float(value) == floorf(float(value))
