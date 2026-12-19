extends SceneTree

const Store = preload("res://core/store.gd")
const Adventure = preload("res://core/adventure.gd")
const Items = preload("res://core/items.gd")
const Settings = preload("res://ui/settings.gd")


class FailingStore extends Store:
	var fail_game := false
	var fail_settings := false

	func _write(path: String, data: Dictionary, id: String = "") -> bool:
		if fail_game and not id.is_empty():
			return false
		return super._write(path, data, id)

	func save_settings() -> bool:
		if fail_settings:
			return false
		return super.save_settings()


class FakeSession extends RefCounted:
	var username := "Test"
	var profile := {"wallet": 1000000005, "best_floor": 0, "games": 0, "wins": 0, "earned": {}, "solo": {}}
	var adventures := {}
	var fail_save := false
	var saves := 0

	func save_profile(_batch: Dictionary) -> bool:
		saves += 1
		return not fail_save

	func accept_profile_conflict() -> String:
		return ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	quit(1)
	var account_store = preload("res://core/account_store.gd").new()
	var session := FakeSession.new()
	account_store.attach(session)
	assert((await account_store.credit_expedition("expedition-1", 17)).is_empty())
	assert(session.profile.wallet == 1000000022 and session.profile.expedition_rewards["expedition-1"] == 17)
	var saves_before := session.saves
	assert((await account_store.credit_expedition("expedition-1", 17)).is_empty())
	assert(session.saves == saves_before and session.profile.wallet == 1000000022)
	assert(not (await account_store.credit_expedition("expedition-1", 18)).is_empty())
	session.fail_save = true
	assert(not (await account_store.credit_expedition("expedition-2", 5)).is_empty())
	assert(session.profile.wallet == 1000000022 and not session.profile.expedition_rewards.has("expedition-2"))
	assert(not await account_store.flush())
	session.fail_save = false
	assert((await account_store.credit_expedition("expedition-2", 5)).is_empty())
	assert(session.profile.wallet == 1000000027)
	var account_game := Adventure.new()
	account_game.start("Test", "Warrior", "Standard", "RingOfVigor", {})
	account_game.state.gold_earned = 7
	assert(account_store.save(account_game.state))
	assert(session.profile.wallet == 1000000034)
	assert(account_store.save(account_game.state) and session.profile.wallet == 1000000034)
	account_game.state.room = 5
	assert(account_store.save(account_game.state) and account_store.skill_record("Warrior") == 0)
	account_game.state.enemies.clear()
	account_game.state.phase = "cleared"
	assert(account_store.save(account_game.state) and account_store.skill_record("Warrior") == 5)
	assert(account_store.learn_skill("Warrior", "vigor"))
	assert(not account_store.learn_skill("Warrior", "vigor"))
	assert(account_store.skill_tree("Warrior").vigor == 1 and account_game.state.skills.is_empty())
	assert(account_store.save(account_game.state) and account_store.skill_record("Warrior") == 5)
	var creative_game := Adventure.new()
	creative_game.start("Créatif", "Warrior", "Standard", "RingOfVigor", {}, true)
	creative_game.state.room = 50
	creative_game.state.phase = "cleared"
	creative_game.state.enemies.clear()
	assert(account_store.save(creative_game.state) and account_store.skill_record("Warrior") == 5)
	var temp := "res://.godot/test-store-" + Crypto.new().generate_random_bytes(8).hex_encode()
	var store := Store.new(temp)
	store.load_settings()
	assert(store.settings == Store.GAMEPLAY and store.access == Store.ACCESS)
	assert(store.saves().is_empty())
	assert(not store.erase({"id": "../settings"}))

	# Les réglages historiques et les sauvegardes restent accessibles.
	var old_rules := Store.GAMEPLAY.duplicate(true)
	old_rules.DangerLimit = 10
	assert(store._write(ProjectSettings.globalize_path(temp).path_join("settings.json"), {
		"settings": old_rules, "access": Store.ACCESS,
		"locked": ["user1/Warrior/Curious", "user2/Rogue/Brave"],
	}))
	store.load_settings()
	assert(store.settings.DangerLimit == 200 and not store.creative_unlocked("Warrior", "Curious"))
	assert(not store.creative_mode and not store.unlocked("Warrior", "Curious"))
	assert(not store.unlocked("Rogue", "Brave"))
	assert(store.set_unlocked("Warrior", "Curious", true))
	store.player_name = "Nuit"

	store.access.HighContrast = true
	store.access.MusicVolume = 38
	store.access.FontSize = "large"
	store.settings.AllowedEnemyTypes = ["Wolf"]
	store.settings.GlobalHeroHPModifier = 1.6
	store.settings.MaxRooms = 10
	assert(not store.unlocked("Warrior", "Curious"))
	assert(not store.set_unlocked("Warrior", "Standard", false))
	assert(store.set_unlocked("Warrior", "Curious", false))
	store.creative_mode = true
	assert(store.save_settings())
	store = Store.new(temp)
	store.load_settings()
	assert(store.creative_mode)
	assert(store.access.MusicVolume == 38 and store.access.HighContrast)
	assert(store.access.FontSize == "large")
	assert(store.settings.AllowedEnemyTypes == ["Wolf"])
	assert(store.unlocked("Warrior", "Standard"))
	assert(not store.unlocked("Warrior", "Curious"))
	assert(store.unlocked("Rogue", "Curious"))
	assert(is_equal_approx(store.settings.GlobalHeroHPModifier, 1.6))
	assert(store.rules_for(false).MaxRooms == 200 and store.rules_for(false).AllowedEnemyTypes.size() == 6)
	assert(store.rules_for(true).MaxRooms == 10)
	var adventure := Adventure.new()
	adventure.rng.seed = 827
	adventure.start("Élodie", "Warrior", "Brave", "RingOfVigor", store.settings)
	assert(adventure.state.max_rooms == 10 and adventure.state.enemies[0].kind == "Wolf")
	assert(not store.save({}))
	assert(store.save(adventure.state))
	var id: String = adventure.state.id
	var other := Adventure.new()
	assert(other.restore(store.saves()[0], store.settings))
	assert(other.state.hero.name == "Élodie" and other.state.id == id)
	assert(other.state.created_at == adventure.state.created_at)
	adventure.attack(0)
	other.attack(0)
	assert(other.events == adventure.events)
	assert(store.save(adventure.state))
	assert(store.saves().size() == 1 and store.saves()[0].turn == 1)

	# Une copie de secours valide survit à la corruption du fichier courant.
	var path := temp.path_join("saves/player").path_join(id + ".json")
	var broken := FileAccess.open(path, FileAccess.WRITE)
	broken.store_string("{")
	broken.close()
	assert(store.saves()[0].turn == 0)
	assert(store.save(adventure.state))
	assert(store.saves()[0].turn == 1)
	# Même identifiant dans deux anciens répertoires, sans écrasement.
	for folder in ["user1", "user2", "admin"]:
		other.state._folder = folder
		assert(store.save(other.state))
	assert(store.saves().size() == 4 and store.player_name == "Nuit")
	var legacy: Dictionary = store.saves().filter(func(game): return game._folder == "user1")[0]
	assert(other.restore(legacy, store.settings))
	other.state.score = 123
	assert(store.save(other.state))
	assert(store.saves().filter(func(game): return game._folder == "user1")[0].score == 123)
	var old_save: Dictionary = store.saves().filter(func(game): return game._folder == "user2")[0]
	old_save.erase("creative")
	assert(store.save(old_save))
	var creative := Adventure.new()
	creative.start("Libre", "Warrior", "Standard", "RingOfVigor", store.rules_for(true), true)
	creative.state.score = 99999
	assert(store.save(creative.state))
	assert(store.saves().size() == 5 and store.statistical_saves().size() == 4)
	assert(store.statistical_saves().any(func(game): return game._folder == "user2"))
	var invalid := creative.state.duplicate(true)
	invalid.creative = "true"
	assert(not Adventure.is_valid(invalid))
	var csv := store.export_csv()
	assert(FileAccess.get_file_as_string(csv).contains("Élodie;"))
	assert(not FileAccess.get_file_as_string(csv).contains("Libre;"))

	var menu := Settings.new()
	root.add_child(menu)
	store.creative_mode = false
	menu.setup(store)
	for key in Settings.CREATIVE_TABS:
		assert(menu._nav[key].disabled)
	menu._page("hero")
	assert(menu._tab == "access")
	menu._page("data")
	assert(menu._content.find_children("*", "CheckBox", true, false).is_empty())
	menu._page("access")
	menu._creative_toggle.button_pressed = true
	assert(not menu._nav.gameplay.disabled and not store.creative_mode)
	menu._creative_toggle.button_pressed = false
	assert(menu._nav.gameplay.disabled and not store.creative_mode)
	menu._creative_toggle.button_pressed = true
	for key in Settings.TABS:
		menu._page(key)
		assert(menu._content.get_child_count() > 0)
	var traits := menu._content.find_children("*", "CheckBox", true, false)
	assert(traits.size() == 36 and traits[0].disabled)
	assert(not traits[3].button_pressed)
	traits[3].button_pressed = true
	assert(store.creative_unlocked("Warrior", "Curious"))
	menu._page("sprites")
	var enemies := menu._content.find_children("*", "CheckBox", true, false)
	assert(enemies.size() == 6 and enemies[-1].button_pressed)
	enemies[-1].button_pressed = false
	assert(enemies[-1].button_pressed and menu._rules.AllowedEnemyTypes == ["Wolf"])
	menu._set_scale(0.65, 0.5)
	assert(menu._rules.HeroSpriteScaleHeight == 0.5 and store.settings.HeroSpriteScaleHeight == 1.0)
	menu._page("access")
	var slider: HSlider = menu.find_children("*", "HSlider", true, false)[0]
	slider.value = 25
	assert(store.access.MasterVolume == 100)
	var sizes: OptionButton = menu.find_children("*", "OptionButton", true, false)[0]
	var fonts: OptionButton = menu.find_children("*", "OptionButton", true, false)[1]
	sizes.select(3)
	sizes.item_selected.emit(3)
	fonts.select(1)
	fonts.item_selected.emit(1)
	assert(menu._kit.font_size(20) == 24 and menu.theme.default_font is SystemFont)
	for toggle in menu.find_children("*", "CheckButton", true, false):
		if toggle.text == "Agrandir l’interface":
			toggle.button_pressed = true
	assert(menu._kit.font_size(20) == 26 and store.access.FontSize == "large")
	assert(menu._title.get_theme_font("font") is SystemFont)
	menu._apply()
	assert(store.access.MasterVolume == 25 and store.access.FontSize == "xl")
	assert(store.access.FontFamily == "serif" and store.access.LargeUi)
	assert(store.creative_mode)
	menu.free()
	store.access.Resolution = "3440x1440"
	assert(store.save_settings())
	store.load_settings()
	assert(store.access.Resolution == "3440x1440")
	store.access.FontSize = "unknown"
	store.access.Resolution = "invalid"
	store.access.TextureFilter = "invalid"
	store.access.MasterVolume = 300
	store.settings.MaxRooms = -5
	store.settings.AllowedEnemyTypes = ["Wolf", "Unknown", "Wolf", "Goblin"]
	assert(store.save_settings())
	store.load_settings()
	assert(store.access.FontSize == Store.ACCESS.FontSize and store.access.MasterVolume == 100)
	assert(store.access.Resolution == Store.ACCESS.Resolution and store.access.TextureFilter == Store.ACCESS.TextureFilter)
	assert(store.settings.MaxRooms == 1 and store.settings.AllowedEnemyTypes == ["Wolf", "Goblin"])
	_check_progress(temp.path_join("progress"))

	var old_mage := Adventure.new()
	old_mage.start("Ancienne mage", "Sorcerer", "Standard", "RingOfVigor", Store.GAMEPLAY)
	old_mage.state.erase("loadout_version")
	old_mage.state.equipment.SideWeapon = "RustyDagger"
	old_mage.state.inventory.append("RustyDagger")
	assert(store.save(old_mage.state))
	var legacy_mage: Dictionary = store.saves().filter(func(game): return game.hero.name == "Ancienne mage")[0]
	var restored_mage := Adventure.new()
	assert(restored_mage.restore(legacy_mage, Store.GAMEPLAY))
	assert(not restored_mage.state.equipment.has("SideWeapon"))
	assert(restored_mage.state.inventory.count("RustyDagger") == 2 and legacy_mage.equipment.has("SideWeapon"))
	assert(restored_mage.state.loadout_version == 1 and Adventure.is_valid(restored_mage.state))
	assert(store.save(restored_mage.state))
	assert(restored_mage.restore(store.saves().filter(func(game): return game.hero.name == "Ancienne mage")[0], Store.GAMEPLAY))
	assert(restored_mage.state.inventory.count("RustyDagger") == 2)
	restored_mage.state.inventory.append("Heartstone")
	assert(Items.equip(restored_mage.state, 2, "Artifact3") and store.save(restored_mage.state))
	assert(restored_mage.restore(store.saves().filter(func(game): return game.hero.name == "Ancienne mage")[0], Store.GAMEPLAY))
	assert(restored_mage.state.equipment.Artifact3 == "Heartstone")
	assert(restored_mage.stats().max_hp == restored_mage.state.hero.max_hp + 40)
	var invalid_loadout: Dictionary = restored_mage.state.duplicate(true)
	invalid_loadout.equipment.SideWeapon = "RustyDagger"
	assert(not Adventure.is_valid(invalid_loadout))
	var old_rogue := Adventure.new()
	old_rogue.start("Ancien voleur", "Rogue", "Standard", "RingOfVigor", Store.GAMEPLAY)
	old_rogue.state.erase("loadout_version")
	old_rogue.state.equipment.SideWeapon = "RustyDagger"
	assert(store.save(old_rogue.state))
	var restored_rogue := Adventure.new()
	assert(restored_rogue.restore(store.saves().filter(func(game): return game.hero.name == "Ancien voleur")[0], Store.GAMEPLAY))
	assert(restored_rogue.state.equipment.SideWeapon == "RustyDagger" and restored_rogue.state.inventory.is_empty())

	for game in store.saves():
		assert(store.erase(game))
	assert(store.saves().is_empty() and not FileAccess.file_exists(path + ".bak"))
	# Supprimer uniquement les fichiers du répertoire temporaire de ce test.
	for file in [csv, temp.path_join("settings.json"), temp.path_join("settings.json.bak")]:
		assert(DirAccess.remove_absolute(file) == OK)
	for folder in ["saves/player", "saves/user1", "saves/user2", "saves/admin", "saves", ""]:
		assert(DirAccess.remove_absolute(temp.path_join(folder)) == OK)
	_check_gold()
	print("OK — sauvegardes, reprise, secours, profils, réglages et monnaie")
	quit(0)


