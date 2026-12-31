extends Node2D
var world: WarBattleWorld
# The GPU owns the path, width, tint and motion. Only keep expiry times
# on the CPU. The oldest entry corresponds to (trail_cursor - size) mod LIMIT.
var trail_expiry := PackedFloat64Array()
var trail_count := 0
# Build the ordered view only for diagnostics. The hot path uses GPU slot indices.
var trails: PackedFloat64Array:
 get:
  if streams != null: return streams.expiry()
  var oldest := (trail_cursor + LIMIT - trail_count) % LIMIT
  var times := trail_expiry.slice(oldest, mini(oldest + trail_count, LIMIT))
  if oldest + trail_count > LIMIT: times.append_array(trail_expiry.slice(0, trail_cursor))
  return times
var bursts: Array = []
var last: Dictionary = {}
var emission := 0.0
const LIMIT := 500
const MAX_BURSTS := 64
const BURST_STRIDE := 24 # landing_count(89), also the maximum at higher elevations
const INSTANCE_LIMIT := LIMIT + MAX_BURSTS * BURST_STRIDE
var batch: MultiMesh
var particles_enabled := true
var trail_cursor := 0
var burst_cursor := 0
var effect_clock := 0.0
var particle_material: ShaderMaterial
var pilot_jets: MultiMesh
var sfs_jets: MultiMesh
var streams: RefCounted
var hulls := PackedInt32Array()
var frames := PackedVector2Array()
var colors := PackedColorArray()
var ids := PackedInt32Array()
var bends := PackedFloat64Array()
const SfsMount = preload("res://scripts/components/sfs_mount.gd")
# Nozzle lips relative to the centre of the GP03D rear hull, in source pixels.
const ORCHIS_OUTLETS := [
 {"x":-27.0,"y":-77.5,"size":1.75},{"x":27.0,"y":-77.5,"size":1.75},
 {"x":-11.0,"y":-88.5,"size":2.0},{"x":11.0,"y":-88.5,"size":2.0}]
# Body-local nozzle lips, after the source image scaling. Old MOD decal
# offsets refer to the centre of the flame sprite, not the nozzle.
const SFS_OUTLETS := {
 "FFB_7Bst":[{"x":-9.75,"y":-26.65,"size":0.72},{"x":0,"y":-22.1,"size":1.15},{"x":9.75,"y":-26.65,"size":0.72}],
 "DodaiYS":[{"x":-3.75,"y":-18.75,"size":0.8},{"x":3.75,"y":-18.75,"size":0.8}]
}
var jet_batch: MultiMesh
var jet_drawer: MultiMeshInstance2D
var jet_material: ShaderMaterial
var cached_mounts: Dictionary = {}
# Lag the gas in world space, leaving the root fixed to each animated nozzle.
class Exhaust:
 var direction: Vector2
 var last_time := -INF
 var position: Vector2
 var bend := 0.0

 func update(now: float, point: Vector2, axis: Vector2, velocity: Vector2) -> void:
  var dt := now - last_time
  var flow := -axis - velocity.limit_length(650) / 800.0
  if dt < 0 or dt > 0.2 or point.distance_squared_to(position) > 22500:
   direction = flow
  else:
   direction = direction.lerp(flow, 1.0 - exp(-dt * 9.0))
  bend = clampf(direction.dot(Vector2(-axis.y, axis.x)), -1.0, 1.0)
  position = point
  last_time = now

var exhausts: Dictionary = {}
var jet_tick := -1
var trail_high_water:=0
var burst_high_water:=0
var uploaded_clock:=-INF
var slot_generations:=PackedInt64Array()
var particle_generation:=0
const GPU_TIME_PERIOD:=2.0 # Longer than every trail/burst; avoids OpenGL half-float clock drift.

