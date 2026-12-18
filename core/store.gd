extends RefCounted

## Profil local, préférences et une sauvegarde par aventure.
const Adventure = preload("res://core/adventure.gd")
const Actors = preload("res://core/actors.gd")
const Items = preload("res://core/items.gd")
const VERSION := 1
const SAVE_FOLDERS := ["player", "user1", "user2", "admin"]
const ENEMIES := ["Assassin", "Goblin", "Lich", "Slime", "Succubus", "Wolf"]
const FONT_SIZES := {"small": "Petite", "medium": "Normale", "large": "Grande", "xl": "Très grande"}
const FONTS := {"rpg-font": "Originale", "serif": "Avec empattements", "sans-serif": "Sans empattements"}
const RESOLUTIONS := {
	"960x600": "960 × 600", "1152x720": "1152 × 720", "1280x800": "1280 × 800",
	"1440x900": "1440 × 900", "1920x1080": "1920 × 1080", "3440x1440": "3440 × 1440",
}
const TEXTURE_FILTERS := {"original": "Originale", "nearest": "Nette (pixels)", "linear": "Lissée"}
const UNLOCK_ORDER := {
	"kind": ["Warrior", "Rogue", "Sorcerer", "Alchemist", "Archer", "Necromancer"],
	"personality": ["Standard", "Brave", "Cautious", "Curious", "Greedy", "Impulsive"],
	"artifact": ["RingOfVigor", "CharmOfFocus", "PebbleOfWind", "AshBomb", "HeavyRing",
		"WetStone", "SteadyBand", "RingOfBlades", "OakLeafTalisman"],
}
const DEFAULT_STARTERS := {"kind": "Warrior", "personality": "Standard", "artifact": "RingOfVigor"}
const ACCESS := {
	"MasterVolume": 100, "MusicVolume": 100, "SfxVolume": 100,
	"FontSize": "medium", "FontFamily": "rpg-font", "HighContrast": false,
	"DisableTransparency": false, "LargeUi": false, "EasyDragDrop": false,
	"Fullscreen": false, "DisableAnimations": false, "Resolution": "1152x720",
	"TextureFilter": "original", "VisualEffects": true,
}
const GAMEPLAY := {
	"SaveCharacterStatsAfterFightIfHeroAttack": true,
	"SaveCharacterStatsAfterFightIfEnemyAttack": true,
	"EnableRoomScaling": true, "EnableExtraTurns": true,
	"EnableHeroChainAttacks": true, "EnableEnemyChainAttacks": true,
	"MaxRooms": 200, "DangerLimit": 200, "AllowedEnemyTypes": ENEMIES,
	"GlobalHeroTurnChance": 0.0, "GlobalHeroExtraAttackChance": 0.0,
	"GlobalEnemyExtraAttackChance": 0.0, "GlobalDamageResistanceModifier": 0.0,
	"GlobalHeroHPModifier": 1.0, "GlobalEnemyHPModifier": 1.0,
	"GlobalHeroRegenValueModifier": 0, "GlobalEnemyRegenValueModifier": 0,
	"GlobalHeroRegenChanceModifier": 0.0, "GlobalEnemyRegenChanceModifier": 0.0,
	"GlobalHeroDamageMultiplier": 1.0, "GlobalEnemyDamageMultiplier": 1.0,
	"GlobalHeroAccuracyModifier": 0.0, "GlobalEnemyAccuracyModifier": 0.0,
	"GlobalHeroSoakBonus": 0, "GlobalEnemySoakBonus": 0,
	"GlobalHeroDodgeModifier": 0.0, "GlobalEnemyDodgeModifier": 0.0,
	"GlobalHeroCritChanceModifier": 0.0, "GlobalEnemyCritChanceModifier": 0.0,
	"GlobalHeroCritValue": 1.5, "GlobalEnemyCritValue": 1.5,
	"HeroSpriteScaleWidth": 1.0, "HeroSpriteScaleHeight": 1.0,
	"EnemySpriteScaleWidth": 1.0, "EnemySpriteScaleHeight": 1.0,
}

var settings := GAMEPLAY.duplicate(true)
var access := ACCESS.duplicate(true)
var creative_mode := false
var tutorial_offered := false
var player_name := "Aventurier"
var _locked: Array = []
var _progress := {}
var _progress_dirty := false
var _gold_ledger := {}
var _gold_dirty := false
var _gold_error := false
var _game_written := false
var _directory: String


func _init(directory: String = "user://") -> void:
	_directory = ProjectSettings.globalize_path(directory)


