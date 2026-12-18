extends RefCounted

## Serveur uniquement : sans TLS, identifiants et progression sont interceptables.
## Répertoire privé dédié ; sérialiser toutes les opérations entre instances/processus.
## register_account/authenticate retournent {ok, error, progress} en cas de succès.
## Identifiants sensibles à la casse :
## username ASCII [A-Za-z0-9_], 3–32 caractères ; mot de passe UTF-8, 8–256 octets.
## get_progress retourne aussi progress {best_floor, games, wins, earned}.
## record_game cumule floor, won et earned une seule fois par game_id et par compte.
## get_progress_authenticated et record_authenticated ne vérifient aucun mot de passe :
## appel strictement interne après authentification, jamais exposé directement au client.
## Les données de partie et game_id doivent être déterminés par le serveur autoritaire.
## Aucun import solo ; pas de récupération de mot de passe ni de verrouillage de compte.
## La base est remplacée par renommage, sans sauvegarde ni garantie fsync après coupure.
const DEFAULT_ITERATIONS := 600000
const MAX_ITERATIONS := 2000000
const MAX_FILE_BYTES := 16777216
const MAX_GAMES := 10000
const MAX_VALUE := 1000000000
const DATABASE := "accounts.json"
const Store = preload("res://core/store.gd")
const Skills = preload("res://core/skills.gd")

var _directory: String
var _iterations: int
var _crypto := Crypto.new()


## Un coût inférieur au défaut est réservé aux tests, jamais à la production.
func _init(directory: String, iterations: int = DEFAULT_ITERATIONS) -> void:
	_directory = ProjectSettings.globalize_path(directory)
	_iterations = iterations


func register_account(username: String, password: String, starters: Dictionary = Store.DEFAULT_STARTERS) -> Dictionary:
	var error := _input_error(username, password)
	if error != "":
		return _result(error)
	if not Store.valid_starters(starters):
		return _result("invalid_starters")
	var loaded := _load()
	if not loaded.ok:
		return loaded
	var accounts: Dictionary = loaded.accounts
	if accounts.has(username):
		return _result("account_exists")
	var salt := _crypto.generate_random_bytes(16)
	if salt.size() != 16:
		return _result("crypto_error")
	var digest := _pbkdf2(password.to_utf8_buffer(), salt, _iterations)
	if digest.size() != 32:
		return _result("crypto_error")
	accounts[username] = {
		"salt": salt.hex_encode(), "hash": digest.hex_encode(), "iterations": _iterations,
		"progress": {"best_floor": 0, "games": 0, "wins": 0, "earned": {}, "starters": starters.duplicate()},
		"game_ids": [], "wallet": 0,
	}
	var saved := _save(accounts)
	if not saved.ok:
		return saved
	return _account_result(accounts[username])


func authenticate(username: String, password: String) -> Dictionary:
	var loaded := _authenticated(username, password)
	if not loaded.ok:
		return loaded
	return _account_result(loaded.accounts[username])


## L'appelant doit être le serveur autoritaire, jamais un client directement.
func get_progress(username: String, password: String) -> Dictionary:
	var loaded := _authenticated(username, password)
	if not loaded.ok:
		return loaded
	return _account_result(loaded.accounts[username])


## Réservé au serveur après vérification de l'identité de la session.
func get_progress_authenticated(username: String) -> Dictionary:
	var loaded := _trusted_account(username)
	if not loaded.ok:
		return loaded
	return _account_result(loaded.accounts[username])


static func _account_result(account: Dictionary) -> Dictionary:
	var result := _progress_result(account.progress)
	result.wallet = int(account.get("wallet", 0))
	return result