func _ready():
 trail_expiry.resize(LIMIT)
 if world.headless_worker:visible=false;set_process(false);return
 z_index = 9
 process_priority = 10
 jet_batch = MultiMesh.new(); jet_batch.transform_format = MultiMesh.TRANSFORM_2D; jet_batch.use_custom_data = true
 var jet_quad := QuadMesh.new(); jet_quad.size = Vector2(42,36); jet_batch.mesh = jet_quad
 jet_batch.instance_count = 256; jet_batch.visible_instance_count = 0
 jet_drawer = MultiMeshInstance2D.new(); jet_drawer.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; jet_drawer.multimesh = jet_batch; jet_drawer.z_index = 39
 jet_material = ShaderMaterial.new(); jet_material.shader = preload("res://shaders/propulsion_jet.gdshader")
 jet_drawer.material = jet_material; add_child(jet_drawer)
 pilot_jets = _rear_jets("PilotJets",-1,64)
 sfs_jets = _rear_jets("SfsJets",WarCombatActor.UnitEnvironment.SFS_DECK_Z-1,192)

 batch = MultiMesh.new(); batch.transform_format = MultiMesh.TRANSFORM_2D; batch.use_colors = true; batch.use_custom_data = true
 var quad := QuadMesh.new(); quad.size = Vector2.ONE; batch.mesh = quad
 batch.custom_aabb = AABB(Vector3(-1024,-1024,-1),Vector3(Session.city.width+2048,Session.city.height+2048,2))
 batch.instance_count = INSTANCE_LIMIT; batch.visible_instance_count = 0
 streams = preload("res://scripts/core/battle_backend.gd").create("WarExhaustStreams", "--script-exhaust")
 if streams != null:
  streams.configure(batch,LIMIT)
  streams.bind_jets(jet_batch,pilot_jets,sfs_jets)
 slot_generations.resize(INSTANCE_LIMIT);slot_generations.fill(-1)
 particle_material = ShaderMaterial.new(); particle_material.shader = preload("res://shaders/propulsion_particles.gdshader")
 material = particle_material
 # Dormant slots have zero opacity; active particles overwrite a bounded ring.
 for i in range(INSTANCE_LIMIT): batch.set_instance_color(i,Color(0,0,0,0))
 queue_redraw()
func _rear_jets(label:String, layer:int, capacity:int) -> MultiMesh:
 var jets := MultiMesh.new()
 jets.transform_format = MultiMesh.TRANSFORM_2D
 jets.use_custom_data = true
 jets.mesh = jet_batch.mesh
 jets.instance_count = capacity
 jets.visible_instance_count = 0
 var rear := MultiMeshInstance2D.new()
 rear.name = label
 rear.multimesh = jets
 rear.material = jet_material
 rear.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
 rear.z_as_relative = false
 rear.z_index = layer
 add_child(rear)
 return jets

func mounts(actor: WarCombatActor) -> Array:
 if not actor.sfs_unit.is_empty(): return actor.sfs_unit.vehicleController.get("exhausts",SFS_OUTLETS.get(actor.sfs_unit.id,[]))
 if actor.model.unit.id=="RX_78GP03D": return ORCHIS_OUTLETS
 if cached_mounts.has(actor.model.unit.id): return cached_mounts[actor.model.unit.id]
 var vehicle: Dictionary = actor.model.unit.get("vehicleController", {})
 if actor.motor.tank:
  if not actor.motor.boost_allowed: return []
  var tracks := [{"x":-6,"y":-11,"size":1},{"x":6,"y":-11,"size":1}]
  cached_mounts[actor.model.unit.id] = tracks
  return tracks
 var defaults := {"Pilot":[{"x":0,"y":-4,"size":0.25}],"FF_B2":[{"x":-3,"y":-20,"size":1},{"x":3,"y":-20,"size":1}],"FF_S3":[{"x":-5,"y":-19,"size":1},{"x":5,"y":-19,"size":1}],"SalamisClass":[{"x":0,"y":-142,"size":4.5}],"MusaiClass":[{"x":-51,"y":-103,"size":3.75},{"x":51,"y":-103,"size":3.75}]}
 var result: Array = vehicle.get("exhausts", defaults.get(actor.model.unit.id,[{"x":-5,"y":-7,"size":1},{"x":5,"y":-7,"size":1}]))
 cached_mounts[actor.model.unit.id] = result
 return result
# Bind the unchanging local offsets once for each hull. Flames, smoke and
# ignition use the same authored nozzle coordinates, including mounted SFS.
class Outlet:
 var point: Vector2
 var width: float
 var jet: Transform2D
 var hull := -1
 func _init(source: Dictionary, scale_factor: float):
  point = Vector2(source.y,source.x) * scale_factor
  width = float(source.get("size",1))
  jet = Transform2D(0,Vector2(0.84,1.375) * width,0,point)
  # The flame quad is centered fifteen local pixels behind its nozzle.
  jet.origin -= jet.x * 15.0

var outlets_by_hull := {}
func _outlets(actor: WarCombatActor) -> Array:
 var key: String = actor.model.unit.id if actor.sfs_unit.is_empty() else "sfs/" + actor.sfs_unit.id
 if outlets_by_hull.has(key): return outlets_by_hull[key]
 var result: Array[Outlet] = []
 var factor := outlet_scale(actor)
 for nozzle in mounts(actor): result.append(Outlet.new(nozzle,factor))
 if streams != null and not result.is_empty():
  result[0].hull = streams.register_hull(result)
 outlets_by_hull[key] = result
 return result

