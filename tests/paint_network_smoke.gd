extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _until(check: Callable, frames: int = 300) -> bool:
	for i in range(frames):
		if check.call():
			return true
		await process_frame
	return false

func _run() -> void:
	var server = load("res://server/lobby_server.gd").new()
	server.port = 24683
	server.bind_address = "127.0.0.1"
	root.add_child(server)
	if server.listen() != OK:
		push_error("Paint test server failed to listen")
		quit(1)
		return
	var client_script = load("res://scripts/network/lobby_client.gd")
	var first = client_script.new()
	var second = client_script.new()
	root.add_child(first)
	root.add_child(second)
	first.connect_server("127.0.0.1:24683", "Painter")
	second.connect_server("127.0.0.1:24683", "Viewer")
	if not await _until(func(): return first.state == "connected" and second.state == "connected"):
		push_error("Paint clients failed to connect")
		quit(1)
		return
	first.create_room("Paint test", 18)
	if not await _until(func(): return not first.room.is_empty()):
		push_error("Paint room was not created")
		quit(1)
		return
	second.join_room(int(first.room.id))
	if not await _until(func(): return not second.room.is_empty()):
		push_error("Second paint client failed to join")
		quit(1)
		return
	var unit := "RGM_79"
	var model: Dictionary = root.get_node("Catalog").model(root.get_node("Session").default_config(unit))
	var layer: Dictionary = model.unit.layers[0]
	var path: String = str(model.unit.materials.textures[layer.texture])
	var key: String = str(layer.name) + "|" + path
	var source_hex: String = str(load("res://scripts/network/unit_paints.gd").colors_for(path)[0])
	var mapping := {source_hex: "ff0000"}
	first.send({"type": "paint_set", "unit": unit, "key": path, "map": mapping})
	first.send({"type": "paint_done"})
	if not await _until(func(): return second.paint_texture(first.peer_id, unit, str(layer.name), path) != null):
		push_error("Paint asset did not reach the other player")
		quit(1)
		return
	first.send({"type": "paint_clear", "unit": unit})
	first.send({"type": "paint_done"})
	if not await _until(func(): return second.paint_texture(first.peer_id, unit, str(layer.name), path) == null):
		push_error("Clearing a paint scheme kept stale remote pixels")
		quit(1)
		return
	first.send({"type": "paint_set", "unit": unit, "key": path, "map": mapping})
	first.send({"type": "paint_done"})
	if not await _until(func(): return second.paint_texture(first.peer_id, unit, str(layer.name), path) != null):
		push_error("Re-uploading a paint scheme did not restore remote pixels")
		quit(1)
		return
	var named_scheme := "0123456789abcdef"
	first.send({"type": "paint_set", "unit": unit, "key": named_scheme + "|" + path, "map": {source_hex: "00ff00"}})
	first.send({"type": "paint_done"})
	if not await _until(func(): return second.paint_texture(first.peer_id, unit, str(layer.name), path, named_scheme) != null):
		push_error("Named paint scheme did not reach the other player")
		quit(1)
		return
	if second.paint_texture(first.peer_id, unit, str(layer.name), path) == null:
		push_error("Named scheme replaced the default scheme")
		quit(1)
		return
	print("PAINT_NETWORK_OK owner=", first.peer_id, " map_bytes=", JSON.stringify(mapping).length())
	first.disconnect_server()
	second.disconnect_server()
	server.listener.stop()
	quit()