## Tous les crédits d'une salle sont sauvegardés ensemble, sous le mutex serveur.
func credit_authenticated(credits: Dictionary) -> Dictionary:
	if credits.is_empty():
		return _result("invalid_credit")
	var loaded := _load()
	if not loaded.ok:
		return loaded
	for username in credits:
		if not username is String or not _valid_name(username, 3, 32) \
				or not _valid_number(credits[username], MAX_VALUE):
			return _result("invalid_credit")
		if not loaded.accounts.has(username):
			return _result("account_not_found")
		if int(loaded.accounts[username].get("wallet", 0)) + int(credits[username]) > MAX_VALUE:
			return _result("wallet_full")
	var balances := {}
	for username in credits:
		var account: Dictionary = loaded.accounts[username]
		account.wallet = int(account.get("wallet", 0)) + int(credits[username])
		balances[username] = account.wallet
	var saved := _save(loaded.accounts)
	if not saved.ok:
		return saved
	return {"ok": true, "error": "", "balances": balances}


static func _progress_result(stored: Dictionary) -> Dictionary:
	var earned := {}
	for key in stored.earned:
		earned[key] = int(stored.earned[key])
	return {"ok": true, "error": "", "progress": {
		"best_floor": int(stored.best_floor), "games": int(stored.games),
		"wins": int(stored.wins), "earned": earned, "starters": stored.get("starters", Store.DEFAULT_STARTERS).duplicate(),
		"skill_records": stored.get("skill_records", {}).duplicate(true),
		"skill_trees": stored.get("skill_trees", {}).duplicate(true),
	}}


func record_skill_authenticated(username: String, kind: String, floor: int) -> Dictionary:
	if kind not in Skills.TREES or floor < 1 or floor > 200:
		return _result("invalid_skill_record")
	var loaded := _trusted_account(username)
	if not loaded.ok:
		return loaded
	var progress: Dictionary = loaded.accounts[username].progress
	if not progress.has("skill_records"):
		progress.skill_records = {}
	progress.skill_records[kind] = maxi(int(progress.skill_records.get(kind, 0)), floor)
	var saved := _save(loaded.accounts)
	return _account_result(loaded.accounts[username]) if saved.ok else saved


func learn_skill_authenticated(username: String, kind: String, id: String, expected: int) -> Dictionary:
	var loaded := _trusted_account(username)
	if not loaded.ok:
		return loaded
	var progress: Dictionary = loaded.accounts[username].progress
	var trees: Dictionary = progress.get("skill_trees", {})
	var tree: Dictionary = trees.get(kind, {})
	var record := int(progress.get("skill_records", {}).get(kind, 0))
	if expected != int(tree.get(id, 0)) or not Skills.can_learn(kind, tree, record, id):
		return _result("invalid_skill")
	tree[id] = expected + 1
	trees[kind] = tree
	progress.skill_trees = trees
	var saved := _save(loaded.accounts)
	return _account_result(loaded.accounts[username]) if saved.ok else saved


## game_id : identifiant unique de partie, 32 caractères hexadécimaux.
## earned : compteurs de récompense non négatifs calculés exclusivement par le serveur.
func record_game(username: String, password: String, game_id: String, floor: int,
		won: bool, earned: Dictionary) -> Dictionary:
	if not _valid_game(game_id, floor, earned):
		return _result("invalid_game")
	var loaded := _authenticated(username, password)
	if not loaded.ok:
		return loaded
	return _record_loaded(loaded.accounts, username, game_id, floor, won, earned)


## Réservé au serveur : username vient d'une session déjà authentifiée.
## Le résultat réussi inclut progress après sauvegarde.
func record_authenticated(username: String, game_id: String, floor: int,
		won: bool, earned: Dictionary) -> Dictionary:
	if not _valid_game(game_id, floor, earned):
		return _result("invalid_game")
	var loaded := _trusted_account(username)
	if not loaded.ok:
		return loaded
	var saved := _record_loaded(loaded.accounts, username, game_id, floor, won, earned)
	if not saved.ok:
		return saved
	return _account_result(loaded.accounts[username])


