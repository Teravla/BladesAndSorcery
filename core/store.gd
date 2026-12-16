extends RefCounted

## Profils locaux, préférences communes et une sauvegarde par aventure.
const Adventure = preload("res://core/adventure.gd")
const Actors = preload("res://core/actors.gd")
const VERSION := 1
const PROFILES := {"user1": "Joueur 1", "user2": "Joueur 2", "admin": "Administration"}
const ENEMIES := ["Assassin", "Goblin", "Lich", "Slime", "Succubus", "Wolf"]
const FONT_SIZES := {"small": "Petite", "medium": "Normale", "large": "Grande", "xl": "Très grande"}
const FONTS := {"rpg-font": "Originale", "serif": "Avec empattements", "sans-serif": "Sans empattements"}
const ACCESS := {
	"MasterVolume": 100, "MusicVolume": 100, "SfxVolume": 100,
	"FontSize": "medium", "FontFamily": "rpg-font", "HighContrast": false,
	"DisableTransparency": false, "LargeUi": false, "EasyDragDrop": false,
	"DisableAnimations": false,
}
const GAMEPLAY := {
	"SaveCharacterStatsAfterFightIfHeroAttack": true,
	"SaveCharacterStatsAfterFightIfEnemyAttack": true,
	"EnableRoomScaling": true, "EnableExtraTurns": true,
	"EnableHeroChainAttacks": true, "EnableEnemyChainAttacks": true,
	"MaxRooms": 200, "DangerLimit": 10, "AllowedEnemyTypes": ENEMIES,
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
var _disabled: Array = []
var _locked: Array = []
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
				if value is String and value in (FONTS if key == "FontFamily" else FONT_SIZES):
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
	_locked = saved.locked if saved.get("locked") is Array else []
	_disabled.clear()
	if saved.get("disabled") is Array:
		for key in PROFILES:
			if key != "admin" and key in saved.disabled:
				_disabled.append(key)


func save_settings() -> bool:
	return _write(_directory.path_join("settings.json"), {
		"settings": settings, "access": access, "disabled": _disabled, "locked": _locked,
	})


func enabled(profile: String) -> bool:
	return profile in PROFILES and profile not in _disabled


func set_enabled(profile: String, active: bool) -> bool:
	if profile not in PROFILES or profile == "admin":
		return false
	var previous := _disabled.duplicate()
	_disabled.erase(profile)
	if not active:
		_disabled.append(profile)
	if save_settings():
		return true
	_disabled = previous
	return false


## Seules les exceptions au catalogue initial sont conservées sur disque.
func unlocked(profile: String, kind: String, personality: String) -> bool:
	if profile not in PROFILES or kind not in Actors.HEROES or personality not in Actors.personalities:
		return false
	return personality == "Standard" or "/".join([profile, kind, personality]) not in _locked


func set_unlocked(profile: String, kind: String, personality: String, allowed: bool) -> bool:
	if profile not in PROFILES or kind not in Actors.HEROES or personality not in Actors.personalities:
		return false
	if personality == "Standard":
		return allowed
	var previous := _locked.duplicate()
	var key := "/".join([profile, kind, personality])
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


func save(profile: String, state: Dictionary) -> bool:
	if not enabled(profile) or not Adventure.is_valid(state):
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
	state.merge(metadata, true)
	return true


func saves(profile: String) -> Array:
	var result := []
	if profile not in PROFILES:
		return result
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
				result.append(data)
	result.sort_custom(func(a, b): return a.updated_unix > b.updated_unix)
	return result


func erase(profile: String, id: String) -> bool:
	if profile not in PROFILES or not _valid_id(id):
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


func statistics() -> Dictionary:
	var result := {}
	for profile in PROFILES:
		var games := saves(profile)
		var total := 0
		for game in games:
			total += int(game.score)
		result[profile] = {"games": games, "score": total, "active": enabled(profile)}
	return result


func export_csv() -> String:
	if DirAccess.make_dir_recursive_absolute(_directory) != OK:
		return ""
	var date := Time.get_datetime_string_from_system().replace(":", "-")
	var path := _directory.path_join("joueurs_%s.csv" % date)
	var csv := FileAccess.open(path, FileAccess.WRITE)
	if csv == null:
		return ""
	csv.store_csv_line(["Profil", "Score total", "Aventures", "Actif"], ";")
	var stats := statistics()
	for profile in stats:
		var row: Dictionary = stats[profile]
		csv.store_csv_line([PROFILES[profile], str(row.score), str(row.games.size()),
			"oui" if row.active else "non"], ";")
	csv.flush()
	var success := csv.get_error() == OK
	csv.close()
	return path if success else ""
