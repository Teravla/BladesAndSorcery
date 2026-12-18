extends SceneTree
## Test volontaire sur l'instance configurée. Comptes jetables et file isolée.
const Client = preload("res://network/nakama.gd")
const HERO := {"name": "Guerrier", "kind": "Warrior", "personality": "Standard", "artifact": "RingOfVigor"}
var clients := []
var temporary := []
var channel := "bas7test" + Crypto.new().generate_random_bytes(6).hex_encode()
var password := Crypto.new().generate_random_bytes(18).hex_encode()
var done := false
var failures := []


func _initialize() -> void:
	create_timer(160.0).timeout.connect(_finish.bind(false))
	_run.call_deferred()


func _finish(success: bool) -> void:
	if done:
		return
	done = true
	for client in clients:
		client.close()
		if client.uid in temporary:
			await client._valid_session()
			var response: Dictionary = await client._http(HTTPClient.METHOD_DELETE, "account")
			if response.status != 200:
				push_error("Échec du nettoyage du compte temporaire " + client.username)
				success = false
		client.queue_free()
	if success:
		print("OK — Nakama, comptes temporaires supprimés")
	else:
		push_error("Échec du test Nakama " + str(failures))
	await process_frame
	quit(0 if success else 1)


func _until(check: Callable, label: String, timeout := 12) -> bool:
	var deadline := Time.get_ticks_msec() + timeout * 1000
	while not done and Time.get_ticks_msec() < deadline:
		if check.call():
			print("OK — ", label)
			return true
		await create_timer(0.02).timeout
	if not done:
		for c in clients:
			print("Groupe %d, présences %d, révision %d, confirmations %d, prêt %s" % [
				c.party.size(), c._sessions.size(), c._seq(), c._acks.size(), c.ready_to_act])
		push_error("Délai dépassé : " + label)
		await _finish(false)
	return false


func _synced(seq: int) -> bool:
	var a = clients[0]
	var b = clients[1]
	return a.ready_to_act and b.ready_to_act and a._seq() == seq and b._seq() == seq and a.run.state == b.run.state


func _profile() -> bool:
	var app = preload("res://main.tscn").instantiate()
	app.store = preload("res://core/account_store.gd").new("res://.godot/" + channel)
	app.store.access.DisableAnimations = true
	app.store.access.MasterVolume = 0
	app.store.save_settings()
	root.add_child(app)
	app.begin("Invité", "Warrior", "Standard", "RingOfVigor")
	if not app.store.saves().is_empty() or app.game.state.has("id") or not app.game.state.economy_disabled:
		return false
	app.home()
	var nick := channel + "p"
	var address := nick + "@example.invalid"
	app.screen._online(true)
	var client = app.nakama
	await client.login(address, password, nick, true)
	if client.username != nick or client.socket == null:
		return false
	clients.append(client)
	temporary.append(client.uid)
	if app.overlay.visible or app.store.player_name != nick:
		return false
	app.screen._online()
	var view = app.overlay.get_child(0)
	if view.account != nick:
		return false
	view._leave()
	if client.socket == null or app.store.is_guest():
		return false
	app.preferences("data")
	app.preferences_view._name = "Aurore"
	app.preferences_view._apply()
	if app.store.player_name != "Aurore":
		return false
	app.begin("Solo", "Warrior", "Standard", "RingOfVigor")
	var state: Dictionary = app.game.state
	state.gold_earned = 32
	state.room = 30
	app.screen.checkpoint()
	app.screen.checkpoint()
	if app.store.gold() != 32:
		return false
	app.home()
	var uid: String = client.uid
	await app.logout()
	clients.erase(client)
	if not app.store.is_guest() or not app.store.saves().is_empty() or app.store.gold() != 0:
		return false
	client = app.nakama
	clients.append(client)
	await client.login(address, password, "", false)
	if client.uid != uid or app.store.player_name != "Aurore" or app.store.gold() != 32 \
			or app.store.unlock_progress("kind", "Rogue") != 1 or app.store.saves().size() != 1:
		return false
	var game: Dictionary = app.store.saves()[0]
	if game.room != 30 or game.hero.name != "Solo" or not app.store.erase(game) or not await app.flush_profile():
		return false
	client.close()
	var result: Dictionary = await client._http(HTTPClient.METHOD_DELETE, "account")
	if result.status != 200:
		return false
	clients.erase(client)
	temporary.erase(uid)
	app.queue_free()
	await process_frame
	print("OK — invité, session persistante, profil, sauvegarde solo, déconnexion et récupération Nakama")
	return true


func _battle_view(client):
	var app = preload("res://main.tscn").instantiate()
	app.store = preload("res://core/account_store.gd").new("res://.godot/" + channel)
	root.add_child(app)
	app.u.animated = true
	app.group_battle(client, client.username, {"type": "state", "code": client.code,
		"wallet": client.profile.wallet, "game": client.run.state})
	return app