func _record_loaded(accounts: Dictionary, username: String, game_id: String, floor: int,
		won: bool, earned: Dictionary) -> Dictionary:
	var account: Dictionary = accounts[username]
	var ids: Array = account.game_ids
	game_id = game_id.to_lower()
	if game_id in ids:
		return _result("game_already_recorded")
	if ids.size() >= MAX_GAMES:
		return _result("progress_full")
	var progress: Dictionary = account.progress
	var totals: Dictionary = progress.earned
	for key in earned:
		if int(totals.get(key, 0)) + int(earned[key]) > MAX_VALUE:
			return _result("progress_full")
	var combined := totals.duplicate()
	for key in earned:
		combined[key] = int(combined.get(key, 0)) + int(earned[key])
	if combined.size() > 64:
		return _result("progress_full")
	progress.earned = combined
	progress.best_floor = maxi(int(progress.best_floor), floor)
	progress.games = int(progress.games) + 1
	progress.wins = int(progress.wins) + int(won)
	ids.append(game_id)
	return _save(accounts)


func _trusted_account(username: String) -> Dictionary:
	if _iterations < 1 or _iterations > MAX_ITERATIONS:
		return _result("invalid_configuration")
	if not _valid_name(username, 3, 32):
		return _result("invalid_username")
	var loaded := _load()
	if not loaded.ok:
		return loaded
	if not loaded.accounts.has(username):
		return _result("account_not_found")
	return loaded


func _authenticated(username: String, password: String) -> Dictionary:
	var error := _input_error(username, password)
	if error != "":
		return _result(error)
	var loaded := _load()
	if not loaded.ok:
		return loaded
	var accounts: Dictionary = loaded.accounts
	var exists := accounts.has(username)
	var account: Dictionary = accounts[username] if exists else {
		"salt": "00000000000000000000000000000000",
		"hash": "0000000000000000000000000000000000000000000000000000000000000000",
		"iterations": _iterations,
	}
	var actual := _pbkdf2(password.to_utf8_buffer(), account.salt.hex_decode(), int(account.iterations))
	if actual.size() != 32:
		return _result("crypto_error")
	if not _constant_equal(actual, account.hash.hex_decode()) or not exists:
		return _result("invalid_credentials")
	return loaded


func _input_error(username: String, password: String) -> String:
	if _iterations < 1 or _iterations > MAX_ITERATIONS:
		return "invalid_configuration"
	if not _valid_name(username, 3, 32):
		return "invalid_username"
	if password.length() < 2 or password.length() > 256:
		return "invalid_password"
	var size := password.to_utf8_buffer().size()
	if size < 8 or size > 256:
		return "invalid_password"
	return ""


static func _valid_name(value: String, minimum: int, maximum: int) -> bool:
	if value.length() < minimum or value.length() > maximum:
		return false
	for c in value.to_utf8_buffer():
		if not (c >= 65 and c <= 90 or c >= 97 and c <= 122 or c >= 48 and c <= 57 or c == 95):
			return false
	return true


static func _valid_game_id(value: String) -> bool:
	return value.length() == 32 and value.is_valid_hex_number(false)


static func _valid_game(game_id: String, floor: int, earned: Dictionary) -> bool:
	return _valid_game_id(game_id) and floor >= 0 and floor <= MAX_VALUE and _valid_earned(earned)


static func _valid_earned(earned: Dictionary) -> bool:
	if earned.size() > 64:
		return false
	for key in earned:
		if not key is String or not _valid_name(key, 1, 32) or not _valid_number(earned[key], MAX_VALUE):
			return false
	return true


static func _valid_number(value: Variant, maximum: int) -> bool:
	return (value is int or value is float) and is_finite(value) \
		and value >= 0 and value <= maximum and floor(value) == value


static func _valid_hex(value: Variant, length: int) -> bool:
	return value is String and value.length() == length and value.is_valid_hex_number(false)


