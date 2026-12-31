extends Node2D
## Local presentation only. Never write team radar, physics layers or snapshots.
const Perception = preload("res://scripts/ai/perception.gd")
const TeamRadar = preload("res://scripts/components/team_radar.gd")
const Masks = preload("res://scripts/rendering/fog_masks.gd")
const BLUE := Color("45b3ff")
const RED := Color("ff5263")
const UNKNOWN := Color("f4f8ff")
const MAX_OPACITY := 0.25
var contacts: Array[WarCombatActor] = []
var masks: Masks
var _coverage := Rect2()
var observer: WarCombatActor
# The local death replay can receive sight, but cannot relay it to teammates.
var death_view := false
var _linked: Dictionary = {}
var _source: Dictionary = {}
var _retry_at: Dictionary = {}
var _time := 0.0
var _live := false

func _ready() -> void:
	name = "FogSilhouettes"
	z_index = 410
	var rim := ShaderMaterial.new()
	rim.shader = preload("res://shaders/fog_silhouette.gdshader")
	material = rim
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

func _sees(world: WarBattleWorld, viewer: WarCombatActor, unit: WarCombatActor, direct_view := false) -> bool:
	# Particle fields disrupt signals, not the camera's direct line of sight.
	# Keep terrain occlusion in both cases and limit relayed sightings to sensors.
	var eligible := viewer.UnitEnvironment.can_shoot(viewer,unit) if direct_view else Perception.in_sight(viewer,unit)
	return eligible and world.line_clear(viewer.position,unit.position)

# In open combat every opponent may already be in direct view. Build the
# relays' coverage once on first occlusion, never on ticks that don't use it.
var _need_relays := false

func _prepare_relays(world: WarBattleWorld) -> void:
	_need_relays = false
	for ally: WarCombatActor in world.actors:
		if ally != observer and ally.team == observer.team and TeamRadar.can_share(ally,world.strategic) and not world.pilots.abandoned.has(ally.actor_id):
			# Cheap broad phase before any ray casts across the formation.
			var radius := Perception.perception_radius(ally)
			var half := Vector2.ONE * radius if radius > 1380.0 else Vector2(1200,675)
			var area := Rect2(ally.position-half,half*2.0).grow(1.0)
			_coverage = area if _linked.is_empty() else _coverage.merge(area)
			_linked[ally] = area

# Validate an existing sight line every tick, but stagger expensive searches for
# a new observer behind cover. Radar echoes and unmanned devices never reveal models.
func _shared_sight(world: WarBattleWorld, unit: WarCombatActor) -> bool:
	if _need_relays: _prepare_relays(world)
	if _linked.is_empty() or not _coverage.has_point(unit.position): return false
	var last: WarCombatActor = _source.get(unit)
	if last != null and _linked.has(last) and _sees(world,last,unit): return true
	if _time < _retry_at.get(unit,0.0): return false
	for ally: WarCombatActor in _linked:
		if ally != last and _linked[ally].has_point(unit.position) and _sees(world,ally,unit):
			_source[unit] = ally
			_retry_at.erase(unit)
			return true
	_source.erase(unit)
	_retry_at[unit] = _time + (4 + unit.actor_id % 3) / 60.0
	return false

func _near(unit: WarCombatActor) -> bool:
	return Perception.in_range(observer,unit,Perception.perception_radius(observer),0.5)

func _visible_to_observer(world: WarBattleWorld, unit: WarCombatActor, in_view: bool) -> bool:
	var friendly := unit.team == observer.team
	# Parked friendly hulls are identifiable, but never relay sight to the team.
	if friendly and (_linked.has(unit) or unit.UnitEnvironment.friendly_link(unit,observer)): return true
	if _sees(world,observer,unit,in_view): return true
	return not friendly and _shared_sight(world,unit)

# The observer's team, field state and network subscriptions remain live
# script inputs. Only geometry, relay selection and retry clocks are batched.
var _pass := preload("res://scripts/core/battle_backend.gd").create("WarVisibilityPass", "--script-fog")
var _bound: Array = []
var _flags := PackedByteArray()
var _radii := PackedFloat64Array()
const FRIENDLY := 1
const LINKED := 2
const RELAY := 4
const TRACKED := 8
const ON_SCREEN := 16
const SEEN := 32

func _flat_contacts(world: WarBattleWorld, view: Rect2, remote: bool, sharing: bool, cut: bool) -> PackedByteArray:
	if world.actors != _bound:
		_bound.assign(world.actors)
		_pass.bind_roster(_bound)
		_flags.resize(_bound.size())
		_radii.resize(_bound.size())
	var field = world.strategic
	var jammed_area: bool = field != null and (field.remaining > 0 or field.previous_remaining > 0)
	var link: bool = observer.team in [0,1] and (not jammed_area or not field.jammed(observer.position))
	for i in _bound.size():
		var unit: WarCombatActor = _bound[i]
		var flags := 0
		if unit != observer:
			if not unit.awaiting_deployment and (not remote or world.network.interest_ids.has(unit.actor_id)):
				flags |= TRACKED
			if unit.team == observer.team:
				flags |= FRIENDLY
				if link and not world.pilots.abandoned.has(unit.actor_id) and (not jammed_area or not field.jammed(unit.position)):
					flags |= LINKED
					if sharing and unit.hp > 0 and not unit.exploded and not unit.awaiting_deployment and unit.parked_by < 0:
						flags |= RELAY
						_radii[i] = Perception.perception_radius(unit)
			else:
				flags |= (unit.actor_id % 3) << 6
		_flags[i] = flags
	var terrain: RefCounted = world.projectile_system.native_query if world.projectile_system != null and world.projectile_system.probe_sight else null
	return _pass.evaluate(world.get_world_2d().direct_space_state,terrain,observer.position,
		Perception.perception_radius(observer),view,_flags,_radii,_time,cut or not sharing)

