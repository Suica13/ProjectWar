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
 var leaf_offsets := {}
 var poses := {}
 var order: Array[int] = []
 var cursor := 0

 # Keep reusable clip frames separate from short-lived blends. Each rig may
 # bind the same clip to different sockets and rest angles.
 const Archive = preload("res://scripts/core/battle_motion_archive.gd")
 var skeleton_key := ""
 var tracks := {}
 var offline_frames := 0
 var evaluated_frames := 0
 var solver: RefCounted
 var channels := PackedFloat64Array()
 const BAKED_LIMIT := 768
 var baked := {}
 var warm_frames := {}
 # Per-skeleton loops are shared across the roster. Keep these short tracks
 # pinned even when a burst of mixed shots churns through the general FIFO.
 var loops := {}
 func loop_frames(id: int, legacy: bool) -> Array:
  var key := (id << 1) | int(legacy)
  if not loops.has(key):
   if loops.size() >= 12: loops.erase(loops.keys()[0])
   loops[key] = []
  return loops[key]

 var baked_order: Array[int] = []
 var baked_cursor := 0
 const LEGS := ["LeftFoot", "RightFoot", "LeftLeg", "RightLeg"]
 var leg_indices: Array[int] = []
 var leg_children: Array[String] = []

 func _packed_frame(pose: Dictionary, legacy: bool, clip_key: String, frame: int) -> PoseFrame:
  if clip_key.is_empty() or frame < 0 or Archive.disabled: return null
  var track_key := ("M" if legacy else "L") + clip_key
  var width := (bones.size() + 1) * 4
  if not tracks.has(track_key):
   if skeleton_key.is_empty(): skeleton_key = Archive.digest(skeleton)
   # A missing track is cached too. A burst of rare attacks must not
   # force every idle/walk clip to be decompressed again in one tick.
   if tracks.size() >= 64: tracks.erase(tracks.keys()[0])
   tracks[track_key] = Archive.read_track(skeleton_key + track_key, width)
  var track: PackedFloat64Array = tracks[track_key]
  var start := frame * width
  if start + width > track.size(): return null
  var result := PoseFrame.new()
  result.pose = pose
  result.legacy = legacy
  result.values = track.slice(start, start + width)
  offline_frames += 1
  return result

 func bake(pose: Dictionary, legacy: bool, sample_id: int, clip_key := "", frame_index := -1) -> PoseFrame:
  var hit: PoseFrame = baked.get(sample_id)
  if hit != null and hit.legacy == legacy and is_same(hit.pose, pose): return hit
  var frame := _packed_frame(pose, legacy, clip_key, frame_index)
  if frame == null: frame = _evaluate(pose, legacy)
  if hit == null:
   if baked_order.size() < BAKED_LIMIT:
    baked_order.append(sample_id)
   else:
    baked.erase(baked_order[baked_cursor])
    baked_order[baked_cursor] = sample_id
    baked_cursor = (baked_cursor + 1) % BAKED_LIMIT
  baked[sample_id] = frame
  return frame

 # Many units share a chassis, a clip frame and the same walk phase.
 # Keep only immutable upper/lower pose pairs. Object identity avoids hashes
 # of animation dictionaries and survives eviction from the sample cache.
 const MIX_LIMIT := 384
 var _mixes: Dictionary = {}
 var _mix_fifo: Array[PoseFrame] = []
 var _mix_cursor := 0

 func moving_attack(upper: PoseFrame, lower: PoseFrame) -> PoseFrame:
  var matches: Dictionary = _mixes.get(upper, EMPTY_MIX)
  var hit: PoseFrame = matches.get(lower)
  if hit != null: return hit
  var pose := upper.pose.duplicate()
  for bone in LEGS:
   pose[bone] = lower.pose.get(bone, EMPTY_MIX)
  var frame := combine_legs(pose,upper,lower)
  if frame == null: return null
  if _mix_fifo.size() < MIX_LIMIT * 2:
   _mix_fifo.append(upper)
   _mix_fifo.append(lower)
  else:
   var old := _mix_fifo[_mix_cursor]
   var bucket: Dictionary = _mixes[old]
   bucket.erase(_mix_fifo[_mix_cursor + 1])
   if bucket.is_empty(): _mixes.erase(old)
   _mix_fifo[_mix_cursor] = upper
   _mix_fifo[_mix_cursor + 1] = lower
   _mix_cursor = (_mix_cursor + 2) % (MIX_LIMIT * 2)
  if not _mixes.has(upper): _mixes[upper] = {}
  _mixes[upper][lower] = frame
  return frame

 const EMPTY_MIX := {}

 # Legacy tracks are absolute model-space deltas. Copy only the four
 # overridden bones and their unkeyed descendants. Independently keyed
 # sockets need the ordinary solver to preserve the attack track.
 func combine_legs(pose: Dictionary, upper: PoseFrame, lower: PoseFrame) -> PoseFrame:
  if not upper.legacy or not lower.legacy: return null
  for child in leg_children:
   if pose.has(child) or lower.pose.has(child): return null
  for id in LEGS:
   if not lower.pose.has(id): return null
  var frame := PoseFrame.new()
  frame.pose = pose
  frame.legacy = true
  var values := upper.values.duplicate()
  var legs := lower.values
  for i in leg_indices:
   values[i] = legs[i]
   values[i+1] = legs[i+1]
   values[i+2] = legs[i+2]
   values[i+3] = legs[i+3]
  frame.values = values
  return frame

 # A model-space turret on a leaf bone cannot change its siblings.
 # Keep the shared hull in the pose cache. Only the returned frame owns
 # live bearings. Articulated and local-space mounts use the full solver.
 func aim_leaves(hull: Dictionary, aimed: Dictionary, mounts: Dictionary, baked: PoseFrame = null) -> PoseFrame:
  for id in mounts:
   if not leaf_offsets.has(id): return null
  var frame := PoseFrame.new()
  frame.pose = aimed
  frame.legacy = true
  if baked == null or not baked.legacy or not is_same(baked.pose, hull):
   baked = solve(hull, true, hash(hull))
  var values := baked.values.duplicate()
  for id in mounts:
   var offset: int = leaf_offsets[id]
   var rest_dir := bones[(offset >> 2) - 1].rest_dir
   values[offset] = 0.0
   values[offset + 1] = 0.0
   values[offset + 2] = (rest_dir + float(aimed[id].dir)) - rest_dir
   values[offset + 3] = 0.0
  frame.values = values
  return frame

 func solve(pose: Dictionary, legacy: bool, key: int) -> PoseFrame:
  var hit: PoseFrame = poses.get(key)
  if hit != null and hit.legacy == legacy and (is_same(hit.pose, pose) or hit.pose == pose):
   return hit
  var frame := _evaluate(pose, legacy)
  if hit == null:
   if order.size() < LIMIT:
    order.append(key)
   else:
    poses.erase(order[cursor])
    order[cursor] = key
    cursor = (cursor + 1) % LIMIT
  # Animation sampling replaces poses; no mutable sprite or actor state is shared.
  poses[key] = frame
  return frame

 func numeric_channels(pose: Dictionary) -> PackedFloat64Array:
  # Pack numeric channels once. Avoid one managed dictionary per keyed
  # bone and preserve exact doubles when blending the two animation tracks.
  channels.fill(NAN)
  for id in pose:
   var offset := int(offsets.get(id, 0))
   if offset == 0: continue
   var delta: Dictionary = pose[id]
   channels[offset] = float(delta.get("x", 0))
   channels[offset + 1] = float(delta.get("y", 0))
   channels[offset + 2] = float(delta.get("dir", 0))
   channels[offset + 3] = float(delta.get("height", 0))
  return channels

 func _evaluate(pose: Dictionary, legacy: bool) -> PoseFrame:
  evaluated_frames += 1
  var frame := PoseFrame.new()
  frame.pose = pose
  frame.legacy = legacy
  if solver != null:
   frame.values = solver.evaluate(numeric_channels(pose), legacy)
   return frame
  var result := PackedFloat64Array()
  result.resize((bones.size() + 1) * 4)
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
  frame.values = result
  return frame