## Bornes communes aux curseurs et à la validation à la lecture.
static func limits(key: String) -> Array:
	if key.ends_with("Volume"):
		return [0, 100, 1]
	if key in ["MaxRooms", "DangerLimit"]:
		return [1, 200, 1]
	if key.contains("SpriteScale"):
		return [0.2, 3.0, 0.01]
	if key.ends_with("HPModifier") or key.ends_with("DamageMultiplier"):
		return [0.1, 3.0, 0.1]
	if key.ends_with("CritValue"):
		return [1.0, 3.0, 0.1]
	if key.ends_with("SoakBonus") or key.ends_with("RegenValueModifier"):
		return [0, 20, 1]
	if key.ends_with("Chance"):
		return [0.0, 1.0, 0.01]
	return [-1.0, 1.0, 0.05]


func _normalize(source: Dictionary, defaults: Dictionary) -> Dictionary:
	var result := defaults.duplicate(true)
	for key in defaults:
		var value: Variant = source.get(key)
		if value == null:
			continue
		match typeof(defaults[key]):
			TYPE_BOOL:
				if value is bool:
					result[key] = value
			TYPE_ARRAY:
				if value is Array:
					# L'ordre des types influe sur le tirage après une reprise.
					var allowed := []
					for kind in value:
						if kind in ENEMIES and kind not in allowed:
							allowed.append(kind)
					if not allowed.is_empty():
						result[key] = allowed
			TYPE_STRING:
				var choices: Dictionary = {
					"FontFamily": FONTS, "FontSize": FONT_SIZES,
					"Resolution": RESOLUTIONS, "TextureFilter": TEXTURE_FILTERS,
				}.get(key, {})
				if value is String and value in choices:
					result[key] = value
			TYPE_INT, TYPE_FLOAT:
				if (value is float or value is int) and is_finite(value):
					var bounds := limits(key)
					var number := clampf(value, bounds[0], bounds[1])
					if defaults[key] is int:
						result[key] = roundi(number)
					else:
						result[key] = number
	return result


func load_settings() -> void:
	var saved := _load(_directory.path_join("settings.json"))
	settings = _normalize(saved.get("settings", {}), GAMEPLAY)
	access = _normalize(saved.get("access", {}), ACCESS)
	creative_mode = saved.get("creative_mode", false) == true
	tutorial_offered = saved.get("tutorial_offered", false) == true
	# Les anciennes préférences plafonnaient par défaut la progression à 10.
	if not saved.has("player_name") and settings.DangerLimit == 10:
		settings.DangerLimit = 200
	player_name = "Aventurier"
	if saved.get("player_name") is String and not saved.player_name.strip_edges().is_empty():
		player_name = saved.player_name.strip_edges().left(20)
	_locked.clear()
	if saved.get("locked") is Array:
		for key in saved.locked:
			if key is String and (key.count("/") == 1 or key.begins_with("user1/")):
				_locked.append(key.trim_prefix("user1/"))
	_progress.clear()
	_progress_dirty = false
	_gold_ledger.clear()
	_gold_dirty = false
	_gold_error = false
	var ledger: Variant = saved.get("gold_ledger", {})
	if not ledger is Dictionary:
		_gold_error = true
	else:
		for id in ledger:
			var amount: Variant = ledger[id]
			if not id is String or not _valid_id(id) or not Adventure._integer(amount) or amount < 0:
				_gold_error = true
				break
			_gold_ledger[id] = int(amount)
	if _gold_error:
		push_error("Portefeuille illisible : les modifications du profil sont désactivées.")
	if saved.get("progress") is Dictionary:
		for key in saved.progress:
			var record: Variant = saved.progress[key]
			if key is String and record is Dictionary and record.get("kind") in UNLOCK_ORDER.kind \
					and record.get("personality") in UNLOCK_ORDER.personality \
					and (record.get("artifact", "") == "" or record.get("artifact") in UNLOCK_ORDER.artifact):
				_progress[key] = record
	for game in statistical_saves():
		_remember_progress(game)
		_remember_gold(game)
	if _gold_dirty and not save_settings():
		push_error("Impossible d’enregistrer le portefeuille restauré.")


func save_settings() -> bool:
	if _gold_error:
		return false
	var ok := _write(_directory.path_join("settings.json"), {
		"settings": settings, "access": access, "player_name": player_name,
		"locked": _locked, "creative_mode": creative_mode, "progress": _progress,
		"tutorial_offered": tutorial_offered,
		"gold_ledger": _gold_ledger,
	})
	if ok:
		_progress_dirty = false
		_gold_dirty = false
	return ok


func rules_for(creative: bool) -> Dictionary:
	return settings.duplicate(true) if creative else GAMEPLAY.duplicate(true)


## Seules les exceptions au catalogue initial sont conservées sur disque.
func unlocked(kind: String, personality: String) -> bool:
	if kind not in Actors.HEROES or personality not in Actors.personalities:
		return false
	return creative_unlocked(kind, personality) if creative_mode else _is_unlocked("personality", personality)