func _run() -> void:
	if not await _profile():
		await _finish(false)
		return
	for suffix in ["a", "b", "c", "d"]:
		var client := Client.new()
		client.channel = channel
		clients.append(client)
		root.add_child(client)
		client.failed.connect(func(reason): failures.append(reason))
		client.disconnected.connect(func(reason): failures.append(reason))
		var nick: String = channel + suffix
		await client.login(nick + "@example.invalid", password, nick, true)
		if client.uid != "" and client.username == nick:
			temporary.append(client.uid)
		if client.socket == null or client.uid not in temporary:
			await _finish(false)
			return
	var a = clients[0]
	var b = clients[1]
	a.send({"type": "create", "hero": HERO})
	if not await _until(func(): return a.party.size() == 1, "création privée"):
		return
	b.send({"type": "join", "hero": HERO, "code": a.code})
	if not await _until(func(): return a.party.size() == 2 and b.party == a.party, "invitation"):
		return
	b.send({"type": "start"})
	if failures.size() != 1 or a.run != null:
		await _finish(false)
		return
	failures.clear()
	# Cette graine donne des coffres à partager, un petit coffre et un héros
	# mort avant son allié. Les autres salons testent le démarrage aléatoire.
	a.run = Client.Run.new()
	if not a.run.start(a.code, a.party, 3):
		await _finish(false)
		return
	a._commit()
	if not await _until(_synced.bind(0), "départ synchronisé"):
		return
	b.send({"type": "act", "command": {"type": "attack", "index": 0}})
	if not await _until(func(): return failures.size() == 1 and a._seq() == 0, "refus hors tour"):
		return
	failures.clear()
	a.send({"type": "act", "command": {"type": "attack", "index": 0}})
	if not await _until(_synced.bind(1), "combat synchronisé"):
		return
	a.socket.close(-1)
	if not await _until(func(): return not b.ready_to_act, "pause après coupure du chef"):
		return
	if not await _until(_synced.bind(1), "reconnexion automatique du chef", 20):
		return
	b.send({"type": "leave"})
	if not await _until(func(): return not a.ready_to_act, "pause après départ"):
		return
	b.close()
	b._expires = 0
	if not await b._valid_session():
		await _finish(false)
		return
	await b.login(channel + "b@example.invalid", password, "", false)
	b.send({"type": "resume"})
	if not await _until(_synced.bind(1), "relecture de la sauvegarde et reprise"):
		return
	var seq := 1
	var sold := false
	var tested_drag := false
	var tested_rescue := false
	var tested_shared := false
	while not a.run.finished() and seq < 250:
		var state: Dictionary = a.run.state
		var actor = a if state.active_id == a.username else b
		var cmd := {"type": "attack", "index": 0}
		if state.phase == "cleared":
			actor = a
			cmd = {"type": "next_room"}
			if state.room == 3:
				tested_shared = state.loot.is_empty() and "BronzeStatue" in state.shared and state.picks.is_empty()
				if not tested_shared:
					await _finish(false)
					return
				print("OK — petit coffre transféré sans vote sur les deux clients")
			if not tested_drag and state.heroes[0].hero.hp > 0 and state.heroes[1].hero.hp > 0:
				root.size = Vector2i(1440, 900)
				var app = _battle_view(a)
				app.screen.inventory()
				var bag = app.screen._bag
				await process_frame
				var source: Vector2 = bag._slots.Artifact1.get_global_rect().get_center()
				_drag(source, bag._scroll.get_global_rect().get_center())
				seq += 1
				if not await _until(_synced.bind(seq), "glisser-déposer vers le sac commun"):
					return
				await process_frame
				await process_frame
				var index: int = a.run.state.shared.find("RingOfVigor")
				if index < 0 or not bag._bag_buttons.has("RingOfVigor"):
					await _finish(false)
					return
				var move := {"type": "equip_shared", "room": state.room, "slot": "Artifact2",
					"index": index, "revision": a.run.state.shared_revision}
				_drag(bag._bag_buttons.RingOfVigor.get_global_rect().get_center(), bag._slots.Artifact2.get_global_rect().get_center())
				b.send({"type": "act", "command": move})
				seq += 1
				if not await _until(func(): return _synced(seq) and failures.size() == 1, "équipement concurrent sans duplication"):
					return
				failures.clear()
				state = a.run.state
				if state.heroes[0].equipment.get("Artifact2") != "RingOfVigor" or state.heroes[1].equipment.has("Artifact2"):
					await _finish(false)
					return
				app.queue_free()
				await process_frame
				tested_drag = true
			if not sold and state.heroes[0].hero.hp > 0 and not state.shared.is_empty():
				var before: int = a.profile.wallet
				var pot: int = state.common_gold
				var value: int = preload("res://core/items.gd").item(state.shared[0]).value
				var sale := {"type": "sell", "index": 0, "revision": state.shared_revision,
					"game": a.code, "amount": 999999}
				a.send({"type": "act", "command": sale})
				seq += 1
				if not await _until(_synced.bind(seq), "vente synchronisée"):
					return
				if a.profile.wallet != before or a.run.state.common_gold != pot + value:
					await _finish(false)
					return
				a.send({"type": "act", "command": sale})
				if not await _until(func(): return failures.size() == 1 and a._seq() == seq, "double vente refusée"):
					return
				failures.clear()
				sold = true
			state = a.run.state
			if state.room < state.max_rooms:
				for member in state.heroes:
					if member.hero.hp > 0 and member.id not in state.ready_votes:
						actor = a if member.id == a.username else b
						cmd = {"type": "ready", "room": state.room}
						break
		if state.phase == "fight":
			for i in state.heroes.size():
				var fallen: Dictionary = state.heroes[i]
				if fallen.hero.hp <= 0 and not fallen.revived:
					cmd = {"type": "revive", "index": i}
					break
		if cmd.type == "revive":
			var view = _battle_view(actor)
			var id: String = state.heroes[cmd.index].id
			view.screen._members[id].target.pressed.emit()
			for action in view.screen._inspect_panel.find_children("*", "Button", true, false):
				if action.text == "Ressusciter":
					action.pressed.emit()
					break
			for action in view.overlay.find_children("*", "Button", true, false):
				if action.text == "Ressusciter":
					action.pressed.emit()
					break
			seq += 1
			if not await _until(_synced.bind(seq), "résurrection depuis la croix sur les deux clients"):
				return
			tested_rescue = a.run.state.heroes[cmd.index].revived
			if not await _until(func(): return not view.screen.busy, "animation de résurrection"):
				return
			view.queue_free()
			await process_frame
			continue
		actor.send({"type": "act", "command": cmd})
		seq += 1
		if not await _until(_synced.bind(seq), "action %d · %s" % [seq, cmd.type]):
			return
	if not tested_rescue or not tested_shared or not a.run.finished() or a.profile.games != 1 or b.profile.games != 1:
		await _finish(false)
		return
	for c in [a, b]:
		c.send({"type": "leave"})
		if not await _until(func(): return not c.busy and c.run == null, "fin de partie"):
			return
		var amount: int = c.profile.wallet
		if not (await c.read_profile()).is_empty() or c.profile.games != 1 or c.profile.wallet != amount or not c.profile.run.is_empty():
			await _finish(false)
			return
	a.send({"type": "create", "hero": HERO})
	if not await _until(func(): return a.party.size() == 1, "nouveau groupe"):
		return
	for c in clients.slice(1):
		c.send({"type": "join", "code": a.code, "hero": HERO})
	if not await _until(func(): return clients.all(func(c): return c.party.size() == 4 and c.party == a.party), "groupe de quatre"):
		return
	a.send({"type": "start"})
	if not await _until(func(): return clients.all(func(c): return c.ready_to_act and c.run.state == a.run.state), "départ à quatre"):
		return
	a.send({"type": "act", "command": {"type": "attack", "index": 0}})
	if not await _until(func(): return clients.all(func(c): return c.ready_to_act and c._seq() == 1 and c.run.state == a.run.state), "tour à quatre"):
		return
	for c in clients:
		c.send({"type": "leave"})
	if not await _until(func(): return clients.all(func(c): return c.code.is_empty()), "pause collective"):
		return
	for c in clients:
		c.send({"type": "resume"})
	if not await _until(func(): return clients.all(func(c): return c.ready_to_act and c._seq() == 1 and c.run.state == a.run.state), "reprise à quatre"):
		return
	a.send({"type": "act", "command": {"type": "escape"}})
	if not await _until(func(): return clients.all(func(c): return c.ready_to_act and c._seq() == 2), "proposition à quatre"):
		return
	for c in clients.slice(1):
		c.send({"type": "act", "command": {"type": "agree", "room": 1}})
	if not await _until(func(): return clients.all(func(c): return c.ready_to_act and c._seq() == 5 and c.run.state.room == 2 and c.run.state == a.run.state), "trois confirmations simultanées"):
		return
	# Départ d’un invité, transfert à un membre choisi, reprise sans le créateur.
	var d = clients[3]
	d.send({"type": "depart"})
	if not await _until(func(): return d.code.is_empty() and clients.slice(0, 3).all(func(c): return c.ready_to_act and c.party.size() == 3 and c._seq() == 6 and c.run.state == a.run.state), "départ d’un invité à quatre"):
		return
	var index: int = a.run.data.active.find(b.username)
	a.send({"type": "transfer", "index": index})
	var other = clients[2]
	if not await _until(func(): return a.code.is_empty() and b.ready_to_act and other.ready_to_act and b.party.size() == 2 and b.party[0].uid == b.uid and b.run.state == other.run.state, "passation et départ de l’hôte"):
		return
	for c in [b, other]:
		c.send({"type": "leave"})
		c.send({"type": "resume"})
	if not await _until(func(): return b.ready_to_act and other.ready_to_act and b._seq() == 7 and b.run.state == other.run.state, "reprise avec le nouvel hôte"):
		return
	other.send({"type": "act", "command": {"type": "escape"}})
	if not await _until(func(): return failures.size() == 1 and b._seq() == 7, "fuite refusée à un invité"):
		return
	failures.clear()
	b.send({"type": "act", "command": {"type": "escape"}})
	if not await _until(func(): return b.ready_to_act and other.ready_to_act and other._seq() == 8 and b.run.state.room == 2, "vote sans perte de PV anticipée"):
		return
	other.send({"type": "act", "command": {"type": "agree"}})
	if not await _until(func(): return b.ready_to_act and other.ready_to_act and other._seq() == 9 and b.run.state.room == 3 and b.run.state == other.run.state, "fuite unanime avec le nouvel hôte"):
		return
	other.send({"type": "depart"})
	if not await _until(func(): return b.code.is_empty() and other.code.is_empty(), "départ à deux et dissolution"):
		return
	a.send({"type": "create", "hero": HERO})
	if not await _until(func(): return a.party.size() == 1, "nouveau groupe à quatre"):
		return
	for c in clients.slice(1):
		c.send({"type": "join", "code": a.code, "hero": HERO})
	if not await _until(func(): return clients.all(func(c): return c.party.size() == 4 and c.party == a.party), "groupe réuni"):
		return
	a.send({"type": "start"})
	if not await _until(func(): return clients.all(func(c): return c.ready_to_act and c.run.state == a.run.state), "nouveau départ"):
		return
	# Même après avoir quitté le salon, le chef peut abandonner depuis son profil.
	var offline = clients[3]
	offline.close()
	a.send({"type": "leave"})
	a.send({"type": "abandon"})
	if not await _until(func(): return clients.slice(0, 3).all(func(c): return not c.busy and c.code.is_empty() and c.profile.run.is_empty()), "abandon du chef depuis le menu"):
		return
	await offline.login(channel + "d@example.invalid", password, "", false)
	if not await _until(func(): return offline.socket != null and offline.profile.run.is_empty(), "abandon vu après reconnexion"):
		return
	a.send({"type": "create", "hero": HERO})
	if not await _until(func(): return a.party.size() == 1, "nouveau salon après abandon"):
		return
	b.send({"type": "join", "code": a.code, "hero": HERO})
	if not await _until(func(): return a.party.size() == 2 and a.party == b.party, "réinvitation"):
		return
	a.send({"type": "start"})
	if not await _until(_synced.bind(0), "nouvelle aventure"):
		return
	var host = _battle_view(a)
	var guest = _battle_view(b)
	host.screen.enemies[0].target.pressed.emit()
	if not await _until(func(): return _synced(1) and host.screen.state.turn == 1 and guest.screen.state.turn == 1,
			"attaque depuis la scène de combat et animations sur les deux écrans"):
		return
	guest.screen.inventory()
	host.screen.back()
	host.screen._confirm_abandon()
	for button in host.overlay.find_children("*", "Button", true, false):
		if button.text == "Dissoudre":
			button.pressed.emit()
			break
	if not await _until(func(): return a.code.is_empty() and b.code.is_empty() and b.profile.run.is_empty() \
			and host.screen.name == "Home" and guest.screen.name == "Home" and guest.overlay.visible,
			"abandon de l’hôte en combat avec l’inventaire invité ouvert"):
		return
	host.queue_free()
	guest.queue_free()
	await process_frame
	for c in [a, b]:
		c.send({"type": "matchmake", "hero": HERO})
	if not await _until(func(): return a.party.size() == 2 and a.party == b.party and a.code == b.code, "matchmaking", 40):
		return
	await _finish(failures.is_empty())


func _drag(source: Vector2, target: Vector2) -> void:
	_begin_drag(source, target)
	_release_drag(target)


func _begin_drag(source: Vector2, target: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.position = source
	press.button_index = MOUSE_BUTTON_LEFT
	press.button_mask = MOUSE_BUTTON_MASK_LEFT
	press.pressed = true
	root.push_input(press, true)
	for step in [0.5, 1.0]:
		var move := InputEventMouseMotion.new()
		move.position = source.lerp(target, step)
		move.relative = (target - source) * 0.5
		move.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(move, true)


func _release_drag(target: Vector2) -> void:
	var release := InputEventMouseButton.new()
	release.position = target
	release.button_index = MOUSE_BUTTON_LEFT
	root.push_input(release, true)