func _check_gold() -> void:
	var temp := "res://.godot/test-gold-" + Crypto.new().generate_random_bytes(8).hex_encode()
	var store := FailingStore.new(temp)
	store.load_settings()
	assert(store.save_settings())
	var game := Adventure.new()
	game.start("Marchand", "Warrior", "Standard", "RingOfVigor", {"GlobalHeroTurnChance": 1.0})
	var legacy := game.state.duplicate(true)
	legacy.erase("gold_earned")
	legacy.erase("gold_loot")
	legacy.erase("economy_disabled")
	var migrated := Adventure.new()
	assert(migrated.restore(legacy, {}) and migrated.state.gold_earned == 0 and migrated.state.gold_loot == 0)
	legacy.gold_earned = -1
	assert(not Adventure.is_valid(legacy))
	game.state.inventory = ["AncientCoin", "AncientCoin"]
	game.state.enemies.clear()
	game.state.phase = "cleared"
	game.state.loot = ["AncientCoin"]
	assert(store.save(game.state) and store.gold() == 0)
	var value: int = Items.item("AncientCoin").value
	var before := game.state.duplicate(true)
	assert(not store.sell(game.state, -1).ok and game.state == before)
	store.fail_game = true
	assert(not store.sell(game.state, 0).ok and game.state == before and store.gold() == 0)
	store.fail_game = false
	assert(store.sell(game.state, 0).ok)
	assert(game.state.inventory == ["AncientCoin"] and game.state.loot.is_empty())
	assert(game.state.score == before.score and store.gold() == value)
	var reloaded := Store.new(temp)
	reloaded.load_settings()
	assert(reloaded.gold() == value)
	assert(store.sell(game.state, 0).ok and store.gold() == value * 2)
	assert(store.erase(game.state))
	reloaded = Store.new(temp)
	reloaded.load_settings()
	assert(reloaded.gold() == value * 2)

	var partial := Adventure.new()
	partial.start("Reprise", "Warrior", "Standard", "RingOfVigor", {"GlobalHeroTurnChance": 1.0})
	partial.state.inventory = ["AncientCoin"]
	partial.state.enemies.clear()
	partial.state.phase = "cleared"
	assert(store.save(partial.state))
	store.fail_settings = true
	var result := store.sell(partial.state, 0)
	assert(not result.ok and partial.state.inventory.is_empty())
	assert(store.gold() == -1)
	store.fail_settings = false
	reloaded = Store.new(temp)
	reloaded.load_settings()
	assert(reloaded.gold() == value * 3)
	var restored: Dictionary = reloaded.saves()[0]
	assert(restored.inventory.is_empty())
	assert(reloaded.save(restored) and reloaded.gold() == value * 3)

	var creative := Adventure.new()
	creative.start("Libre", "Warrior", "Standard", "RingOfVigor", {}, true)
	creative.state.inventory = ["AncientCoin"]
	creative.state.enemies.clear()
	creative.state.phase = "cleared"
	assert(not reloaded.sell(creative.state, 0).ok and reloaded.gold() == value * 3)