static func landing_intensity(height: float) -> float:
 return clampf(sqrt(maxf(height,0.0)/89.0),0.0,1.0)
static func landing_count(height: float) -> int:
 return 8 + 4 * roundi(4.0 * landing_intensity(height))
func burst(actor,event,height: float = 4.0):
 if world.headless_worker:return
 if actor.on_foot() or actor.over_water or actor.in_space: return
 if not actor.presentation_active or not Session.settings.particles or (actor.motor.tank and not actor.motor.boost_allowed): return
 var ignition: bool = event == "boostStart"
 var ground_height := float(actor.model.unit.get("duel", {}).get("groundHeight", 1))
 if ignition and actor.elevation > ground_height + 1.0: return
 var intensity := landing_intensity(height)
 var count := landing_count(height)
 # Expire the overwritten burst before writing a potentially shorter one.
 if bursts.size() >= MAX_BURSTS: retire_particle(bursts.pop_front())
 var base := LIMIT + burst_cursor * BURST_STRIDE
 particle_generation += 1
 bursts.append({"point":actor.position,"age":0.0,"ignition":ignition,"angle":actor.facing,"height":height,"count":count,
  "gpu_slot":base,"gpu_count":count,"gpu_generation":particle_generation,"birth":effect_clock})
 slot_generations[base] = particle_generation
 burst_high_water = maxi(burst_high_water, base+count)
 burst_cursor = (burst_cursor+1)%MAX_BURSTS
 var transform := Transform2D(actor.facing,Vector2.ONE*actor.visual.world_scale,0,actor.position)
 var stamp := fmod(effect_clock,GPU_TIME_PERIOD)
 for i in range(count):
  batch.set_instance_transform_2d(base+i,transform)
  batch.set_instance_custom_data(base+i,Color(stamp,-2 if ignition else -3,i,intensity))
  batch.set_instance_color(base+i,Color.WHITE)

func step(delta):
 if world.headless_worker:return
 effect_clock += delta
 if not Session.settings.particles:
  if particles_enabled:
   for i in range(trail_high_water): batch.set_instance_color(i, Color.TRANSPARENT)
   for item in bursts: retire_particle(item)
   if streams != null: streams.reset_paths()
  particles_enabled = false
  trail_count = 0; bursts.clear(); last.clear(); trail_cursor=0;burst_cursor=0;trail_high_water=0;burst_high_water=0;batch.visible_instance_count=0; return
 particles_enabled = true
 for i in range(bursts.size()-1,-1,-1):
  bursts[i].age += delta
  if bursts[i].age > 0.65: retire_particle(bursts[i]);bursts.remove_at(i)
 if streams != null and trail_count > 0: _ring(streams.retire(effect_clock))
 while streams == null and trail_count > 0:
  var oldest := (trail_cursor + LIMIT - trail_count) % LIMIT
  if effect_clock < trail_expiry[oldest]: break
  batch.set_instance_color(oldest, Color.TRANSPARENT)
  trail_count -= 1
 if trail_count == 0:trail_cursor=0;trail_high_water=0
 if bursts.is_empty():burst_cursor=0;burst_high_water=0
 emission += delta
 if emission >= 1.0/30.0:
  emission = fmod(emission,1.0/30.0)
  var submitted := 0
  if streams != null: _reserve_frames()
  for actor in world.actors:
   if not actor.presentation_active or actor.hp <= 0 or actor.fog_hidden or actor.silhouette:
    if streams == null: last.erase(actor.actor_id)
    continue
   var cruise: bool = actor.in_space or actor.parts.boost_pose
   var moving: bool = actor.velocity.length_squared() > 1 if actor.in_space else actor.visual.moving
   var active: bool = ((cruise and moving) or actor.boosting or actor.tackle_remaining > 0 or actor.abilities.evasion > 0 or (actor.abilities.flying and not actor.in_space) or actor.motor.vehicle_type == "aircraft")
   if not active or actor.on_foot():
    if streams == null: last.erase(actor.actor_id)
    continue
   var nozzles := _outlets(actor)
   var transform := exhaust_frame(actor)
   var life := 0.32 if cruise and not actor.boosting else 0.46
   var tint := Color("ff4a37") if actor.abilities.active.get("type","") in ["overdrive","overboost"] else Color("459bff")
   tint.a = 0.61*(0.64 if actor.submerged else 1.0)*(0.85 if cruise else 1.0)
   var flow: Exhaust = exhausts.get(actor.actor_id)
   var bend := flow.bend if flow != null else 0.0
   if streams != null:
    if nozzles.is_empty(): continue
    ids[submitted] = actor.actor_id
    hulls[submitted] = nozzles[0].hull * 2 + int(life == 0.32)
    frames[submitted*3] = transform.x
    frames[submitted*3+1] = transform.y
    frames[submitted*3+2] = transform.origin
    colors[submitted] = tint
    bends[submitted] = bend
    submitted += 1
    continue
   var positions: Array = last[actor.actor_id] if last.has(actor.actor_id) else last.get_or_add(actor.actor_id, [])
   var axis := transform.x.normalized()
   var offset := -axis*24.0 + Vector2(-axis.y, axis.x)*bend*6.5
   for i in range(nozzles.size()):
    var mount: Outlet = nozzles[i]
    var p: Vector2 = transform * mount.point + offset * mount.width
    var end: Vector2 = positions[i] if positions.size() > i and p.distance_squared_to(positions[i]) < 22500 else p-axis*15
    if i < positions.size(): positions[i] = p
    else: positions.append(p)
    submit_trail(p, end, -axis*94, mount.width*16.0, tint, life)
   if positions.size() > nozzles.size(): positions.resize(nozzles.size())

  if streams != null:
   if submitted > 0: _ring(streams.paths(effect_clock,submitted,ids,hulls,frames,colors,bends))
   else: streams.break_paths()

