extends Control
signal bone_selected(id: String)
signal playback_changed()
const Visual = preload("res://scripts/gm_visual.gd")
var rig_visual = Visual.new()
var overlay: Control
var stage: Node2D
var unit: Dictionary = {}
var world_bones: Dictionary = {}
var selected := ""
var zoom := 4.0
var pan := Vector2.ZERO
var show_bones := true
var show_hidden := false
var animation := ""
var playing := false
var looping := true
var playback_speed := 1.0
var playback_time := 0.0
var duration := 0.0
var bindings: Array = []

func animation_names() -> Array:
 var names: Array = rig_visual.model.get("animations", {}).keys()
 for key in preload("res://scripts/core/melee_library.gd").clips:
  if not key in names: names.append(key)
 for key in unit.get("animationBindings", {}):
  if not key in names: names.append(key)
 for key in unit.get("animationOverrides", {}):
  if not key in names: names.append(key)
 names.sort()
 return names

func select_animation(id: String) -> void:
 animation = id; playback_time = 0; playing = false
 var resolved = str(unit.get("animationBindings", {}).get(id, id))
 preload("res://scripts/core/melee_library.gd").include_clip(rig_visual.model,resolved)
 var clip: Dictionary = unit.get("animationOverrides", {}).get(resolved, rig_visual.model.get("animations", {}).get(resolved, {}))
 duration = maxf(0, float(clip.get("duration", 0)))
 apply_animation()

func seek(time: float) -> void:
 playback_time = clampf(time, 0, duration)
 apply_animation()

func _process(delta: float) -> void:
 if not playing or duration <= 0: return
 playback_time += delta * playback_speed
 if playback_time >= duration:
  if looping: playback_time = fposmod(playback_time, duration)
  else: playback_time = duration; playing = false
 apply_animation()

func apply_animation() -> void:
 if stage == null or unit.is_empty(): return
 rig_visual.clock = playback_time
 rig_visual.current_pose = rig_visual.pose_for(animation, playback_time, false) if duration > 0 else {}
 rig_visual.rig_pose = {}
 world_bones = Visual.Rig.worlds(unit.skeleton, rig_visual.current_pose, rig_visual.rig_rest, str(rig_visual.current_pose.get("$space", unit.get("rig", {}).get("animationSpace", "legacy-model"))) != "local")
 for binding in bindings:
  var sprite: Sprite2D = binding.sprite
  var layer: Dictionary = binding.layer
  rig_visual.apply_mounted_transform(layer, sprite)
  if layer.has("frameFps"): sprite.frame = int(playback_time * float(layer.frameFps)) % sprite.hframes
 overlay.queue_redraw()
 playback_changed.emit()


func _ready() -> void:
 clip_contents = true
 mouse_default_cursor_shape = Control.CURSOR_CROSS
 stage = Node2D.new()
 add_child(stage)
 overlay = preload("res://scripts/developer/skeleton_overlay.gd").new()
 overlay.preview = self
 overlay.z_index = RenderingServer.CANVAS_ITEM_Z_MAX
 overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
 add_child(overlay)
 resized.connect(refresh_transform)

func _exit_tree() -> void:
 rig_visual.free()

func display(value: Dictionary, bone: String, model: Dictionary = {}) -> void:
 if str(unit.get("id", "")) != str(value.get("id", "")): animation = ""; playing = false; playback_time = 0; duration = 0
 unit = value
 selected = bone
 world_bones = Visual.Rig.worlds(unit.skeleton)
 rig_visual.model = model if not model.is_empty() else {"unit": unit}
 rig_visual.rig_rest = world_bones
 rig_visual.hierarchical = unit.skeleton.values().any(func(b): return b.has("parent"))
 rig_visual.rig_pose = {}
 rig_visual.current_pose = {}
 rig_visual.local_clips.clear()
 bindings.clear()
 if not model.is_empty(): rig_visual.weapon_slot = model.main_slots[mini(1, model.main_slots.size() - 1)] if not model.main_slots.is_empty() else 0
 for child in stage.get_children():
  stage.remove_child(child)
  child.queue_free()
 var collection: Array = unit.get("layers", []) if show_hidden or model.is_empty() else model.unit.get("layers", [])
 for original in collection:
  if not show_hidden and not model.is_empty() and not rig_visual.layer_visible(original): continue
  if original.get("hidden", false) and not show_hidden: continue
  var layer = Visual.VisualRules.resolve(original, str(model.weapons[rig_visual.weapon_slot].id)) if not model.is_empty() else original
  var path = str(unit.materials.textures.get(layer.get("texture", ""), ""))
  if not ResourceLoader.exists(path, "Texture2D"): continue
  var sprite = Sprite2D.new()
  sprite.texture = load(path)
  sprite.hframes = maxi(1, int(layer.get("frames", 1)))
  sprite.frame = clampi(int(layer.get("frame", 0)), 0, sprite.hframes - 1)
  sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
  sprite.modulate.a = float(layer.get("alpha", 1))
  stage.add_child(sprite)
  bindings.append({"sprite": sprite, "layer": layer})
 apply_animation()
 refresh_transform()

func refresh_transform() -> void:
 if stage == null: return
 stage.position = size / 2 + pan
 stage.rotation = -PI / 2
 stage.scale = Vector2.ONE * zoom * Visual.ShipScale.rig_factor(unit)
 queue_redraw()
 overlay.queue_redraw()

func point(bone: Dictionary) -> Vector2:
 return size / 2 + pan + Vector2(float(bone.get("x", 0)), -float(bone.get("y", 0))) * stage.scale

func _draw() -> void:
 draw_rect(Rect2(Vector2.ZERO, size), Color("101e28"))
 var center = size / 2 + pan
 var spacing = 10 * stage.scale.x
 var x = fposmod(center.x, spacing)
 while x < size.x:
  draw_line(Vector2(x, 0), Vector2(x, size.y), Color("20323f")); x += spacing
 var y = fposmod(center.y, spacing)
 while y < size.y:
  draw_line(Vector2(0, y), Vector2(size.x, y), Color("20323f")); y += spacing
 draw_line(Vector2(center.x, 0), Vector2(center.x, size.y), Color("416273"))
 draw_line(Vector2(0, center.y), Vector2(size.x, center.y), Color("416273"))

func _gui_input(event: InputEvent) -> void:
 if event is InputEventMouseButton and event.pressed:
  if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
   zoom = clampf(zoom * (1.15 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15), 0.5, 16)
   refresh_transform(); accept_event()
  elif event.button_index == MOUSE_BUTTON_LEFT:
   var best = 16.0
   var found = ""
   for id in unit.get("skeleton", {}):
    var distance = point(world_bones[id]).distance_to(event.position)
    if distance < best: best = distance; found = id
   if not found.is_empty(): bone_selected.emit(found)
 if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
  pan += event.relative; refresh_transform(); accept_event()
