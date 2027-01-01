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
var observer: WarCombatActor
# The local death replay can receive sight, but cannot relay it to teammates.
var death_view := false
var _time := 0.0
var _live := false

func _ready() -> void:
	name = "FogSilhouettes"
	z_index = 410
	var rim := ShaderMaterial.new()
	rim.shader = preload("res://shaders/fog_silhouette.gdshader")
	material = rim
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

func _near(unit: WarCombatActor) -> bool:
	return Perception.in_range(observer,unit,Perception.perception_radius(observer),0.5)


# The observer's team, field state and network subscriptions remain live
# script inputs. Only geometry, relay selection and retry clocks are batched.
var _pass := preload("res://scripts/core/battle_backend.gd").required("WarVisibilityPass")
var _bound: Array = []
var _flags := PackedByteArray()
var _radii := PackedFloat64Array()
const FRIENDLY := 1
const LINKED := 2
const RELAY := 4
const TRACKED := 8
const ON_SCREEN := 16
const SEEN := 32

func _contacts(world: WarBattleWorld, view: Rect2, remote: bool, sharing: bool, cut: bool) -> PackedByteArray:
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
	return _pass.evaluate(world.get_world_2d().direct_space_state,terrain,observer,world.city.relief,
		Perception.perception_radius(observer),view,_flags,_radii,_time,cut or not sharing)

func refresh(world: WarBattleWorld, delta := 1.0/60.0) -> void:
	# Spectator camera cuts can also arrive between ticks. The next regular
	# pass will observe the new camera before publishing any contacts.
	if WarBattleWorld.physics_locked(): return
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
	var size: Vector2 = world.get_viewport_rect().size / world.camera.zoom
	var view := Rect2(world.camera.position + world.camera.offset - size * 0.5, size).grow(400.0)
	var remote := not world.is_authority and world.network != null
	var snapshot := PackedByteArray()
	if live:
		snapshot = _contacts(world,view,remote,sharing,cut)
	for i in world.actors.size():
		var unit: WarCombatActor = world.actors[i]
		if unit == observer:
			unit.set_fog(false,0.0,true)
			continue
		# A guest must not draw stale off-subscription replicas.
		var flags := snapshot[i] if live else 0
		var tracked := (flags & TRACKED) != 0
		var in_view := (flags & ON_SCREEN) != 0
		var seen := (flags & SEEN) != 0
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
