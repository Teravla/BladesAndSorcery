extends RefCounted

const MAX_TREASURE := 1317624576693539401


static func calculate(state: Dictionary, user_id: String) -> Dictionary:
	if state.get("phase") != "ended" or state.get("endReason") not in ["victory", "extracted", "team_wipe"] \
			or not state.get("players") is Array or state.players.is_empty() or state.players.size() > 4 \
			or not state.get("runLoot") is Array or not _count(state.get("room")):
		return {"error": "État de récompense invalide."}
	var player := {}
	var ids := {}
	for member in state.players:
		if not member is Dictionary or not member.get("userId") is String or member.userId.is_empty() \
				or ids.has(member.userId) or not member.get("dead") is bool:
			return {"error": "Participants de l'expédition invalides."}
		ids[member.userId] = true
		if member.userId == user_id:
			player = member
	if player.is_empty():
		return {"error": "Joueur absent de l'expédition."}
	var last_room := int(state.room)
	if player.dead:
		if not _count(player.get("deathRoom")) or int(player.deathRoom) < 1 \
				or int(player.deathRoom) > last_room:
			return {"error": "Salle de décès invalide."}
		last_room = int(player.deathRoom)
	var total := 0
	for item in state.runLoot:
		if not item is Dictionary or not item.get("type") is String:
			return {"error": "Butin de l'expédition invalide."}
		if item.type != "Treasure":
			continue
		if not _count(item.get("room")) or int(item.room) < 1 or int(item.room) > int(state.room) \
				or not _count(item.get("value")) or int(item.value) > MAX_TREASURE - total:
			return {"error": "Trésor de l'expédition invalide."}
		if int(item.room) <= last_room:
			total += int(item.value)
	var numerator: int = total * 7 if player.dead else total
	var denominator: int = state.players.size() * (10 if player.dead else 1)
	return {"amount": numerator / denominator}


static func _count(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) \
		and float(value) >= 0 and float(value) == floorf(float(value)) and float(value) <= MAX_TREASURE