func class_unlocked(kind: String) -> bool:
	return kind in UNLOCK_ORDER.kind and (creative_mode or _is_unlocked("kind", kind))


func artifact_unlocked(id: String) -> bool:
	return id in UNLOCK_ORDER.artifact and (creative_mode or _is_unlocked("artifact", id))


static func valid_starters(value: Variant) -> bool:
	if not value is Dictionary or value.size() != UNLOCK_ORDER.size():
		return false
	for category in UNLOCK_ORDER:
		if value.get(category) not in UNLOCK_ORDER[category]:
			return false
	return true


static func profile_choice_unlocked(category: String, id: String, profile: Dictionary) -> bool:
	if category not in UNLOCK_ORDER or id not in UNLOCK_ORDER[category]:
		return false
	var order: Array = UNLOCK_ORDER[category]
	var starter: String = profile.get("starters", DEFAULT_STARTERS).get(category, DEFAULT_STARTERS[category])
	var previous: String = order[posmod(order.find(id) - 1, order.size())]
	return id == starter or int(profile.get("earned", {}).get(category + "_" + previous, 0)) >= 2


func starting_choice(category: String) -> String:
	return DEFAULT_STARTERS[category]


func skill_record(_kind: String) -> int:
	return 0


func skill_tree(_kind: String) -> Dictionary:
	return {}


func learn_skill(_kind: String, _id: String) -> bool:
	return false


func unlock_progress(category: String, id: String) -> int:
	var order: Array = UNLOCK_ORDER[category]
	var index := order.find(id)
	if index < 0 or id == starting_choice(category):
		return 0
	var previous: String = order[posmod(index - 1, order.size())]
	var count := 0
	for record in _progress.values():
		if record.get(category) == previous:
			count += 1
	return mini(count, 2)


func _is_unlocked(category: String, id: String) -> bool:
	var index: int = UNLOCK_ORDER[category].find(id)
	return index >= 0 and (id == starting_choice(category) or unlock_progress(category, id) >= 2)


func _remember_progress(state: Dictionary) -> void:
	if state.get("creative", false) or state.room < 30:
		return
	var key: String = state.id
	if _progress.has(key):
		return
	var artifact: String = state.get("starting_artifact", "")
	if artifact not in UNLOCK_ORDER.artifact:
		artifact = ""
	_progress[key] = {"kind": state.hero.kind, "personality": state.hero.personality, "artifact": artifact}
	_progress_dirty = true


func is_guest() -> bool:
	return false


func gold() -> int:
	if _gold_error or _gold_dirty:
		return -1
	var total := 0
	for amount in _gold_ledger.values():
		total += int(amount)
	return total


func _remember_gold(state: Dictionary) -> void:
	if _gold_error or state.get("creative", false) or state.get("economy_disabled", false):
		return
	var id: String = state.id
	var amount := int(state.get("gold_earned", 0))
	if amount > int(_gold_ledger.get(id, 0)):
		_gold_ledger[id] = amount
		_gold_dirty = true


func sell(state: Dictionary, index: int) -> Dictionary:
	if _gold_error or _gold_dirty:
		return {"ok": false, "message": "Portefeuille indisponible. Enregistrez le profil avant de vendre."}
	if not Adventure.is_valid(state) or state.get("creative", false) or state.get("economy_disabled", false) \
			or state.get("phase") != "cleared" \
			or index < 0 or index >= state.inventory.size():
		return {"ok": false, "message": "Vente impossible."}
	var before := state.duplicate(true)
	var id: String = state.inventory[index]
	var value: int = Items.item(id).value
	state.inventory.remove_at(index)
	state.loot.erase(id)
	state.gold_earned = int(state.get("gold_earned", 0)) + value
	if save(state):
		return {"ok": true, "message": "Objet vendu pour %d pièces d’or." % value}
	if not _game_written:
		state.clear()
		state.merge(before, true)
		return {"ok": false, "message": "Vente impossible : la sauvegarde a échoué."}
	return {"ok": false, "message": "Objet vendu, mais le portefeuille n’a pas pu être enregistré. Réessayez de sauvegarder."}


func creative_unlocked(kind: String, personality: String) -> bool:
	if kind not in Actors.HEROES or personality not in Actors.personalities:
		return false
	return personality == "Standard" or "/".join([kind, personality]) not in _locked


func set_unlocked(kind: String, personality: String, allowed: bool) -> bool:
	if kind not in Actors.HEROES or personality not in Actors.personalities:
		return false
	if personality == "Standard":
		return allowed
	var previous := _locked.duplicate()
	var key := "/".join([kind, personality])
	_locked.erase(key)
	if not allowed:
		_locked.append(key)
	if save_settings():
		return true
	_locked = previous
	return false