func _draw() -> void:
 draw_multimesh(batch,null)

func submit_trail(start: Vector2, end: Vector2, drift: Vector2, width: float, tint: Color, life: float) -> void:
 if streams != null:
  _ring(streams.manual(effect_clock,start,end,drift,width,tint,life))
  return
 trail_expiry[trail_cursor] = effect_clock + life
 trail_count = mini(LIMIT, trail_count + 1)
 var direction := end-start
 var length := maxf(1,direction.length())
 var axis := direction.normalized() if direction.length_squared()>0.001 else Vector2.RIGHT
 var perpendicular := axis.orthogonal()
 batch.set_instance_transform_2d(trail_cursor,Transform2D(axis*length,perpendicular*width,(start+end)/2))
 batch.set_instance_color(trail_cursor,tint)
 batch.set_instance_custom_data(trail_cursor,Color(fmod(effect_clock,GPU_TIME_PERIOD),life,drift.dot(axis)/length,drift.dot(perpendicular)/width))
 trail_high_water=maxi(trail_high_water,trail_cursor+1)
 trail_cursor = (trail_cursor+1)%LIMIT

func outlet_scale(actor: WarCombatActor) -> float:
 return 1.0 if not actor.sfs_unit.is_empty() or actor.model.unit.id=="RX_78GP03D" else 0.95

const EMPTY_SPEC := {}
func exhaust_frame(actor: WarCombatActor) -> Transform2D:
 if not actor.sfs_unit.is_empty(): return actor.global_transform * SfsMount.platform_frame(actor)
 if actor.model.unit.id=="RX_78GP03D":
  var hull := actor.visual.sprites.get("Crotch_D") as Sprite2D
  if hull != null:
   # Follow the animated plate, including its sprite offset and local scale.
   return hull.global_transform * Transform2D(-PI/2, hull.get_rect().get_center())
 var bone: Dictionary = actor.model.unit.skeleton.get("Body", EMPTY_SPEC)
 var pose: Dictionary = actor.visual.current_pose.get("Body", EMPTY_SPEC)
 var angle := deg_to_rad(float(bone.get("endDirOffset",0))+float(pose.get("dir",0)))
 var origin := Vector2(float(bone.get("y",0))+float(pose.get("y",0)),float(bone.get("x",0))+float(pose.get("x",0)))
 return actor.visual.global_transform * Transform2D(angle, origin)

func ignition_frame(actor: WarCombatActor) -> Transform2D:
 var body := exhaust_frame(actor)
 var outlets := _outlets(actor)
 if not outlets.is_empty():
  var center := Vector2.ZERO
  for nozzle: Outlet in outlets: center += nozzle.point
  body.origin = body * (center / outlets.size())
 return body

func _reserve_frames() -> void:
 if hulls.size() >= world.actors.size(): return
 var capacity := nearest_po2(world.actors.size())
 hulls.resize(capacity)
 frames.resize(capacity*3)
 colors.resize(capacity)
 ids.resize(capacity)
 bends.resize(capacity)

