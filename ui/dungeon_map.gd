extends Control

signal room_selected(room_id: int)

const Kit = preload("res://ui/kit.gd")
const INK := Color("0a141e")
const BRASS := Color("947b51")
const STEEL := Color("91a8ba")
const GOLD := Kit.GOLD
const SEA := Kit.SEA
const RED := Kit.RED

var rooms: Array = []:
	set(value):
		rooms = value
		_reset_plan()
var infinite := false:
	set(value):
		infinite = value
		_reset_plan()
var _bounds := Rect2()
var _floors: Array[Rect2] = []
var _passages: Array[Dictionary] = []
var _route_failure := false
var current_room := -1
var selected_room := -1
var boss_room := -1
var compact := false
var _hovered := -1
var _zoom := 1.0
var _pan := Vector2.ZERO


func _reset_plan() -> void:
	_floors.clear()
	_passages.clear()
	_route_failure = false
	queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	if compact:
		mouse_default_cursor_shape = CURSOR_POINTING_HAND
	mouse_exited.connect(func():
		_hovered = -1
		queue_redraw()
	)
	queue_redraw()


func is_boss(id: int) -> bool:
	return id % 5 == 4 if infinite else id == boss_room


func is_locked(id: int) -> bool:
	return not infinite and id == boss_room and rooms.any(
		func(room): return int(room.id) != id and not room.get("cleared", false))


func adjacent(id: int) -> bool:
	# Nakama's JSON numbers arrive as floats.
	return current_room >= 0 and rooms[current_room].neighbors.any(func(n): return int(n) == id)


func _layout() -> Dictionary:
	if rooms.is_empty():
		return {}
	if _floors.size() != rooms.size():
		_floors.clear()
		_passages.clear()
		_build_plan()
	var area := Vector2(size.x * 0.55, size.y) if compact else size
	var margin := 7.0 if compact else 28.0
	var scale_factor := minf((area.x - margin * 2) / _bounds.size.x, (area.y - margin * 2) / _bounds.size.y)
	var center := _bounds.get_center()
	if compact and infinite and current_room >= 0:
		center = _floors[current_room].get_center()
		scale_factor = maxf(scale_factor, 11.0)
	scale_factor *= _zoom
	return {"scale": scale_factor, "offset": area * 0.5 + _pan - center * scale_factor}


func _room_rect(room: Dictionary, layout: Dictionary) -> Rect2:
	var floor_rect := _floors[int(room.id)]
	return Rect2(layout.offset + floor_rect.position * layout.scale, floor_rect.size * layout.scale)


func _build_plan() -> void:
	# Snap the server coordinates to bays separated by a free corridor on each side.
	# Keep the plan in dungeon units so both views and all zoom levels agree.
	_route_failure = false
	var centers := PackedVector2Array()
	var source := Rect2()
	for room in rooms:
		var center := Rect2(room.x, room.y, room.width, room.height).get_center()
		source = Rect2(center, Vector2.ZERO) if centers.is_empty() else source.expand(center)
		centers.append(center)
	var rows := 5 if infinite else maxi(4, ceili(sqrt(rooms.size() * 1.4)))
	var columns := roundi(rows * 1.5)
	if infinite:
		columns = maxi(columns, maxi(ceili(source.size.x / 7.0) + 1, ceili(rooms.size() / float(rows))))
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(-1, -1, columns * 2 + 1, rows * 2 + 1)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	grid.update()
	for room in rooms:
		var relative := (centers[int(room.id)] - source.position) / source.size.max(Vector2.ONE)
		var target := relative * Vector2(columns - 1, rows - 1)
		var slot := Vector2i(target.round())
		if grid.is_point_solid(slot * 2):
			var best := INF
			for y in rows:
				for x in columns:
					var d := target.distance_squared_to(Vector2(x, y))
					if d < best and not grid.is_point_solid(Vector2i(x, y) * 2):
						best = d
						slot = Vector2i(x, y)
		var point := slot * 2
		centers[int(room.id)] = Vector2(point)
		grid.set_point_solid(point)
		var span := Vector2.ONE * 0.86 + Vector2(room.width, room.height) * 0.055
		var floor_rect := Rect2(Vector2(point) - span / 2, span)
		_bounds = floor_rect if _floors.is_empty() else _bounds.merge(floor_rect)
		_floors.append(floor_rect)
	_route_passages(grid, centers)


