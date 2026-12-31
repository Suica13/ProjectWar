extends WarBattleWorld
## One active controller. Inert templates supply mesh and weapon data for the two teams.
const Stage = preload("res://scripts/batch/BatchStage.cs")
const Rig = preload("res://scripts/gm_visual.gd")
const CELL_SIZE := 224
var count := 100
var live_input := false
var running := false
var stage
var coordinate_bounds:=Vector2.ZERO
var center := Vector2.ZERO
var start := Vector2.ZERO
var player_usec := 0
var pilot_shots := 0
var rigs:Array[Node2D]=[]
var stride:=1
var rig_count:=0
var rig_usec:=0
var rig_poses:=0
var previous:=PackedInt32Array()
var gun_ports:Dictionary={}
var previous_pose_tick:=-1
var rig_sources:Array[WarCombatActor]=[]
var compiled_rigs:=0
var shot_clips:PackedStringArray=[]
var interpolation:=false
var simulated := 0
var wall_rects: Array[Rect2] = []

func _ready() -> void:
	super._ready()
	ai_enabled = false
	center = Vector2(Session.city.width,Session.city.height)*0.5
	var cols := ceili(sqrt(count*16.0/9.0)/2.0)*2
	var rows := ceili(float(count)/cols)
	var fit := get_viewport_rect().size/(Vector2(cols,rows)*86+Vector2(620,580))
	camera.zoom = Vector2.ONE*minf(fit.x,fit.y)
	coordinate_bounds = Vector2(cols*43+250,rows*43+230)
	camera.position = center
	camera.reset_physics_interpolation()
	camera.force_update_scroll()
	for unit:WarCombatActor in actors:
		unit.set_deployment_pending(false)
		unit.entry_remaining = 0
		unit.invulnerable = 0
		unit.hp = 10000000
		unit.visible = false
		unit.position = center
		unit.reset_physics_interpolation()
	# Exclude the reference actor from the world's shadow pass.
	actors[1].presentation_active = false
	actors[1].awaiting_deployment = true
	actors[1].position = Vector2(-5000,-5000)
	interpolation = ProjectSettings.get_setting("physics/common/physics_interpolation",false)
	actors[1].collision_layer = 0
	actors[1].collision_mask = 0
	actors[1].set_process(false)
	actors[1].visual.set_process(false)
	presented_count = count

func _atlas(source:WarCombatActor) -> Texture2D:
	# Bake all poses in one viewport pass. No files or per-frame texture readback.
	var view := SubViewport.new()
	view.world_2d = World2D.new()
	view.transparent_bg = true
	view.size = Vector2i.ONE*CELL_SIZE*8
	view.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	var gun := source.weapon_data()
	for j in 64:
		var unit := Rig.new()
		unit.model = source.model
		unit.weapon_slot = source.slot
		unit.position = Vector2((j%8+0.5)*CELL_SIZE,(floori(j/8.0)+0.5)*CELL_SIZE)
		view.add_child(unit)
		unit.set_process(false)
		var state := (j>>3)%4
		unit.moving = state==1 or state==2
		unit.boosting = state==2
		unit.shield_visible = j<32 and source.shield_hp>0
		unit.clock = float(j%8)/8.0
		if state==3:
			unit.play_attack(gun.clip)
			unit.attack_time = float(j%8)/60.0
		unit.update_pose(0.0)
		unit.reset_physics_interpolation()
		if j==24:
			gun_ports[source.team]=unit.muzzle_position(source.slot)-unit.global_position
	for i in 3: await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	view.queue_free()
	if image==null or image.get_used_rect().size.x < 7*CELL_SIZE: return null
	# Gutter validation catches art extending into another frame at bake time.
	var distinct := {}
	for j in 64:
		var offset := Vector2i(j%8, j>>3)*CELL_SIZE
		var tile := image.get_region(Rect2i(offset,Vector2i.ONE*CELL_SIZE))
		var ink := tile.get_used_rect()
		if ink.size==Vector2i.ZERO or not Rect2i(2,2,CELL_SIZE-4,CELL_SIZE-4).encloses(ink):
			push_error("Clipped or blank pose %d/%d %s"%[source.team,j,str(ink)])
			return null
		distinct[hash(tile.get_data())]=true
	print("ATLAS ",source.team," ",distinct.size()," distinct frames")
	if distinct.size()<4: return null
	return ImageTexture.create_from_image(image)

