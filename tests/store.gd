extends SceneTree

const Store = preload("res://core/store.gd")
const Adventure = preload("res://core/adventure.gd")
const Settings = preload("res://ui/settings.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	quit(1)
	var temp := "res://.godot/test-store-" + Crypto.new().generate_random_bytes(8).hex_encode()
	var store := Store.new(temp)
	store.load_settings()
	assert(store.settings == Store.GAMEPLAY and store.access == Store.ACCESS)
	assert(store.saves("user1").is_empty())
	assert(not store.set_enabled("admin", false) and store.enabled("admin"))
	assert(not store.erase("../", "settings"))
	assert(not store.erase("user1", "../settings"))

	store.access.HighContrast = true
	store.access.MusicVolume = 38
	store.access.FontSize = "large"
	store.settings.AllowedEnemyTypes = ["Wolf"]
	store.settings.GlobalHeroHPModifier = 1.6
	store.settings.MaxRooms = 10
	assert(store.unlocked("user1", "Warrior", "Curious"))
	assert(not store.set_unlocked("user1", "Warrior", "Standard", false))
	assert(store.set_unlocked("user1", "Warrior", "Curious", false))
	assert(store.set_enabled("user2", false))
	store = Store.new(temp)
	store.load_settings()
	assert(store.access.MusicVolume == 38 and store.access.HighContrast)
	assert(store.access.FontSize == "large")
	assert(store.settings.AllowedEnemyTypes == ["Wolf"])
	assert(not store.enabled("user2") and store.enabled("user1"))
	assert(store.unlocked("user1", "Warrior", "Standard"))
	assert(not store.unlocked("user1", "Warrior", "Curious"))
	assert(store.unlocked("user1", "Rogue", "Curious"))
	assert(store.unlocked("user2", "Warrior", "Curious"))
	assert(is_equal_approx(store.settings.GlobalHeroHPModifier, 1.6))
	var adventure := Adventure.new()
	adventure.rng.seed = 827
	adventure.start("Élodie", "Warrior", "Brave", "RingOfVigor", store.settings)
	assert(adventure.state.max_rooms == 10 and adventure.state.enemies[0].kind == "Wolf")
	assert(not store.save("user2", adventure.state))
	assert(not store.save("user1", {}))
	assert(store.save("user1", adventure.state))
	assert(store.saves("user2").is_empty() and store.saves("admin").is_empty())
	var id: String = adventure.state.id
	var other := Adventure.new()
	assert(other.restore(store.saves("user1")[0], store.settings))
	assert(other.state.hero.name == "Élodie" and other.state.id == id)
	assert(other.state.created_at == adventure.state.created_at)
	adventure.attack(0)
	other.attack(0)
	assert(other.events == adventure.events)
	assert(store.save("user1", adventure.state))
	assert(store.saves("user1").size() == 1 and store.saves("user1")[0].turn == 1)

	# Une copie de secours valide survit à la corruption du fichier courant.
	var path := temp.path_join("saves/user1").path_join(id + ".json")
	var broken := FileAccess.open(path, FileAccess.WRITE)
	broken.store_string("{")
	broken.close()
	assert(store.saves("user1")[0].turn == 0)
	assert(store.save("user1", adventure.state))
	assert(store.saves("user1")[0].turn == 1)
	assert(store.set_enabled("user2", true))
	other.state.score = 117
	assert(store.save("user2", other.state))
	assert(store.statistics().user2.score == 117)
	var csv := store.export_csv()
	assert(FileAccess.get_file_as_string(csv).contains("Joueur 2;117;1;oui"))

	# Toutes les sections d’administration sont construites avec de vraies données.
	var menu := Settings.new()
	root.add_child(menu)
	menu.setup(store, true)
	for key in Settings.TABS:
		menu._page(key)
		assert(menu._content.get_child_count() > 0)
	menu._expand("user1")
	var traits := menu._content.find_children("*", "CheckBox", true, false)
	assert(traits.size() == 18 and traits[0].disabled)
	assert(not traits[3].button_pressed)
	traits[3].button_pressed = true
	assert(store.unlocked("user1", "Warrior", "Curious"))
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
	menu._apply()
	assert(store.access.MasterVolume == 25)
	menu.free()
	store.access.FontSize = "unknown"
	store.access.MasterVolume = 300
	store.settings.MaxRooms = -5
	store.settings.AllowedEnemyTypes = ["Wolf", "Unknown", "Wolf", "Goblin"]
	assert(store.save_settings())
	store.load_settings()
	assert(store.access.FontSize == Store.ACCESS.FontSize and store.access.MasterVolume == 100)
	assert(store.settings.MaxRooms == 1 and store.settings.AllowedEnemyTypes == ["Wolf", "Goblin"])

	assert(store.erase("user1", id) and store.saves("user1").is_empty())
	assert(not FileAccess.file_exists(path + ".bak"))
	assert(store.saves("user2").size() == 1)
	assert(store.erase("user2", id))
	# Supprimer uniquement les fichiers du répertoire temporaire de ce test.
	for file in [csv, temp.path_join("settings.json"), temp.path_join("settings.json.bak")]:
		assert(DirAccess.remove_absolute(file) == OK)
	for folder in ["saves/user1", "saves/user2", "saves", ""]:
		assert(DirAccess.remove_absolute(temp.path_join(folder)) == OK)
	print("OK — sauvegardes, reprise, secours, profils et réglages")
	quit(0)
