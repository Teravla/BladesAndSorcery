extends SceneTree


func _initialize() -> void:
	quit(1)
	var seen := {}
	for character in ["Necromancer", "Lich", "Archer", "Rogue", "Alchemist", "Sorcerer"]:
		var path := "res://assets/characters/%s.png" % character
		var uid := ResourceLoader.get_resource_uid(path)
		assert(uid != ResourceUID.INVALID_ID and not seen.has(uid))
		assert(ResourceUID.get_id_path(uid) == path)
		assert(ResourceLoader.load(path) is Texture2D)
		seen[uid] = true
	print("OK — identifiants et chargement des portraits")
	quit(0)