func _profile(unit:WarCombatActor) -> PackedFloat32Array:
	var gun := unit.weapon_data()
	var item:Dictionary = gun.tuning
	var motor := unit.motor
	var group := 3 if unit.shield_hp>0 else 0
	var fire:Dictionary = gun.get("burst",{})
	var raw_dp := float(gun.damageProfile.direct.dp)
	var effective := float(gun.damage)*(1.30 if unit.team==0 else 1.20)
	var port:Vector2=gun_ports[unit.team]
	print("PORT ",port)
	print("PROFILE ",gun.id," slot ",unit.slot,"  ",unit.arsenal.capacities[unit.slot],"/",unit.arsenal.reserves[unit.slot])
	return PackedFloat32Array([motor.speeds[group],motor.speeds[group+6],motor.turns[0],motor.boost_capacity,
		item.interval,item.reload,unit.arsenal.capacities[unit.slot],item.range,item.speed,
		effective,raw_dp+25,deg_to_rad(float(gun.projectile.spreadAngle)),port.x,fire.get("count",1),fire.get("interval",0),
		unit.arsenal.reserves[unit.slot],unit.get_node("BodyCollision").shape.radius,port.y])

func assemble(cache: Dictionary, workers:int, cover:bool) -> bool:
	for unit:WarCombatActor in actors:
		if not cache.has(unit.team):
			cache[unit.team] = await _atlas(unit)
			if cache[unit.team]==null: return false
			cache["port%d"%unit.team]=gun_ports[unit.team]
		else: gun_ports[unit.team]=cache["port%d"%unit.team]
	stage = Stage.new()
	stage.position = center
	add_child(stage)
	stage.setup(count,workers,cache[0],cache[1],true)
	for unit:WarCombatActor in actors:
		stage.equip(unit.team,_profile(unit))
	rig_count = clampi(rig_count,0,count-1)
	stage.rig_budget(rig_count)
	previous.resize(rig_count)
	previous.fill(-1)
	if rig_count>0:
		# A detached preview selects the editor rig. Supply a frozen loadout so
		# each view builds and uses the real compiled battle rig/layer cache.
		var blue_source:=WarCombatActor.new()
		blue_source.config=player.config.duplicate(true)
		blue_source.position=Vector2(-6000,-6000)
		add_child(blue_source)
		blue_source.collision_layer=0
		blue_source.collision_mask=0
		blue_source.visible=false
		blue_source.set_process(false)
		blue_source.visual.set_process(false)
		rig_sources=[blue_source,actors[1]]
		for source in rig_sources: shot_clips.append(source.weapon_data().clip)
	for j in rig_count:
		var source:WarCombatActor=rig_sources[(j+1)%2]
		var unit:=Rig.new()
		unit.model=source.model
		unit.weapon_slot=source.slot
		unit.actor=source
		add_child(unit)
		unit.set_process(false)
		unit.build_model()
		if unit.battle_rig!=null and unit.native_layers!=null: compiled_rigs+=1
		rigs.append(unit)
	if rig_count>0: print("BATTLE RIG ", compiled_rigs, "/",rig_count)
	if cover:
		# The centre seam between the two columns is 86 wide.
		for y in [-345,-75,195]:
			var rect := Rect2(-11,y,22,150)
			stage.cover(rect.position,rect.end)
			wall_rects.append(rect)
			var body := StaticBody2D.new()
			body.position = center+rect.get_center()
			body.collision_layer = 2
			var hit := CollisionShape2D.new()
			hit.shape = RectangleShape2D.new()
			hit.shape.size = rect.size
			body.add_child(hit)
			add_child(body)
		queue_redraw()
	player.position = center+stage.spawn_point()
	start = player.position
	player.facing = 0.0
	player.visible = true
	player.presentation_active = true
	player.visual.rotation = 0
	player.reset_physics_interpolation()
	stage.present(1.0)
	_sync_rigs()
	return true