static var battle_rigs := {}

# Match the engine's float sin/cos on every platform, including offline bakes.
static func rotation_axis(radians: float) -> Vector2:
 return Vector2.RIGHT.rotated(radians)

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
  rig.leaf_offsets[id] = rig.offsets[id]
  rig.leaf_offsets.erase(b.parent.id)
  if id in BattleRig.LEGS: rig.leg_indices.append(rig.offsets[id])
  elif parent_name(base) in BattleRig.LEGS or parent_name(base) in rig.leg_children:
   rig.leg_children.append(id)
   rig.leg_indices.append(rig.offsets[id])
 var solver := preload("res://scripts/core/battle_backend.gd").create("WarPoseSolver", "--script-rigs")
 if solver != null:
  var parents := PackedInt32Array()
  var rest := PackedFloat64Array()
  for bone in rig.bones:
   parents.append(int(rig.offsets.get(bone.parent.id, 0)) >> 2)
   rest.append(bone.x)
   rest.append(bone.y)
   rest.append(bone.direction)
   rest.append(bone.rest_x)
   rest.append(bone.rest_y)
   rest.append(bone.rest_dir)
  if solver.configure(parents, rest, rotation_axis):
   rig.solver = solver
   rig.channels.resize((parents.size() + 1) * 4)
 if battle_rigs.size() >= 24: battle_rigs.erase(battle_rigs.keys()[0])
 battle_rigs[key] = rig
 return rig
