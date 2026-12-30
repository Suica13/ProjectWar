extends Node
var disabled:=false
var map: Dictionary
var atlas: SubViewport
var world
var snapshot: Array = []
var points: Array = []
var revision := 0
var age := 1.0
var next_expiry := INF
var painter: Node2D
var destroyed: Dictionary = {}
# Canvas draw commands retain RIDs, not RefCounted texture resources.
# Keep source textures alive until their cached drawing commands are replaced.
var source_textures: Dictionary = {}
var retired_textures: Dictionary = {}
func source_texture(path: String) -> Texture2D:
 if not source_textures.has(path): source_textures[path] = load(path)
 return source_textures[path]

func _ready():
 map = JSON.parse_string(FileAccess.get_file_as_string("res://data/new_city.json"))
 disabled=bool(ProjectSettings.get_setting("application/run/server_only",false)) or Array(OS.get_cmdline_user_args()).any(func(arg):return arg.begins_with("--battle-worker="))
 if disabled: set_process(false);return
 atlas = SubViewport.new(); atlas.size = Vector2i(1920, 1200); atlas.disable_3d = true; atlas.use_hdr_2d = false
 atlas.transparent_bg = false; atlas.render_target_update_mode = SubViewport.UPDATE_ONCE
 add_child(atlas)
 painter = Node2D.new(); atlas.add_child(painter)
 painter.draw.connect(func():
  var factor := 1920.0 / float(map.width)
  if map.get("training",false) or map.has("sectors"):preload("res://scripts/maps/training_terrain.gd").paint(painter,map,factor)
  if map.get("environment", "") == "space" and map.terrainChunks.is_empty(): preload("res://scripts/maps/orbital_terrain.gd").paint(painter,map,factor)
  for chunk in map.terrainChunks:
   var tex = source_texture("res://assets/" + chunk.file)
   var origin:=Vector2(chunk.x,chunk.y)
   var flip:=Vector2.ONE
   if chunk.get("flip_x",false):origin.x+=chunk.width;flip.x=-1
   if chunk.get("flip_y",false):origin.y+=chunk.height;flip.y=-1
   painter.draw_set_transform(origin*factor,0,flip)
   painter.draw_texture_rect_region(tex, Rect2(Vector2.ZERO, Vector2(chunk.width, chunk.height) * factor), Rect2(Vector2.ONE * float(chunk.get("padding", 0)), tex.get_size()-Vector2.ONE*float(chunk.get("padding",0))*2))
  for item in preload("res://scripts/core/map_rules.gd").battlefield_sprites(map):
   painter.draw_set_transform(Vector2(item.x, item.y) * factor, float(item.get("angle", 0)))
   var dead: bool = destroyed.has(item.get("buildingId",""))
   if dead and not item.has("destroyedFile"): continue
   var tex = source_texture("res://assets/" + (item.destroyedFile if dead else item.file))
   var dest := Rect2(-Vector2(item.width,item.height)*Vector2(item.get("pivotX",0.5),item.get("pivotY",0.5))*factor,Vector2(item.width,item.height)*factor)
   if item.has("atlasCell"):
    var cell: Vector2 = tex.get_size()/4; var index := int(item.atlasCell)
    painter.draw_texture_rect_region(tex,dest,Rect2(Vector2(index%4,index/4)*cell,cell))
   else: painter.draw_texture_rect(tex,dest,false)
  painter.draw_set_transform(Vector2.ZERO)
  var hq = source_texture("res://assets/"+preload("res://scripts/core/map_rules.gd").FORTRESS)
  for base in map.bases:
   var dead_base := destroyed.has("hq-"+str(base.id))
   var ruin := preload("res://scripts/core/map_rules.gd").base_ruin(map,base) if dead_base else ""
   var tex_base: Texture2D = source_texture("res://assets/units/Medea/textures/Medea_Body_1.png") if base.id=="supply" else hq
   if base.has("ship"): tex_base = source_texture("res://assets/"+base.file)
   if not ruin.is_empty(): tex_base = source_texture("res://assets/"+ruin)
   var tint := Color(0.25,0.25,0.25) if dead_base and ruin.is_empty() else Color.WHITE
   var size := Vector2(base.get("width",540),base.get("height",540))*factor*preload("res://scripts/core/map_rules.gd").base_scale(base)
   painter.draw_set_transform(Vector2(base.x,base.y)*factor,base.get("spriteAngle",0.0))
   painter.draw_texture_rect(tex_base,Rect2(-size/2,size),false,tint)
  painter.draw_set_transform(Vector2.ZERO)
  if not retired_textures.is_empty() and not RenderingServer.frame_post_draw.is_connected(_release_retired):
   RenderingServer.frame_post_draw.connect(_release_retired,CONNECT_ONE_SHOT)
 )
 painter.queue_redraw()
 points = map.points.duplicate(true)
func _process(delta):
 age += delta
 if age < 1.0:
  if next_expiry < INF and is_instance_valid(world) and world.elapsed >= next_expiry:
   next_expiry = INF
   for i in range(snapshot.size()-1,-1,-1):
    var expiry: float = snapshot[i].get("expires",0.0)
    if expiry <= 0: continue
    if expiry <= world.elapsed: snapshot.remove_at(i)
    else: next_expiry = minf(next_expiry,expiry)
   revision += 1
  return
 age = fmod(age, 1.0); refresh()
func refresh():
 if disabled:return
 snapshot.clear()
 next_expiry = INF
 if is_instance_valid(world):
  points = world.control_points.duplicate(true)
  refresh_terrain()
  snapshot.assign(world.radar.markers(world))
  for marker in snapshot:
   if marker.get("expires",0.0) > 0: next_expiry = minf(next_expiry,marker.expires)
 else: points = map.points.duplicate(true)
 revision += 1
func texture() -> Texture2D: return atlas.get_texture()

func set_map(value: Dictionary) -> void:
 if disabled:map=value;return
 # Keep the old RIDs alive until replacement commands have rendered once.
 retired_textures.merge(source_textures,true); source_textures = {}
 map = value
 world = null; snapshot.clear(); destroyed.clear(); points = map.points.duplicate(true)
 atlas.size = Vector2i(1920, int(1920.0 * float(map.height) / float(map.width)))
 painter.queue_redraw(); atlas.render_target_update_mode = SubViewport.UPDATE_ONCE
 revision += 1

func refresh_terrain() -> void:
 if disabled:return
 if not is_instance_valid(world): return
 var next := {}
 for id in world.city.buildings:
  if world.city.buildings[id].hp <= 0: next[id] = true
 if next != destroyed:
  destroyed = next; painter.queue_redraw(); atlas.render_target_update_mode = SubViewport.UPDATE_ONCE

func _release_retired() -> void:
 retired_textures.clear()