func _route_passages(grid: AStarGrid2D, centers: PackedVector2Array) -> void:
	# Reserve the short connections first so long ones go around them.
	for room in rooms:
		var id := int(room.id)
		for next in room.neighbors:
			var other := int(next)
			if id < other and other < rooms.size():
				_passages.append({"a": id, "b": other, "length": centers[id].distance_squared_to(centers[other])})
	_passages.sort_custom(func(a, b): return a.length < b.length)
	for passage in _passages:
		var start := Vector2i(centers[passage.a])
		var end := Vector2i(centers[passage.b])
		grid.set_point_solid(start, false)
		grid.set_point_solid(end, false)
		var path := grid.get_id_path(start, end)
		if path.size() < 2:
			path = _retry_passage(grid, start, end)
		grid.set_point_solid(start)
		grid.set_point_solid(end)
		if path.size() < 2:
			push_error("Impossible de tracer le passage %d–%d." % [passage.a, passage.b])
			_route_failure = true
			passage.bounds = Rect2()
			passage.points = PackedVector2Array()
			continue
		# Discourage shared paths, which would suggest extra exits.
		var turns := PackedVector2Array()
		var bounds := Rect2(start, Vector2.ZERO)
		for i in path.size():
			if i > 0 and i < path.size() - 1 and grid.is_in_boundsv(path[i]):
				grid.set_point_weight_scale(path[i], 6.0)
			if i == 0 or i == path.size() - 1 or path[i] - path[i - 1] != path[i + 1] - path[i]:
				turns.append(path[i])
				bounds = bounds.expand(path[i])
		_bounds = _bounds.merge(bounds)
		passage.bounds = bounds.grow(0.25)
		passage.points = turns


func _retry_passage(grid: AStarGrid2D, start: Vector2i, end: Vector2i) -> Array[Vector2i]:
	var expanded := AStarGrid2D.new()
	expanded.region = grid.region.grow(2)
	expanded.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	expanded.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	expanded.update()
	for y in range(grid.region.position.y, grid.region.end.y):
		for x in range(grid.region.position.x, grid.region.end.x):
			var point := Vector2i(x, y)
			if grid.is_point_solid(point):
				expanded.set_point_solid(point)
			else:
				expanded.set_point_weight_scale(point, grid.get_point_weight_scale(point))
	return expanded.get_id_path(start, end)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), INK)
	var layout := _layout()
	if layout.is_empty():
		return
	var visible_area := Rect2(Vector2.ZERO, size).grow(12)
	var floors: Array[Rect2] = []
	for room in rooms:
		floors.append(_room_rect(room, layout))
	if not compact:
		_draw_chart(floors)
	var width := clampf(layout.scale * 0.34, 1.5, 4.0 if compact else 30.0)
	var doors: Array[Dictionary] = []
	var transform := Transform2D(0.0, Vector2.ONE * layout.scale, 0, layout.offset)
	# Keep available exits on top at crossings.
	var routes := []
	var exits := []
	for passage in _passages:
		if passage.points.size() < 2:
			continue
		if not visible_area.intersects(transform * passage.bounds):
			continue
		if passage.a == current_room or passage.b == current_room:
			exits.append(passage)
		else:
			routes.append(passage)
	for passage in routes + exits:
		var a: int = passage.a
		var b: int = passage.b
		var nearby := current_room in [a, b] and not is_locked(b if a == current_room else a)
		var cleared: bool = rooms[a].get("cleared", false) and rooms[b].get("cleared", false)
		var color := GOLD if nearby else (SEA if cleared else Color("788fa2"))
		var path: PackedVector2Array = transform * passage.points
		_draw_corridor(path, width, color)
		if not compact and width > 5:
			doors.append(_threshold(path[0], path[1], floors[a], color))
			doors.append(_threshold(path[-1], path[-2], floors[b], color))
	for room in rooms:
		var rect := floors[int(room.id)]
		if rect.intersects(visible_area):
			_draw_room(room, rect)
	for door in doors:
		_draw_door(door, width)
	if compact:
		_draw_summary()
	if _route_failure:
		draw_string(Kit.TEXT, Vector2(8, size.y - 10), "Carte incomplète : voir les journaux",
			HORIZONTAL_ALIGNMENT_LEFT, size.x - 16, 12, RED)
	_frame()


