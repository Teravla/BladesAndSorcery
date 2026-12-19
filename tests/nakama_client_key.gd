extends SceneTree

const NakamaAPI = preload("res://network/nakama_api.gd")


func _initialize() -> void:
	quit(1)
	var previous := OS.get_environment("NAKAMA_SERVER_KEY")
	OS.set_environment("NAKAMA_SERVER_KEY", "fixture-key")
	var client := NakamaAPI.new()
	assert(client._basic() == "Basic " + Marshalls.raw_to_base64("fixture-key:".to_utf8_buffer()))
	OS.unset_environment("NAKAMA_SERVER_KEY")
	if FileAccess.file_exists(NakamaAPI.KEY_FILE):
		var key := FileAccess.get_file_as_string(NakamaAPI.KEY_FILE).strip_edges()
		assert(not key.is_empty())
		assert(client._basic() == "Basic " + Marshalls.raw_to_base64((key + ":").to_utf8_buffer()))
	else:
		assert(client._basic().is_empty())
	if not previous.is_empty():
		OS.set_environment("NAKAMA_SERVER_KEY", previous)
	client.free()
	print("OK — chargement de la clé client Nakama")
	quit(0)
