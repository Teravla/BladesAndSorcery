extends SceneTree

const Accounts = preload("res://network/accounts.gd")


class CountingAccounts extends Accounts:
	var hash_calls := 0

	func _pbkdf2(password: PackedByteArray, salt: PackedByteArray, iterations: int) -> PackedByteArray:
		hash_calls += 1
		return super._pbkdf2(password, salt, iterations)


class FailingSaveAccounts extends Accounts:
	func _save(_accounts: Dictionary) -> Dictionary:
		return {"ok": false, "error": "storage_error"}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	quit(1)
	var directory := "user://accounts-test-" + Crypto.new().generate_random_bytes(16).hex_encode()
	var accounts := Accounts.new(directory, 2)
	assert(accounts._pbkdf2("password".to_utf8_buffer(), "salt".to_utf8_buffer(), 1).hex_encode() \
		== "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b")
	assert(accounts._pbkdf2("password".to_utf8_buffer(), "salt".to_utf8_buffer(), 2).hex_encode() \
		== "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43")
	var registered: Dictionary = accounts.register_account("Alice", "long password")
	assert(registered.ok and registered.progress.best_floor == 0 and registered.progress.earned.is_empty())
	assert(accounts.authenticate("Alice", "long password").progress.games == 0)
	assert(accounts.authenticate("Alice", "wrong password").error == "invalid_credentials")
	assert(accounts.authenticate("Missing", "long password").error == "invalid_credentials")
	assert(accounts.register_account("Alice", "long password").error == "account_exists")
	assert(accounts.register_account("../escape", "long password").error == "invalid_username")
	assert(accounts.register_account("ab", "long password").error == "invalid_username")
	assert(accounts.register_account("éclair", "long password").error == "invalid_username")
	assert(accounts.register_account("a".repeat(33), "long password").error == "invalid_username")
	assert(accounts.register_account("Alice2", "short").error == "invalid_password")
	assert(accounts.register_account("Alice2", "x".repeat(257)).error == "invalid_password")
	var starters := {"kind": "Necromancer", "personality": "Impulsive", "artifact": "OakLeafTalisman"}
	assert(accounts.register_account("Newhero", "long password", starters).progress.starters == starters)
	assert(accounts.authenticate("Newhero", "long password").progress.starters == starters)
	assert(accounts.register_account("Invalid", "long password", {"kind": "Unknown"}).error == "invalid_starters")
	assert(Accounts.new(directory, 0).authenticate("Alice", "long password").error == "invalid_configuration")
	assert(accounts.register_account("alice", "long password").ok)
	assert(not accounts.learn_skill_authenticated("Alice", "Warrior", "vigor", 0).ok)
	assert(accounts.record_skill_authenticated("Alice", "Warrior", 35).ok)
	assert(accounts.record_skill_authenticated("Alice", "Warrior", 5).progress.skill_records.Warrior == 35)
	assert(accounts.learn_skill_authenticated("Alice", "Warrior", "vigor", 0).ok)
	assert(not accounts.learn_skill_authenticated("Alice", "Warrior", "vigor", 0).ok)
	assert(not accounts.learn_skill_authenticated("Alice", "Warrior", "stagger", 0).ok)
	assert(accounts.learn_skill_authenticated("Alice", "Warrior", "vigor", 1).ok)
	assert(accounts.learn_skill_authenticated("Alice", "Warrior", "stagger", 0).ok)
	var persisted: Dictionary = Accounts.new(directory, 2).authenticate("Alice", "long password").progress.skill_trees.Warrior
	assert(int(persisted.get("vigor", -1)) == 2 and int(persisted.get("stagger", -1)) == 1)
	var path := ProjectSettings.globalize_path(directory).path_join("accounts.json")
	var text := FileAccess.get_file_as_string(path)
	assert(not text.contains("long password") and not text.contains("wrong password"))
	var stored: Dictionary = JSON.parse_string(text)
	assert(stored.accounts.Alice.salt != stored.accounts.alice.salt)
	assert(stored.accounts.Alice.hash != stored.accounts.alice.hash)
	assert(registered.wallet == 0 and stored.accounts.Alice.wallet == 0)
	# Les comptes version 1 sans portefeuille sont migrés à la première écriture.
	stored.accounts.Alice.erase("wallet")
	var legacy_file := FileAccess.open(path, FileAccess.WRITE)
	legacy_file.store_string(JSON.stringify(stored))
	legacy_file.close()
	assert(accounts.authenticate("Alice", "long password").wallet == 0)
	assert(accounts.credit_authenticated({"Alice": 7, "alice": 3}).balances == {"Alice": 7, "alice": 3})
	assert(Accounts.new(directory, 2).authenticate("Alice", "long password").wallet == 7)
	assert(accounts.credit_authenticated({"Alice": 1, "Missing": 1}).error == "account_not_found")
	assert(accounts.credit_authenticated({"Alice": -1}).error == "invalid_credit")
	assert(accounts.credit_authenticated({"Alice": Accounts.MAX_VALUE}).error == "wallet_full")
	assert(accounts.get_progress_authenticated("Alice").wallet == 7)

	var first := "0123456789abcdef0123456789abcdef"
	var second := "1123456789abcdef0123456789abcdef"
	assert(accounts.get_progress("Alice", "wrong password").error == "invalid_credentials")
	assert(accounts.record_game("Alice", "wrong password", first, 20, true, {"gold": 3}).error == "invalid_credentials")
	assert(accounts.record_game("Alice", "long password", "../escape", 20, true, {}).error == "invalid_game")
	assert(accounts.record_game("Alice", "long password", first, -1, true, {}).error == "invalid_game")
	assert(accounts.record_game("Alice", "long password", first, 20, true, {"gold": -1}).error == "invalid_game")
	assert(accounts.record_game("Alice", "long password", first, 20, true, {"gold": 3}).ok)
	assert(accounts.record_game("Alice", "long password", first.to_upper(), 30, true, {}).error == "game_already_recorded")
	assert(accounts.record_game("Alice", "long password", second, 10, false, {"gold": 4, "xp": 2}).ok)
	accounts = Accounts.new(directory, 3)
	var login: Dictionary = accounts.authenticate("Alice", "long password")
	assert(login.ok and login.progress.best_floor == 20 and login.progress.games == 2)
	assert(login.progress.wins == 1 and login.progress.earned.gold == 7)
	login.progress.earned.gold = 500
	assert(accounts.authenticate("Alice", "long password").progress.earned.gold == 7)
	var progress: Dictionary = accounts.get_progress("Alice", "long password").progress
	assert(progress.best_floor == 20 and progress.games == 2 and progress.wins == 1)
	assert(progress.earned.gold == 7 and progress.earned.xp == 2)
	progress.earned.gold = 999
	assert(accounts.get_progress("Alice", "long password").progress.earned.gold == 7)
	assert(accounts.get_progress("alice", "long password").progress.games == 0)
	assert(accounts.record_game("Alice", "long password", "2123456789abcdef0123456789abcdef",
		1, false, {"gold": Accounts.MAX_VALUE}).error == "progress_full")
	assert(accounts.get_progress("Alice", "long password").progress.games == 2)

	# Ces méthodes internes n'ont plus besoin du mot de passe ni de PBKDF2.
	var trusted := CountingAccounts.new(directory, 2)
	var third := "2123456789abcdef0123456789abcdef"
	assert(trusted.get_progress_authenticated("Alice").progress.games == 2)
	assert(trusted.get_progress_authenticated("../escape").error == "invalid_username")
	assert(trusted.get_progress_authenticated("Missing").error == "account_not_found")
	assert(Accounts.new(directory, 0).get_progress_authenticated("Alice").error == "invalid_configuration")
	assert(trusted.record_authenticated("Missing", third, 1, true, {}).error == "account_not_found")
	assert(trusted.record_authenticated("Alice", "../escape", 1, true, {}).error == "invalid_game")
	assert(trusted.record_authenticated("Alice", third, -1, true, {}).error == "invalid_game")
	assert(trusted.record_authenticated("Alice", third, 1, true, {"gold": -1}).error == "invalid_game")
	assert(trusted.record_authenticated("Alice", third, 1, true, {"gold": Accounts.MAX_VALUE}).error == "progress_full")
	assert(trusted.record_authenticated("Alice", first.to_upper(), 30, true, {}).error == "game_already_recorded")
	var recorded: Dictionary = trusted.record_authenticated("Alice", third, 30, true, {"gold": 5})
	assert(recorded.ok and recorded.progress.best_floor == 30 and recorded.progress.games == 3)
	assert(recorded.progress.wins == 2 and recorded.progress.earned.gold == 12)
	recorded.progress.earned.gold = 0
	assert(accounts.record_game("Alice", "long password", third, 30, true, {}).error == "game_already_recorded")
	var trusted_progress: Dictionary = trusted.get_progress_authenticated("Alice").progress
	assert(trusted_progress.best_floor == 30 and trusted_progress.games == 3 and trusted_progress.wins == 2)
	assert(trusted_progress.earned.gold == 12 and trusted_progress.earned.xp == 2)
	trusted_progress.earned.gold = 0
	assert(Accounts.new(directory, 2).get_progress_authenticated("Alice").progress.earned.gold == 12)
	assert(trusted.get_progress_authenticated("alice").progress.games == 0)
	assert(trusted.hash_calls == 0)
	assert(trusted.authenticate("Alice", "long password").ok and trusted.hash_calls == 1)
	var failed := FailingSaveAccounts.new(directory, 2)
	var failed_credit: Dictionary = failed.credit_authenticated({"Alice": 9, "alice": 4})
	assert(failed_credit.error == "storage_error" and not failed_credit.has("balances"))
	assert(trusted.get_progress_authenticated("Alice").wallet == 7)
	assert(trusted.get_progress_authenticated("alice").wallet == 3)
	var failed_result: Dictionary = failed.record_authenticated("Alice",
		"3123456789abcdef0123456789abcdef", 100, true, {"gold": 1})
	assert(failed_result.error == "storage_error" and not failed_result.has("progress"))
	assert(trusted.get_progress_authenticated("Alice").progress.games == 3)

	var sentinel := ProjectSettings.globalize_path(directory).path_join("sentinel")
	var blocked := FileAccess.open(sentinel, FileAccess.WRITE)
	blocked.store_string("do not overwrite")
	blocked.close()
	assert(Accounts.new(sentinel, 2).register_account("Bob", "long password").error == "storage_error")
	assert(FileAccess.get_file_as_string(sentinel) == "do not overwrite")
	assert(DirAccess.remove_absolute(sentinel) == OK)

	# Une base endommagée ne doit jamais être remplacée par une base vide.
	var invalid_wallet: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	invalid_wallet.accounts.Alice.wallet = -1
	var invalid_file := FileAccess.open(path, FileAccess.WRITE)
	invalid_file.store_string(JSON.stringify(invalid_wallet))
	invalid_file.close()
	assert(accounts.authenticate("Alice", "long password").error == "corrupt_storage")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("{")
	file.close()
	assert(accounts.authenticate("Alice", "long password").error == "corrupt_storage")
	assert(accounts.register_account("Bob", "long password").error == "corrupt_storage")
	assert(trusted.get_progress_authenticated("Alice").error == "corrupt_storage")
	assert(trusted.record_authenticated("Alice", third, 1, false, {}).error == "corrupt_storage")
	assert(FileAccess.get_file_as_string(path) == "{")
	assert(DirAccess.remove_absolute(path) == OK)
	assert(DirAccess.remove_absolute(ProjectSettings.globalize_path(directory)) == OK)
	if "--benchmark" in OS.get_cmdline_user_args():
		var start := Time.get_ticks_msec()
		var digest: PackedByteArray = accounts._pbkdf2("password".to_utf8_buffer(),
			"salt".to_utf8_buffer(), Accounts.DEFAULT_ITERATIONS)
		assert(digest.hex_encode() == "669cfe52482116fda1aa2cbe409b2f56c8e4563752b7a28f6eaab614ee005178")
		print("PBKDF2 600000 : %d ms" % (Time.get_ticks_msec() - start))
	print("OK — comptes et progression serveur")
	quit(0)