func _draw_corridor(path: PackedVector2Array, width: float, color: Color) -> void:
	var rim := clampf(width * 0.13, 0.5, 2.5)
	var stone := INK.lerp(color, 0.35 if color != GOLD else 0.50)
	# Square elbows, stone edging and individual flagstones.
	for layer in [width + rim * 3, width, width - rim * 2]:
		var tint := INK if layer > width else (color if layer == width else stone)
		for i in range(1, path.size()):
			var segment := Rect2(path[i - 1], path[i] - path[i - 1]).abs()
			draw_rect(segment.grow(layer / 2), tint)
	if compact or width < 6:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 27
	for i in range(1, path.size()):
		var start := path[i - 1]
		var step := path[i] - start
		var across := step.normalized().orthogonal() * (width * 0.5 - rim)
		var count := maxi(1, roundi(step.length() / (width * 0.69)))
		for j in count:
			var p := start + step * j / count
			var stone_rect := Rect2(p - across, step / count + across * 2).abs()
			draw_rect(stone_rect.grow(-0.7), Color(color, rng.randf_range(0.06, 0.31)))
			if j > 0 and rng.randf() > 0.33:
				var joint := p + across * rng.randf_range(-0.55, 0.55)
				draw_line(joint, joint + step / count, Color(INK, 0.55), 1.0)
			if j > 0:
				draw_line(p - across, p + across, Color(INK, 0.62), 1.0)


func _threshold(start: Vector2, next: Vector2, room: Rect2, color: Color) -> Dictionary:
	var dir := (next - start).normalized()
	var corner := room.end if dir.x + dir.y > 0 else room.position
	return {"pos": start + dir * (corner - start).dot(dir), "dir": dir, "color": color}


func _draw_door(door: Dictionary, width: float) -> void:
	var center: Vector2 = door.pos
	var across: Vector2 = door.dir.orthogonal()
	var depth := clampf(width * 0.5, 4, 9)
	draw_line(center - across * width * 0.6, center + across * width * 0.6, INK, depth * 2)
	for side in [-1, 1]:
		var post: Vector2 = center + across * width * 0.52 * side
		draw_line(post - door.dir * depth, post + door.dir * depth, door.color, 2.0)
		var bar: Vector2 = center + door.dir * side * 1.5
		draw_line(bar - across * width * 0.4, bar + across * width * 0.4, door.color, 1.0)


func _draw_chart(floors: Array[Rect2]) -> void:
	# Faint scratches on the dark ground, under the brass compass.
	var rng := RandomNumberGenerator.new()
	rng.seed = 713
	for i in 330:
		var p := Vector2(rng.randf(), rng.randf()) * size
		for j in rng.randi_range(2, 6):
			var stroke := Vector2(1, -1.5) * rng.randf_range(1, 7)
			draw_line(p, p + stroke, Color(STEEL, rng.randf_range(0.015, 0.07)), 1, true)
			p.x += 3
	var center := Vector2(size.x - 84, 84)
	for corner in [center, Vector2(84, 84), size - Vector2(84, 84), Vector2(84, size.y - 84)]:
		if not floors.any(func(rect): return rect.grow(52).has_point(corner)):
			center = corner
			break
	var ink := Color("5b5745")
	for radius in [37, 45]:
		draw_arc(center, radius, 0, TAU, 96, ink, 1, true)
	for i in 32:
		var dir := Vector2.UP.rotated(i * TAU / 32.0)
		draw_line(center + dir * 40, center + dir * 45, ink, 1, true)
		if i % 4 == 0:
			var tip := center + dir * (54 if i % 8 == 0 else 31)
			var side := dir.orthogonal() * 7
			draw_colored_polygon([center, center + side, tip], ink)
			draw_line(center - side, tip, ink, 1, true)
	_diamond(center, 5, BRASS)