func _draw() -> void:
	for rect in wall_rects:
		var area := Rect2(center+rect.position,rect.size)
		draw_rect(area,Color("172635"))
		draw_rect(area.grow(-3),Color("8a826e"))

func _fire(actor, origin:Vector2, direction:Vector2, _weapon_data:Dictionary) -> void:
	if actor==player and running:
		stage.shot(origin-center,direction)
		pilot_shots+=1

func _physics_process(delta:float) -> void:
	if not running: return
	var t := Time.get_ticks_usec()
	if live_input:
		player.order_move = Vector2(float(Input.is_key_pressed(KEY_D))-float(Input.is_key_pressed(KEY_A)),
			float(Input.is_key_pressed(KEY_S))-float(Input.is_key_pressed(KEY_W))).limit_length()
		player.order_boost = Input.is_key_pressed(KEY_SHIFT)
		player.order_target = get_global_mouse_position()
		player.order_aim = player.position.direction_to(player.order_target)
		player.order_fire = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		if Input.is_key_pressed(KEY_R): player.reload_weapon()
	else:
		var dest := start+Vector2(120, 90 if (simulated/60)%2==0 else -90)
		player.order_move = player.position.direction_to(dest) if player.position.distance_to(dest)>8 else Vector2.ZERO
		player.order_aim = Vector2.RIGHT
		player.order_target = player.position+Vector2.RIGHT*1200
		player.order_fire = true
	player.begin_world_step(delta,Rect2(center-Vector2.ONE*5000,Vector2.ONE*10000),true)
	if simulated>0 and simulated%1200==0:
		player.arsenal.reserves[player.slot]=player.arsenal.plans[player.slot].reserve_limit
	player.tick(delta)
	player.position = center+(player.position-center).clamp(-coordinate_bounds,coordinate_bounds)
	player_usec += Time.get_ticks_usec()-t
	var result:Vector4 = stage.tick(player.position-center,player.velocity,player.facing)
	player.hp = result.x
	player.shield_hp = result.y
	player.dp = result.z
	player.stun_remaining = result.w
	simulated += 1

func _process(_delta:float) -> void:
	if not running: return
	advance_pose_phase(Engine.get_physics_frames())
	stage.present(Engine.get_physics_interpolation_fraction() if interpolation else 1.0)
	if rig_count>0 and previous_pose_tick!=simulated: _sync_rigs()

func _sync_rigs()->void:
	if rig_count==0:return
	var t:=Time.get_ticks_usec()
	var columns:PackedFloat32Array=stage.rig_poses()
	var gap:=maxi(1,simulated-previous_pose_tick)
	previous_pose_tick=simulated
	for j in rig_count:
		var k:=j*8
		var id:=int(columns[k])
		var age:=int(columns[k+6])
		var unit=rigs[j]
		unit.position=center+Vector2(columns[k+1],columns[k+2])
		unit.rotation=columns[k+3]
		var swapped:=id!=previous[j]
		var shield:=columns[k+7]>0
		if swapped:
			previous[j]=id
			unit.reset_physics_interpolation()
		if not swapped and (simulated+j)%stride>=gap and unit.shield_visible==shield and age>=gap: continue
		unit.shield_visible=shield
		unit.moving=columns[k+4]>0
		unit.boosting=columns[k+5]>0
		unit.attack_clip=shot_clips[id%2] if age<6 else ""
		unit.attack_time=age/60.0 if age<6 else 0.0
		unit.clock=simulated/60.0+float(id%53)/60
		unit.update_pose(0.0)
		rig_poses+=1
	rig_usec+=Time.get_ticks_usec()-t