func _ring(state: Vector3i) -> void:
 trail_cursor = state.x
 trail_count = state.y
 trail_high_water = state.z

func _process(_delta: float) -> void:
 if uploaded_clock!=effect_clock:
  uploaded_clock=effect_clock;particle_material.set_shader_parameter("simulation_time",effect_clock)
 var visible_count: int = (burst_high_water if not bursts.is_empty() else trail_high_water if trail_count > 0 else 0) if Session.settings.particles else 0
 if batch.visible_instance_count != visible_count: batch.visible_instance_count = visible_count
 # The retained draw command already references the MultiMesh; transforms and
 # shader time update on the render server without rebuilding CanvasItem commands.
 if world.is_authority and not world.suspended and jet_tick==Engine.get_physics_frames():return
 jet_tick=Engine.get_physics_frames()
 var count := 0
 var pilot_count := 0
 var sfs_count := 0
 var submitted := 0
 if streams != null: _reserve_frames()
 jet_material.set_shader_parameter("simulation_time", world.elapsed)
 for actor in world.actors:
  if not actor.presentation_active or actor.hp <= 0 or (actor.motor.tank and not actor.motor.boost_allowed) or actor.silhouette or actor.fog_hidden: continue
  var mounted := not actor.sfs_unit.is_empty()
  var permanent := actor.motor.vehicle_type == "aircraft"
  var evading: bool = actor.abilities.evasion > 0
  var cruise: bool = actor.in_space or actor.parts.boost_pose
  var active := evading or (actor.parts.boost_pose and actor.visual.moving) or permanent or actor.tackle_remaining > 0 or (actor.visual.moving if actor.in_space else (actor.visual.boosting or actor.abilities.flying))
  if not active or (not evading and actor.tackle_remaining <= 0 and not permanent and not cruise and actor.boost_exhausted and actor.abilities.active.get("type", "") != "overboost"): continue
  var body := exhaust_frame(actor)
  var reversed := actor.velocity.length_squared()>0.01 and actor.velocity.normalized().dot(Vector2.from_angle(actor.facing)) < -0.25
  var boosting:bool = actor.boosting if mounted else actor.visual.boosting
  var reach := (0.5 if reversed else 1.0)*(0.6 if (permanent or cruise) and not boosting else 1.0)
  var red: bool = actor.abilities.active.get("type", "") in ["overdrive", "overboost"]
  var exhaust: Exhaust = exhausts.get(actor.actor_id)
  if exhaust == null:
   exhaust = Exhaust.new()
   exhausts[actor.actor_id] = exhaust
  exhaust.update(world.elapsed, actor.position, body.x.normalized(), actor.velocity)
  var pilot: bool = actor.on_foot()
  var jets := sfs_jets if mounted else (pilot_jets if pilot else jet_batch)
  var tint := Color(1 if red else 0,reach,0.63 if cruise else 0.81,exhaust.bend)
  var nozzles := _outlets(actor)
  if streams != null:
   if nozzles.is_empty(): continue
   hulls[submitted] = (nozzles[0].hull << 2) | (2 if mounted else int(pilot))
   frames[submitted*3] = body.x
   frames[submitted*3+1] = body.y
   frames[submitted*3+2] = body.origin
   colors[submitted] = tint
   submitted += 1
   continue
  var available := jets.instance_count
  for nozzle: Outlet in nozzles:
   var index := sfs_count if mounted else (pilot_count if pilot else count)
   if index >= available: break
   jets.set_instance_transform_2d(index, body * nozzle.jet)
   jets.set_instance_custom_data(index, tint)
   if mounted: sfs_count += 1
   elif pilot: pilot_count += 1
   else: count += 1
 if streams != null:
  if submitted > 0: streams.flames(submitted,hulls,frames,colors)
  else: streams.flush_jets()
  return
 if sfs_jets.visible_instance_count != sfs_count: sfs_jets.visible_instance_count = sfs_count
 if pilot_jets.visible_instance_count != pilot_count: pilot_jets.visible_instance_count = pilot_count
 if jet_batch.visible_instance_count != count: jet_batch.visible_instance_count = count

func retire_particle(p:Dictionary)->void:
 var slot:=int(p.get("gpu_slot",-1))
 if slot<0 or slot_generations[slot]!=int(p.gpu_generation):return
 slot_generations[slot]=-1
 for index in range(slot,slot+int(p.get("gpu_count",1))):batch.set_instance_color(index,Color(0,0,0,0))
