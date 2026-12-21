extends Control

signal room_selected(room_id: int)

var rooms: Array = []
var current_room := -1
var selected_room := -1
var compact := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	queue_redraw()


func _layout() -> Dictionary:
	if rooms.is_empty():
		return {}
	var bounds := Rect2(float(rooms[0].x), float(rooms[0].y), float(rooms[0].width), float(rooms[0].height))
	for room in rooms:
		bounds = bounds.merge(Rect2(float(room.x), float(room.y), float(room.width), float(room.height)))
		for tile in room.get("corridor", []):
			bounds = bounds.merge(Rect2(float(tile.x), float(tile.y), float(tile.width), float(tile.height)))
	var scale_factor := minf((size.x - 24.0) / maxf(bounds.size.x, 1.0), (size.y - 24.0) / maxf(bounds.size.y, 1.0))
	return {"bounds": bounds, "scale": scale_factor,
		"offset": (size - bounds.size * scale_factor) / 2.0 - bounds.position * scale_factor}


func _room_rect(room: Dictionary, layout: Dictionary) -> Rect2:
	return Rect2(layout.offset + Vector2(float(room.x), float(room.y)) * layout.scale,
		Vector2(float(room.width), float(room.height)) * layout.scale)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("111b21"))
	var layout := _layout()
	if layout.is_empty():
		return
	for room in rooms:
		for tile in room.get("corridor", []):
			draw_rect(_room_rect(tile, layout), Color("405b5b"))
	for room in rooms:
		var center := _room_rect(room, layout).get_center()
		for neighbor in room.neighbors:
			if int(neighbor) <= int(room.id) or int(neighbor) >= rooms.size():
				continue
			var end := _room_rect(rooms[int(neighbor)], layout).get_center()
			var bend := Vector2(end.x, center.y)
			draw_line(center, bend, Color("788f8c"), 2.0 if compact else 4.0)
			draw_line(bend, end, Color("788f8c"), 2.0 if compact else 4.0)
	for room in rooms:
		var rect := _room_rect(room, layout)
		var color := Color("64837c") if room.get("cleared", false) else Color("344852")
		if int(room.id) == current_room:
			color = Color("e5ba69")
		elif int(room.id) == selected_room:
			color = Color("91cdbc")
		draw_rect(rect, color)
		draw_rect(rect, Color("c4cec4"), false, 1.0)


func _gui_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
		return
	if compact:
		room_selected.emit(-1)
		return
	var layout := _layout()
	if layout.is_empty():
		return
	for room in rooms:
		if _room_rect(room, layout).grow(3.0).has_point(event.position):
			selected_room = int(room.id)
			queue_redraw()
			room_selected.emit(selected_room)
			return