extends RefCounted

const PATH := "res://legacy_models/catalog.json"
static var data: Dictionary = _load()


static func _load() -> Dictionary:
	var file := FileAccess.open(PATH, FileAccess.READ)
	if file == null:
		push_error("Impossible d'ouvrir le catalogue historique : %s" % PATH)
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not json.data is Dictionary:
		push_error("Catalogue historique invalide : %s" % PATH)
		return {}
	return json.data