func refresh(world: WarBattleWorld, delta := 1.0/60.0) -> void:
	var had_contacts := not contacts.is_empty()
	contacts.clear()
	_time += delta
	var viewer: WarCombatActor = world.player
	if is_instance_valid(world.camera_target) and world.camera_target.hp > 0 and not world.camera_target.awaiting_deployment:
		viewer = world.camera_target
	if viewer != world.player or viewer.hp > 0: death_view = false
	var live := death_view or (viewer.hp > 0 and not viewer.awaiting_deployment and not viewer.exploded)
	# Never carry the previous pilot's last frame through a spectator cut.
	var cut := observer != viewer or live != _live
	observer = viewer
	_live = live
	var sharing := live and TeamRadar.can_share(observer,world.strategic)
	if death_view:
		sharing = world.strategic == null or not world.strategic.jammed(observer.position)
	if cut or not sharing:
		_source.clear()
		_retry_at.clear()
	_linked.clear()
	_need_relays = sharing
	var size: Vector2 = world.get_viewport_rect().size / world.camera.zoom
	var view := Rect2(world.camera.position + world.camera.offset - size * 0.5, size).grow(400.0)
	var remote := not world.is_authority and world.network != null
	var snapshot := PackedByteArray()
	if _pass != null and live and world.city.relief == null:
		snapshot = _flat_contacts(world,view,remote,sharing,cut)
	for i in world.actors.size():
		var unit: WarCombatActor = world.actors[i]
		if unit == observer:
			unit.set_fog(false,0.0,true)
			continue
		# A guest must not draw stale off-subscription replicas.
		var tracked: bool
		var in_view: bool
		var seen: bool
		if snapshot.is_empty():
			tracked = live and not unit.awaiting_deployment and (not remote or world.network.interest_ids.has(unit.actor_id))
			in_view = view.has_point(unit.position)
			seen = tracked and _visible_to_observer(world,unit,in_view)
		else:
			tracked = (snapshot[i] & TRACKED) != 0
			in_view = (snapshot[i] & ON_SCREEN) != 0
			seen = (snapshot[i] & SEEN) != 0
		unit.set_fog(not seen,delta,cut or not tracked or unit.hp <= 0 or unit.exploded)
		if unit.fog_visibility <= 0.0:
			if unit.presentation_active: unit.presentation_active = false
			if unit.visible: unit.visible = false
		if tracked and in_view and unit.fog_visibility < 1.0 and unit.hp > 0 and not unit.exploded:
			contacts.append(unit)
	if not contacts.is_empty() and masks == null and DisplayServer.get_name() != "headless":
		masks = Masks.new()
		add_child(masks)
	if masks != null and (had_contacts or not contacts.is_empty()):
		masks.capture(contacts,delta)
		queue_redraw()

func signal_color(world: WarBattleWorld, unit: WarCombatActor) -> Color:
	if world.pilots.abandoned.has(unit.actor_id): return UNKNOWN
	if world.strategic != null and not _near(unit):
		if world.strategic.jammed(observer.position) or world.strategic.jammed(unit.position):
			return UNKNOWN
	match unit.team:
		0: return BLUE
		1: return RED
		_: return UNKNOWN

func signal_opacity(unit: WarCombatActor) -> float:
	# World distance keeps strength stable while zooming. At one sensor radius
	# the silhouette is half as opaque, with no cutoff at the recognition boundary.
	var reach := Perception.perception_radius(observer)
	return MAX_OPACITY / (1.0 + observer.position.distance_squared_to(unit.position) / (reach * reach))

func _draw() -> void:
	if contacts.is_empty() or not is_instance_valid(observer) or masks == null: return
	var world: WarBattleWorld = get_parent()
	var atlas := masks.get_texture()
	for unit in contacts:
		if not is_instance_valid(unit) or unit.hp <= 0 or unit.awaiting_deployment or unit.exploded: continue
		if not masks.tiles.has(unit): continue
		var tile: Array = masks.tiles[unit]
		var tint := signal_color(world,unit)
		tint.a = signal_opacity(unit) * (1.0 - unit.modulate.a)
		if unit.presentation_active:
			# Keep the outline aligned with interpolated replicas during a fade.
			draw_set_transform_matrix(unit.transform * unit.visual.transform)
		else:
			var center := unit.position - Vector2(0,unit.elevation)
			var height_scale := unit.visual.scale_at_height(unit.elevation)
			draw_set_transform(center,unit.facing,Vector2.ONE*height_scale)
		draw_texture_rect_region(atlas,tile[0],tile[1],tint)