func _check_progress(path: String) -> void:
	var store := Store.new(path)
	store.load_settings()
	assert(store.class_unlocked("Warrior") and not store.class_unlocked("Rogue"))
	assert(store.unlocked("Warrior", "Standard") and not store.unlocked("Warrior", "Brave"))
	assert(store.artifact_unlocked("RingOfVigor") and not store.artifact_unlocked("CharmOfFocus"))
	var old := Adventure.new()
	old.start("Ancienne", "Warrior", "Standard", "RingOfVigor", {})
	old.state.erase("starting_artifact")
	old.state.erase("creative")
	old.state.room = 30
	var old_id := Crypto.new().generate_random_bytes(16).hex_encode()
	var timestamp := Time.get_datetime_string_from_system(false, true)
	var old_data := old.state.merged({
		"id": old_id, "created_at": timestamp, "updated_at": timestamp,
		"updated_unix": Time.get_unix_time_from_system(),
	})
	var old_path := ProjectSettings.globalize_path(path).path_join("saves").path_join("player").path_join(old_id + ".json")
	assert(store._write(old_path, old_data, old_id))
	store.load_settings()
	var duplicate: Dictionary = store.saves()[0]
	duplicate._folder = "user1"
	assert(store.save(duplicate))
	assert(store.unlock_progress("kind", "Rogue") == 1)
	assert(store.unlock_progress("artifact", "CharmOfFocus") == 0)
	var first := Adventure.new()
	first.start("Première", "Warrior", "Standard", "RingOfVigor", {})
	first.state.room = 29
	assert(store.save(first.state) and store.unlock_progress("kind", "Rogue") == 1)
	first.state.room = 30
	assert(store.save(first.state) and store.save(first.state))
	assert(store.class_unlocked("Rogue") and store.unlocked("Warrior", "Brave"))
	assert(not store.artifact_unlocked("CharmOfFocus"))
	var creative := Adventure.new()
	creative.start("Libre", "Warrior", "Standard", "RingOfVigor", {}, true)
	creative.state.room = 30
	assert(store.save(creative.state) and not store.artifact_unlocked("CharmOfFocus"))
	var second := Adventure.new()
	second.start("Deuxième", "Warrior", "Standard", "RingOfVigor", {})
	second.state.room = 101
	assert(store.save(second.state) and store.artifact_unlocked("CharmOfFocus"))
	for i in 2:
		var next := Adventure.new()
		next.start("Suite", "Rogue", "Brave", "CharmOfFocus", {})
		next.state.room = 30
		assert(store.save(next.state))
	assert(store.class_unlocked("Sorcerer") and store.unlocked("Rogue", "Cautious"))
	assert(store.artifact_unlocked("PebbleOfWind"))
	for game in store.saves():
		assert(store.erase(game))
	store = Store.new(path)
	store.load_settings()
	assert(store.class_unlocked("Sorcerer") and store.artifact_unlocked("PebbleOfWind"))
	for file in ["settings.json", "settings.json.bak", "saves/player", "saves/user1", "saves", ""]:
		assert(DirAccess.remove_absolute(ProjectSettings.globalize_path(path).path_join(file)) == OK)
