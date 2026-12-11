extends RefCounted
## Bones use lateral X / forward Y in pixels; parents compose in that space.
static func parent_name(bone: Dictionary) -> String:
 return str(bone.get("parent", "")) if bone.get("parent") != null else ""

static func validate(skeleton: Dictionary) -> Array[String]:
 var errors: Array[String] = []
 for id in skeleton:
  var seen: Dictionary = {}
  var cursor = str(id)
  while not cursor.is_empty():
   if seen.has(cursor): errors.append("骨骼父子循环：" + str(id)); break
   if not skeleton.has(cursor): errors.append("骨骼父节点不存在：" + cursor); break
   seen[cursor] = true
   cursor = parent_name(skeleton[cursor])
 return errors

static func angle(bone: Dictionary) -> float:
 return float(bone.get("endDirOffset", 0)) + float(bone.get("drawDirOffset", 0))

static func compose(parent: Dictionary, local: Dictionary) -> Dictionary:
 var position = Vector2(float(local.get("y", 0)), float(local.get("x", 0))).rotated(deg_to_rad(angle(parent)))
 return {"x": float(parent.get("x", 0)) + position.y, "y": float(parent.get("y", 0)) + position.x,
  "endDirOffset": angle(parent) + angle(local), "height": float(parent.get("height", 0)) + float(local.get("height", 0))}

static func worlds(skeleton: Dictionary, pose: Dictionary = {}, rest: Dictionary = {}, legacy_pose := false) -> Dictionary:
 var result: Dictionary = {}
 var visiting: Dictionary = {}
 for id in skeleton: visit(str(id), skeleton, pose, rest, legacy_pose, result, visiting)
 return result

static func visit(id: String, skeleton: Dictionary, pose: Dictionary, rest: Dictionary, legacy: bool, result: Dictionary, visiting: Dictionary) -> Dictionary:
 if result.has(id): return result[id]
 if visiting.has(id) or not skeleton.has(id): return {}
 visiting[id] = true
 var base: Dictionary = skeleton[id]
 var parent = parent_name(base)
 var parent_world = visit(parent, skeleton, pose, rest, legacy, result, visiting) if not parent.is_empty() else {}
 var delta: Dictionary = pose.get(id, {})
 if legacy and pose.has(id) and rest.has(id):
  # Existing clips explicitly key model-space targets. Untargeted descendants
  # still inherit parent motion; authored local clips use normal composition.
  result[id] = {"x": float(rest[id].get("x", 0)) + float(delta.get("x", 0)),
   "y": float(rest[id].get("y", 0)) + float(delta.get("y", 0)),
   "endDirOffset": angle(rest[id]) + float(delta.get("dir", 0)), "height": float(delta.get("height", 0))}
 else:
  var local = {"x": float(base.get("x", 0)) + float(delta.get("x", 0)), "y": float(base.get("y", 0)) + float(delta.get("y", 0)),
   "endDirOffset": angle(base) + float(delta.get("dir", 0)), "height": float(delta.get("height", 0))}
  result[id] = compose(parent_world, local)
 visiting.erase(id)
 return result[id]

static func relative(world: Dictionary, parent: Dictionary) -> Dictionary:
 var offset = Vector2(float(world.get("y", 0)) - float(parent.get("y", 0)), float(world.get("x", 0)) - float(parent.get("x", 0))).rotated(-deg_to_rad(angle(parent)))
 return {"x": snappedf(offset.y, 0.001), "y": snappedf(offset.x, 0.001), "endDirOffset": snappedf(angle(world) - angle(parent), 0.001)}
