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

# Battle rigs are immutable between model builds. Keep the editor's recursive
# solver above for live edits and use its parent-first rest order to compile.
class Bone:
 var id: String
 var parent: Bone
 var x: float
 var y: float
 var direction: float
 var at_origin: bool
 var rest_x: float
 var rest_y: float
 var rest_dir: float
 # Scratch values for a single main-thread solve, never exposed to actors.
 var wx: float
 var wy: float
 var heading: float
 var height: float

# Four doubles per bone (lateral, forward, degrees, height). Index zero
# represents an absent mount. A frame contains no references to scene nodes.
class PoseFrame:
 var values := PackedFloat64Array()
 var pose: Dictionary
 var legacy: bool
 func delta(index: int) -> Dictionary:
  return {"x": values[index], "y": values[index+1], "dir": values[index+2], "height": values[index+3]}

class BattleRig:
 const LIMIT := 128
 var offsets := {}
 var skeleton: Dictionary
 var rest: Dictionary
 var bones: Array[Bone] = []
 var poses := {}
 var order: Array[int] = []
 var cursor := 0

 func solve(pose: Dictionary, legacy: bool, key: int) -> PoseFrame:
  var hit: PoseFrame = poses.get(key)
  if hit != null and hit.legacy == legacy and (is_same(hit.pose, pose) or hit.pose == pose):
   return hit
  var frame := PoseFrame.new()
  frame.pose = pose
  frame.legacy = legacy
  var result := PackedFloat64Array()
  result.resize((bones.size()+1)*4)
  var i := 4
  const ABSENT := {}
  for b in bones:
   var delta: Dictionary = pose.get(b.id, ABSENT)
   var p := b.parent
   if is_same(delta, ABSENT):
    # Most sockets are unkeyed. An origin socket simply inherits the
    # parent's transform. Other sockets only need to rotate their offset.
    if b.at_origin:
     b.wx = p.wx
     b.wy = p.wy
    else:
     var offset := Vector2(b.y, b.x).rotated(deg_to_rad(p.heading))
     b.wx = p.wx + offset.y
     b.wy = p.wy + offset.x
    b.heading = p.heading + b.direction
    b.height = p.height
   elif legacy:
    b.wx = b.rest_x + float(delta.get("x", 0))
    b.wy = b.rest_y + float(delta.get("y", 0))
    b.heading = b.rest_dir + float(delta.get("dir", 0))
    b.height = float(delta.get("height", 0))
   else:
    var offset := Vector2(b.y + float(delta.get("y", 0)), b.x + float(delta.get("x", 0))).rotated(deg_to_rad(p.heading))
    b.wx = p.wx + offset.y
    b.wy = p.wy + offset.x
    b.heading = p.heading + (b.direction + float(delta.get("dir", 0)))
    b.height = p.height + float(delta.get("height", 0))
   result[i] = b.wx - b.rest_x
   result[i+1] = b.wy - b.rest_y
   result[i+2] = b.heading - b.rest_dir
   result[i+3] = b.height
   i += 4
  if hit == null:
   if order.size() < LIMIT:
    order.append(key)
   else:
    poses.erase(order[cursor])
    order[cursor] = key
    cursor = (cursor + 1) % LIMIT
  # Animation sampling replaces poses; no mutable sprite or actor state is shared.
  frame.values = result
  poses[key] = frame
  return frame

static var battle_rigs := {}

static func compile_battle(skeleton: Dictionary) -> BattleRig:
 var key := hash(skeleton)
 var cached: BattleRig = battle_rigs.get(key)
 if cached != null and cached.skeleton == skeleton: return cached
 if not validate(skeleton).is_empty(): return null
 var rig := BattleRig.new()
 rig.skeleton = skeleton.duplicate(true)
 rig.rest = worlds(skeleton)
 var by_id := {"": Bone.new()}
 for id in rig.rest:
  var b := Bone.new()
  var base: Dictionary = skeleton[id]
  b.id = id
  b.parent = by_id[parent_name(base)]
  b.x = float(base.get("x", 0))
  b.y = float(base.get("y", 0))
  b.at_origin = b.x == 0.0 and b.y == 0.0
  b.direction = angle(base)
  b.rest_x = rig.rest[id].x
  b.rest_y = rig.rest[id].y
  b.rest_dir = angle(rig.rest[id])
  by_id[id] = b
  rig.bones.append(b)
  rig.offsets[id] = rig.bones.size()*4
 if battle_rigs.size() >= 24: battle_rigs.erase(battle_rigs.keys()[0])
 battle_rigs[key] = rig
 return rig
