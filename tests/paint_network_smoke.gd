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
	var second = root.get_node("LobbyClient")
	root.add_child(first)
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
	var rules = load("res://scripts/network/unit_paints.gd")
	var foot_path: String = model.unit.materials.textures["RGM_79_Foot_1.png"]
	var foot_key: String = rules.part_key(foot_path,"LeftFoot")
	first.send({"type":"paint_set","unit":unit,"key":named_scheme+"|"+foot_key,"map":{rules.colors_for(foot_path)[0]:"123456"}})
	first.send({"type":"paint_done"})
	if not await _until(func(): return second.paint_texture(first.peer_id,unit,"LeftFoot",foot_path,named_scheme)!=null) or second.paint_texture(first.peer_id,unit,"RightFoot",foot_path,named_scheme)!=null:
		push_error("Shared texture lost layer isolation over network")
		quit(1)
		return
	# Exercise the real upload and combat renderer, including the post-spawn atlas pass.
	var session = root.get_node("Session")
	session.save_path = "user://paint_combat_test.json"
	session.reset_formation()
	# This test needs two copies of the same GM, independent of starter presets.
	session.formation[0] = session.default_config(unit)
	session.formation[2] = session.default_config(unit)
	session.formation_presets.clear()
	session.hangar_units = [session.default_config(unit),session.default_config(unit)]
	session.formation[2].hangar_index = 1
	session.hangar_units[1].paint_scheme = "none"
	var scheme := str(Time.get_ticks_usec()).sha256_text().left(16)
	var file: String = rules.scheme_path(unit,scheme)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://paint_presets/"))
	var body: String = model.unit.materials.textures["RGM_79_Body_1.png"]
	var output := FileAccess.open(file,FileAccess.WRITE)
	output.store_string(JSON.stringify({"unit":unit,"parts":{body:{"800328":"1357ab"}}}))
	output.close()
	var assigned: bool = session.set_hangar_paint_scheme(0,scheme)
	session.load_profile()
	if not assigned or session.formation[0].get("paint_scheme")!=scheme or session.formation[2].get("paint_scheme")!="none":
		push_error("Default or explicit inventory links failed")
		quit(1)
		return
	first.update_formation()
	if not await _until(func(): return second.paint_texture(first.peer_id,unit,"Body",body,scheme)!=null and second.room.members[0].formation[0].get("paint_scheme")==scheme):
		push_error("Assigned scheme did not reach the remote formation")
		quit(1)
		return
	var actors := []
	for mode in ["local","online","remote","bot"]:
		var actor = load("res://scripts/combat_actor.gd").new()
		actor.is_player = mode in ["local","online"]
		actor.owner_peer = first.peer_id if mode=="remote" else second.peer_id if mode=="online" else 0
		actor.config = second.room.members[0].formation[0] if mode=="remote" else session.formation[0]
		root.add_child(actor)
		actors.append(actor)
	var atlas = load("res://scripts/rendering/unit_texture_atlas.gd")
	atlas.prepare(actors)
	var point: Vector2i = rules.pixels[body]["800328"][0]
	var ok: bool = atlas.regions.has(body) and actors[3].visual.sprites.Body.texture==atlas.regions[body]
	for actor in actors.slice(0,3):
		var sprite: Sprite2D = actor.visual.sprites.Body
		ok = ok and sprite.texture.get_image().get_pixelv(point).to_html(false)=="1357ab"
		actor.configure(session.formation[2])
		ok = ok and actor.visual.sprites.Body.texture==atlas.regions[body]
		actor.configure(session.formation[0])
		ok = ok and actor.visual.sprites.Body.texture.get_image().get_pixelv(point).to_html(false)=="1357ab"
	for actor in actors: actor.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(session.save_path))
	if not ok:
		push_error("Combat paint failed after atlas preparation or redeployment")
		quit(1)
		return
	print("PAINT_COMBAT_OK local online remote bot atlas redeploy")
	print("PAINT_NETWORK_OK owner=", first.peer_id, " map_bytes=", JSON.stringify(mapping).length())
	first.disconnect_server()
	second.disconnect_server()
	server.listener.stop()
	quit()
