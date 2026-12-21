extends Node

signal state_received(state)
signal match_error(message)
signal matched
signal search_started
signal search_stopped
signal joining

var nakama
var searching := false
var match_id := ""
var _revision := 0
var _phase := ""
var _pending := {}
var _inflight := false
var _cancelled := false
var _next_poll := 0
var _offline := false


func start(client) -> void:
	nakama = client


func search(dungeon := "dungeon_01") -> void:
	if searching or _inflight or not match_id.is_empty():
		return
	searching = true
	_cancelled = false
	search_started.emit()
	joining.emit()
	_request({"type": "join", "dungeon": dungeon})


func cancel() -> void:
	_cancelled = true
	searching = false
	search_stopped.emit()


func stop() -> void:
	_cancelled = true
	if _phase == "selection" and is_instance_valid(nakama):
		nakama.game_command({"type": "leave", "runId": match_id, "revision": _revision})
	match_id = ""
	_pending.clear()


func select_hero(hero: String) -> void:
	_submit({"type": "select", "hero": hero})


func ready(value: bool) -> void:
	_submit({"type": "ready" if value else "unready"})


func start_solo() -> void:
	_submit({"type": "start_solo"})


func vote_leader(user_id: String) -> void:
	_submit({"type": "leader", "target": user_id})


func attack(target: String) -> void:
	_submit({"type": "attack", "target": target})


func potion(target: String = "") -> void:
	_submit({"type": "potion", "target": target if not target.is_empty() else nakama.uid})


func escape(value: bool) -> void:
	_submit({"type": "escape" if value else "continue"})


func next_room(target: String = "") -> void:
	_submit({"type": "next_room", "target": target})


func bodyguard(target: String) -> void:
	_submit({"type": "bodyguard", "target": target})


func reanimate() -> void:
	_submit({"type": "reanimate"})


func _submit(action: Dictionary) -> void:
	if match_id.is_empty() or _phase == "ended" or not _pending.is_empty():
		return
	action.runId = match_id
	action.revision = _revision
	_pending = action


func _process(_delta: float) -> void:
	if _inflight or _cancelled or match_id.is_empty() or _phase == "ended":
		return
	if not nakama.is_socket_ready():
		_offline = true
		_pending.clear()
		return
	if _offline:
		_revision = 0
		_offline = false
		_pending.clear()
	if not _pending.is_empty():
		var action := _pending
		_pending = {}
		_request(action)
	elif Time.get_ticks_msec() >= _next_poll:
		_request({"type": "poll", "runId": match_id, "revision": _revision})


func _request(action: Dictionary) -> void:
	_inflight = true
	var result: Dictionary = await nakama.game_command(action)
	_inflight = false
	_next_poll = Time.get_ticks_msec() + (500 if result.status == 200 else 2000)
	var snapshot: Dictionary = result.get("state", {})
	if _cancelled:
		if action.type == "join" and snapshot.get("phase") == "selection":
			nakama.game_command({"type": "leave", "runId": snapshot.runId, "revision": int(snapshot.revision)})
		return
	if searching:
		searching = false
		if snapshot.is_empty():
			search_stopped.emit()
		else:
			match_id = snapshot.runId
			matched.emit()
	if not snapshot.is_empty() and snapshot.runId == match_id and int(snapshot.revision) >= _revision:
		_revision = int(snapshot.revision)
		_phase = snapshot.phase
		snapshot.selectionRemainingMs = result.selectionRemainingMs
		# A click may be queued while a hero choice, a poll or the first solo click is in flight.
		if _pending.get("type") == "start_solo":
			if not result.has("error") and _phase == "selection" and snapshot.players.size() == 1:
				_pending.revision = _revision
			else:
				_pending.clear()
		state_received.emit(snapshot)
	if result.has("error"):
		# Older Nakama modules report a combat error for an unknown lobby command.
		if action.type == "start_solo" and result.status == 200 and snapshot.get("phase") == "selection" \
				and snapshot.get("players", []).size() == 1 and int(snapshot.revision) == action.revision:
			match_error.emit("Départ immédiat indisponible. Si vous restez seul, vous partirez en chef à la fin du compte à rebours.")
		else:
			match_error.emit(result.error)
		if result.status != 200:
			_revision = 0