func _folder(profile: String) -> String:
	return _directory.path_join("saves").path_join(profile)


func _valid_id(id: String) -> bool:
	return id.length() == 32 and id.is_valid_hex_number(false)


func save(state: Dictionary) -> bool:
	_game_written = false
	var profile: String = state.get("_folder", "player")
	if profile not in SAVE_FOLDERS or not Adventure.is_valid(state):
		return false
	var id := str(state.get("id", ""))
	if id.is_empty():
		id = Crypto.new().generate_random_bytes(16).hex_encode()
	if not _valid_id(id):
		return false
	var now := Time.get_datetime_string_from_system(false, true)
	var metadata := {
		"id": id, "created_at": state.get("created_at", now), "updated_at": now,
		"updated_unix": Time.get_unix_time_from_system(),
	}
	var path := _folder(profile).path_join(id + ".json")
	if not _write(path, state.merged(metadata, true), id):
		return false
	_game_written = true
	state.merge(metadata, true)
	_remember_progress(state)
	_remember_gold(state)
	if (_progress_dirty or _gold_dirty) and not save_settings():
		return false
	return true


func saves() -> Array:
	# Lecture en place pour conserver les sauvegardes et leurs copies de secours.
	var games := []
	for folder in SAVE_FOLDERS:
		games.append_array(_list_folder(folder))
	games.sort_custom(func(a, b): return a.updated_unix > b.updated_unix)
	return games


func statistical_saves() -> Array:
	return saves().filter(func(game): return not game.get("creative", false))


func _list_folder(profile: String) -> Array:
	var result := []
	var directory := DirAccess.open(_folder(profile))
	if directory == null:
		return result
	for file in directory.get_files():
		if file.ends_with(".bak"):
			# Interruption entre la sauvegarde de secours et le remplacement.
			file = file.trim_suffix(".bak")
			if directory.file_exists(file):
				continue
		var id := file.trim_suffix(".json")
		if file.ends_with(".json") and _valid_id(id):
			var data := _load(_folder(profile).path_join(file), id)
			if not data.is_empty():
				data._folder = profile
				result.append(data)
	return result


func erase(game: Dictionary) -> bool:
	var profile: String = game.get("_folder", "player")
	var id: String = game.get("id", "")
	if profile not in SAVE_FOLDERS or not _valid_id(id):
		return false
	if Adventure.is_valid(game):
		_remember_progress(game)
		_remember_gold(game)
	if (_progress_dirty or _gold_dirty) and not save_settings():
		return false
	var path := _folder(profile).path_join(id + ".json")
	for suffix in [".bak", ".tmp", ""]:
		if FileAccess.file_exists(path + suffix) and DirAccess.remove_absolute(path + suffix) != OK:
			return false
	return true


func _read(path: String, id: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return {}
	var envelope: Variant = json.data
	if not envelope is Dictionary or envelope.get("version") != VERSION:
		return {}
	if not envelope.get("data") is Dictionary:
		return {}
	var data: Dictionary = envelope.data
	if id.is_empty():
		if data.get("settings") is Dictionary and data.get("access") is Dictionary:
			return data
	elif data.get("id") == id and data.get("updated_unix") is float \
			and data.get("updated_at") is String and data.get("created_at") is String \
			and Adventure.is_valid(data):
		return data
	return {}


func _load(path: String, id: String = "") -> Dictionary:
	var data := _read(path, id)
	if data.is_empty():
		return _read(path + ".bak", id)
	return data


func _write(path: String, data: Dictionary, id: String = "") -> bool:
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		return false
	var temp := path + ".tmp"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({"version": VERSION, "data": data}, "", true, true))
	file.close()
	# Relire le fichier sur disque avant de remplacer la dernière copie valide.
	if _read(temp, id).is_empty():
		return false
	if not _read(path, id).is_empty() and DirAccess.copy_absolute(path, path + ".bak") != OK:
		return false
	return DirAccess.rename_absolute(temp, path) == OK


func export_csv() -> String:
	if DirAccess.make_dir_recursive_absolute(_directory) != OK:
		return ""
	var date := Time.get_datetime_string_from_system().replace(":", "-")
	var path := _directory.path_join("joueurs_%s.csv" % date)
	var csv := FileAccess.open(path, FileAccess.WRITE)
	if csv == null:
		return ""
	csv.store_csv_line(["Aventure", "Salle", "Score", "Dernière partie"], ";")
	for game in statistical_saves():
		var title: String = game.hero.name
		if title.left(1) in ["=", "+", "-", "@"]:
			title = "'" + title
		csv.store_csv_line([title, str(game.room), str(game.score), game.updated_at], ";")
	csv.flush()
	var success := csv.get_error() == OK
	csv.close()
	return path if success else ""
