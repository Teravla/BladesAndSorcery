extends SceneTree

const NakamaAPI = preload("res://network/nakama_api.gd")


func _initialize() -> void:
	quit(1)
	var previous := OS.get_environment("NAKAMA_SERVER_KEY")
	var previous_local := OS.get_environment("BAS7_NAKAMA_LOCAL")
	var previous_port := OS.get_environment("BAS7_NAKAMA_PORT")
	OS.unset_environment("BAS7_NAKAMA_LOCAL")
	OS.set_environment("NAKAMA_SERVER_KEY", "fixture-key")
	var client := NakamaAPI.new()
	assert(client._basic() == "Basic " + Marshalls.raw_to_base64("fixture-key:".to_utf8_buffer()))
	assert(client.server_url() == "https://" + NakamaAPI.HOST)
	assert(client.server_url(true) == "wss://" + NakamaAPI.HOST)
	OS.set_environment("BAS7_NAKAMA_LOCAL", "1")
	OS.unset_environment("BAS7_NAKAMA_PORT")
	assert(client._basic() == "Basic " + Marshalls.raw_to_base64("defaultkey:".to_utf8_buffer()))
	assert(client.server_url() == "http://127.0.0.1:7350")
	assert(client.server_url(true) == "ws://127.0.0.1:7350")
	OS.set_environment("BAS7_NAKAMA_PORT", "17350")
	assert(client.server_url() == "http://127.0.0.1:17350")
	OS.unset_environment("BAS7_NAKAMA_LOCAL")
	OS.unset_environment("NAKAMA_SERVER_KEY")
	if FileAccess.file_exists(NakamaAPI.KEY_FILE):
		var key := FileAccess.get_file_as_string(NakamaAPI.KEY_FILE).strip_edges()
		assert(not key.is_empty())
		assert(client._basic() == "Basic " + Marshalls.raw_to_base64((key + ":").to_utf8_buffer()))
	else:
		assert(client._basic().is_empty())
	if not previous.is_empty():
		OS.set_environment("NAKAMA_SERVER_KEY", previous)
	if not previous_local.is_empty():
		OS.set_environment("BAS7_NAKAMA_LOCAL", previous_local)
	if previous_port.is_empty():
		OS.unset_environment("BAS7_NAKAMA_PORT")
	else:
		OS.set_environment("BAS7_NAKAMA_PORT", previous_port)
	client.free()
	print("OK — chargement de la clé client Nakama")
	quit(0)