func _frame() -> void:
	draw_rect(Rect2(Vector2.ZERO, size).grow(-0.5), BRASS, false, 1)
	for dir in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var corner: Vector2 = size * (Vector2.ONE - dir) / 2.0 + dir * 5
		var length := 10 if compact else 23
		draw_line(corner, corner + Vector2(dir.x * length, 0), GOLD, 1.5)
		draw_line(corner, corner + Vector2(0, dir.y * length), GOLD, 1.5)
		if not compact:
			_diamond(corner + dir * 6, 3.5, GOLD)


func _diamond(center: Vector2, radius: float, color: Color) -> void:
	draw_colored_polygon([center + Vector2.UP * radius, center + Vector2.RIGHT * radius,
		center + Vector2.DOWN * radius, center + Vector2.LEFT * radius], color)


func _draw_room(room: Dictionary, rect: Rect2) -> void:
	var id := int(room.id)
	var here := id == current_room
	var cleared: bool = room.get("cleared", false)
	var boss := is_boss(id) and not cleared
	var reachable := adjacent(id) and not is_locked(id)
	var color := GOLD if here else (SEA if cleared else (RED if boss else STEEL))
	var wall := GOLD if reachable or here else color
	var center := rect.get_center()
	var span := minf(rect.size.x, rect.size.y)
	if compact or span < 14:
		var outer := rect.grow(maxf(0, ((10.0 if here else 3.0) - span) / 2))
		draw_rect(outer.grow(0.65), INK)
		draw_rect(outer, wall)
		if here:
			draw_rect(outer.grow(-1.5), Color("543216"))
			_emblem(self, center, maxf(4.0, span * 0.39), true, false)
		elif span > 3:
			draw_rect(outer.grow(-1), color.darkened(0.38 if cleared or boss else 0.72))
			if span >= 9 and (boss or cleared):
				_emblem(self, center, span * 0.36, false, cleared)
		return

	var active := id == _hovered or id == selected_room
	var thickness := clampf(span * 0.095, 2.0, 6.0)
	var floor_color := INK.lerp(color, 0.16 if here or boss else 0.09)
	if here or boss:
		for i in range(12, 0, -1):
			draw_circle(center, span * (0.53 + i * 0.06), Color(color, 0.018))
	draw_rect(rect.grow(3), Color("050b11"))
	draw_rect(rect, wall.darkened(0.41))
	draw_rect(rect.grow(-thickness), INK)
	var floor_rect := rect.grow(-thickness - 1.5)
	draw_rect(floor_rect, floor_color)
	if span >= 28:
		_draw_masonry(rect, floor_rect, thickness, wall, id)
	draw_rect(rect, wall, false, 1.2)
	if here or boss:
		for i in range(12, 0, -1):
			draw_circle(center, span * i * 0.035, Color(color, 0.035))
	if active:
		var accent := Kit.IVORY
		for dir in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var corner: Vector2 = center - dir * (rect.size * 0.5 + Vector2.ONE * 3)
			var length := clampf(span * 0.26, 4, 12)
			draw_line(corner, corner + Vector2(dir.x * length, 0), accent, 2)
			draw_line(corner, corner + Vector2(0, dir.y * length), accent, 2)
	var radius := minf(span * 0.27, 21.0)
	if here or cleared or boss:
		_emblem(self, center, radius, here, cleared)
	else:
		var font_size := clampi(roundi(span * 0.41), 10, 21)
		draw_string(Kit.TITLE, center + Vector2(-rect.size.x / 2, font_size * 0.36),
			str(id + 1), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, font_size, Kit.IVORY)
	if boss and is_locked(id):
		var lock := rect.end - Vector2.ONE * 2
		draw_rect(Rect2(lock - Vector2(8, 9), Vector2(16, 16)), INK)
		draw_arc(lock - Vector2(0, 2), 3.5, PI, TAU, 12, Kit.IVORY, 2, true)
		draw_rect(Rect2(lock - Vector2(5, 2), Vector2(10, 8)), Kit.IVORY)


