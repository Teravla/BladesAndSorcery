extends SceneTree


func _initialize() -> void:
	quit(1)
	var scene := load("res://ui/v3_battle.tscn")
	assert(scene is PackedScene)
	var node := (scene as PackedScene).instantiate()
	assert(node is Control)
	node.free()
	print("OK — scène V3 chargée")
	quit(0)