func _valid_account(account: Variant) -> bool:
	if not account is Dictionary or not _valid_hex(account.get("salt"), 32) \
			or not _valid_hex(account.get("hash"), 64) \
			or not _valid_number(account.get("iterations"), MAX_ITERATIONS) \
			or account.iterations < 1:
		return false
	if account.has("wallet") and not _valid_number(account.wallet, MAX_VALUE):
		return false
	var progress: Variant = account.get("progress")
	var ids: Variant = account.get("game_ids")
	if not progress is Dictionary or not ids is Array or ids.size() > MAX_GAMES:
		return false
	if progress.has("starters") and not Store.valid_starters(progress.starters):
		return false
	if not Skills.valid_profile(progress):
		return false
	if not _valid_number(progress.get("best_floor"), MAX_VALUE) \
			or not _valid_number(progress.get("games"), MAX_GAMES) \
			or not _valid_number(progress.get("wins"), MAX_GAMES) \
			or progress.games != ids.size() or progress.wins > progress.games \
			or not progress.get("earned") is Dictionary or not _valid_earned(progress.earned):
		return false
	var seen := {}
	for id in ids:
		if not id is String or not _valid_game_id(id) or id != id.to_lower() or seen.has(id):
			return false
		seen[id] = true
	return true


func _load() -> Dictionary:
	var path := _directory.path_join(DATABASE)
	if not FileAccess.file_exists(path):
		return {"ok": true, "error": "", "accounts": {}}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _result("storage_error")
	if file.get_length() > MAX_FILE_BYTES:
		return _result("corrupt_storage")
	var text := file.get_as_text()
	if file.get_error() != OK and file.get_error() != ERR_FILE_EOF:
		return _result("storage_error")
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return _result("corrupt_storage")
	var data: Dictionary = json.data
	if data.get("version") != 1 or not data.get("accounts") is Dictionary:
		return _result("corrupt_storage")
	for username in data.accounts:
		if not username is String or not _valid_name(username, 3, 32) \
				or not _valid_account(data.accounts[username]):
			return _result("corrupt_storage")
	return {"ok": true, "error": "", "accounts": data.accounts}


func _save(accounts: Dictionary) -> Dictionary:
	var content := JSON.stringify({"version": 1, "accounts": accounts})
	if content.to_utf8_buffer().size() > MAX_FILE_BYTES:
		return _result("storage_full")
	if DirAccess.make_dir_recursive_absolute(_directory) != OK:
		return _result("storage_error")
	# Nom aléatoire : aucun fichier existant n'est intentionnellement écrasé.
	var token := _crypto.generate_random_bytes(16)
	if token.size() != 16:
		return _result("crypto_error")
	var temporary := _directory.path_join(".accounts-" + token.hex_encode() + ".tmp")
	if FileAccess.file_exists(temporary) or DirAccess.dir_exists_absolute(temporary):
		return _result("storage_error")
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return _result("storage_error")
	file.store_string(content)
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK or FileAccess.get_file_as_string(temporary) != content:
		return _result("storage_error")
	if DirAccess.rename_absolute(temporary, _directory.path_join(DATABASE)) != OK:
		return _result("storage_error")
	return _result("")


static func _result(error: String) -> Dictionary:
	return {"ok": error == "", "error": error}


func _pbkdf2(password: PackedByteArray, salt: PackedByteArray, iterations: int) -> PackedByteArray:
	var block := salt.duplicate()
	block.append_array(PackedByteArray([0, 0, 0, 1]))
	var u := _crypto.hmac_digest(HashingContext.HASH_SHA256, password, block)
	if u.size() != 32:
		return PackedByteArray()
	var result := u.duplicate()
	for i in range(1, iterations):
		u = _crypto.hmac_digest(HashingContext.HASH_SHA256, password, u)
		if u.size() != 32:
			return PackedByteArray()
		for j in 32:
			result[j] ^= u[j]
	return result


static func _constant_equal(a: PackedByteArray, b: PackedByteArray) -> bool:
	if a.size() != b.size():
		return false
	var difference := 0
	for i in a.size():
		difference |= a[i] ^ b[i]
	return difference == 0