func _draw_masonry(rect: Rect2, floor_rect: Rect2, thickness: float, color: Color, id: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = id + 31
	var tile := thickness * 3.0
	for axis in [Vector2.RIGHT, Vector2.DOWN]:
		var inward := Vector2(axis.y, axis.x)
		var length := rect.size.dot(axis)
		var count := maxi(2, roundi(length / tile))
		for sign_dir in [1, -1]:
			var start := rect.position if sign_dir == 1 else rect.end
			# Broken ink strokes outside the walls and small chips in the stone.
			for j in range(0, int(length), 3):
				var edge: Vector2 = start + axis * j * sign_dir
				var stroke := Vector2(-0.65, 1.0) * rng.randf_range(3, 12)
				if stroke.dot(inward) * sign_dir > 0:
					stroke = -stroke
				draw_line(edge, edge + stroke, Color(color, rng.randf_range(0.08, 0.36)), 1.0, true)
				if rng.randf() < 0.35:
					draw_line(edge, edge - stroke * 0.43, INK, 1.0, true)
			for i in range(1, count):
				var seam: Vector2 = start + axis * sign_dir * length * (i + rng.randf_range(-0.15, 0.15)) / count
				var tilt: Vector2 = axis * rng.randf_range(-2, 2)
				draw_line(seam, seam + inward * thickness * sign_dir + tilt, INK, 1.4, true)
	for corner in [rect.position, rect.end, Vector2(rect.end.x, rect.position.y), Vector2(rect.position.x, rect.end.y)]:
		var pillar := Rect2(corner - Vector2.ONE * thickness * 0.45, Vector2.ONE * thickness * 0.9)
		draw_rect(pillar.grow(1.0), INK)
		draw_rect(pillar, color)
	var columns := maxi(1, roundi(floor_rect.size.x / tile))
	var rows := maxi(1, roundi(floor_rect.size.y / tile))
	var step := floor_rect.size / Vector2(columns, rows)
	for row in rows:
		for col in columns:
			var stone := Rect2(floor_rect.position + Vector2(col, row) * step, step)
			draw_rect(stone.grow(-0.6), Color(color, rng.randf_range(0.02, 0.14)))
			if rng.randf() < 0.24:
				var crack := stone.position + step * Vector2(rng.randf_range(0.2, 0.6), 0.38)
				draw_polyline([stone.position, crack, crack + Vector2(-1, 3)], Color(INK, 0.54), 1.0, true)


func add_legend(parent: Control, pos: Vector2) -> void:
	var legend := Control.new()
	parent.add_child(legend)
	legend.position = pos
	legend.size = Vector2(size.x, 44)
	legend.mouse_filter = MOUSE_FILTER_IGNORE
	legend.draw.connect(func():
		var titles := ["Votre position", "Passage direct", "Sécurisée", "Boss"]
		for i in titles.size():
			var center := Vector2(42 + i * 207, 22)
			if i == 1:
				legend.draw_rect(Rect2(center - Vector2(15, 6), Vector2(30, 12)), GOLD)
				for j in 5:
					legend.draw_rect(Rect2(center + Vector2(-14 + j * 6, -4), Vector2(4, 8)), BRASS)
			else:
				_emblem(legend, center, 12, i == 0, i == 2)
			legend.draw_string(Kit.TEXT, center + Vector2(24, 6), titles[i],
				HORIZONTAL_ALIGNMENT_LEFT, 165, 17, Kit.IVORY)
	)


static func _emblem(canvas: Control, center: Vector2, radius: float, here: bool, cleared: bool) -> void:
	canvas.draw_set_transform(center, 0, Vector2.ONE * radius / 12.0)
	if here:
		# A lit torch marks the party.
		canvas.draw_colored_polygon([Vector2(-3, 2), Vector2(3, 2), Vector2(1, 12), Vector2(-1, 12)], GOLD)
		canvas.draw_colored_polygon([Vector2(-4, 0), Vector2(-7, -5), Vector2(-4, -4),
			Vector2(-2, -13), Vector2(3, -6), Vector2(6, -9), Vector2(6, -3), Vector2(4, 0)], GOLD)
		canvas.draw_colored_polygon([Vector2(-3, 0), Vector2(0, -7), Vector2(3, 0)], Kit.IVORY)
		canvas.draw_line(Vector2(-5, 2), Vector2(5, 2), Kit.IVORY, 2)
	elif cleared:
		canvas.draw_polyline([Vector2(-9, 0), Vector2(-3, 6), Vector2(9, -7)], SEA, 3, true)
	else:
		canvas.draw_colored_polygon([Vector2(-10, -5), Vector2(-6, -10), Vector2(6, -10),
			Vector2(10, -5), Vector2(9, 4), Vector2(5, 5), Vector2(5, 10),
			Vector2(-5, 10), Vector2(-5, 5), Vector2(-9, 4)], RED)
		for side in [-1, 1]:
			canvas.draw_circle(Vector2(side * 4.5, -1), 2.7, INK, true, -1, true)
			canvas.draw_line(Vector2(side * 1.7, 7), Vector2(side * 1.7, 11), INK, 1.4)
		canvas.draw_colored_polygon([Vector2(0, 1), Vector2(-2, 5), Vector2(2, 5)], INK)
	canvas.draw_set_transform(Vector2.ZERO)


func _draw_summary() -> void:
	var x := size.x * 0.55
	draw_rect(Rect2(x, 0, size.x - x, size.y), Color("101e29"))
	draw_line(Vector2(x, 14), Vector2(x, size.y - 14), BRASS)
	var cleared := rooms.filter(func(room): return room.get("cleared", false)).size()
	var width := size.x - x - 30
	draw_string(Kit.TITLE, Vector2(x + 15, 36), "Carte", HORIZONTAL_ALIGNMENT_LEFT, width, 18, GOLD)
	draw_string(Kit.TEXT, Vector2(x + 15, 62), "%d / %d" % [cleared, rooms.size()],
		HORIZONTAL_ALIGNMENT_LEFT, width, 17, Kit.IVORY)
	draw_string(Kit.TEXT, Vector2(x + 15, 85), "Ouvrir  [M]", HORIZONTAL_ALIGNMENT_LEFT, width, 14, SEA)


func _room_at(point: Vector2) -> int:
	var layout := _layout()
	for room in rooms:
		if _room_rect(room, layout).has_point(point):
			return int(room.id)
	return -1


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and not compact:
		if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			_pan += event.relative
			queue_redraw()
		var id := _room_at(event.position)
		if _hovered != id:
			_hovered = id
			mouse_default_cursor_shape = CURSOR_POINTING_HAND if id >= 0 else CURSOR_ARROW
			tooltip_text = "Salle %d" % (id + 1) if id >= 0 else ""
			queue_redraw()
		return
	if not event is InputEventMouseButton or not event.pressed:
		return
	if not compact and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var ratio := 1.25 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.8
		var zoom := clampf(_zoom * ratio, 1.0, maxf(4.0, rooms.size() / 6.0))
		var anchor: Vector2 = event.position - size / 2
		_pan = anchor - (anchor - _pan) * zoom / _zoom if zoom > 1 else Vector2.ZERO
		_zoom = zoom
		queue_redraw()
	elif event.button_index == MOUSE_BUTTON_LEFT:
		if compact:
			room_selected.emit(-1)
		else:
			var id := _room_at(event.position)
			if id >= 0:
				selected_room = id
				queue_redraw()
				room_selected.emit(id)
