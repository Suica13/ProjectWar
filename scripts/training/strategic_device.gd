extends Node2D

const RADIUS := 36.0
const GROUND_Z := -4 # Above unit shadows (-10), below the unit body.
const MAX_HP := 40000.0
const UPRIGHT = preload("res://assets/shared/field/strategic.png")
const ACTIVE = preload("res://assets/shared/field/strategic_active.png")
const HELD = preload("res://assets/shared/field/strategic_held.png")
const FREIGHT = preload("res://assets/shared/field/cargo.png")
const FREIGHT_HELD = preload("res://assets/shared/field/cargo_held.png")
var freight := false
var support
var hp := MAX_HP
var operator = null
var carrier = null
var highlight := false
var targeted := false
var velocity := Vector2.ZERO
var actor_id := -1
var team := -1
var action := ""
var pressed := false
var held_until := -1.0
var hold := 0.0
# A carrier measures continuous input on its physics clock. Snapshots only
# acknowledge placement, never rewind the owner's progress between packets.
var local_hold := -1.0
var arm_epoch := 0
var remote_timed := false
var stunned := false
var fuse := -1.0
var progress := 0.0
var planting := false
var from := Vector2.ZERO
var destination := Vector2.ZERO
var axis := 0.0
var grip := 0.0
var arm_layer: Sprite2D
var impact := 0.0

func sprite() -> Texture2D:
	if freight: return FREIGHT_HELD if grip > 0.42 else FREIGHT
	if fuse >= 0: return ACTIVE
	return HELD if grip > 0.42 else UPRIGHT

func _ready():
	z_as_relative = false
	z_index = GROUND_Z
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func set_viewer_lock(value: bool):
	targeted = value
	queue_redraw()

func pickup(a):
	arm_epoch += 1
	stunned = false
	planting = false
	from = position
	carrier = a
	a.cargo = self
	arm_layer = null
	for layer in a.visual.layer_specs.values():
		if layer.bone == "RightArm" and layer.get("requiredParts",[]).has("rightArm"):
			arm_layer = a.visual.sprites.get(layer.name)
			break
	support.refresh_map()
	action = "pickup"
	progress = 0
	axis = a.facing
	a.arsenal.charge = 0
	a.arsenal.secondary_charge = 0
	a.visual.last_art_key = -1
	a.visual.pose_valid = false

func shown_hold() -> float:
	if action != "": return 0.0
	if not support.world.is_authority and local_hold >= 0: return local_hold
	return hold

func busy() -> bool:
	return action != "" or shown_hold() > 0.0

func predict_input(dt:float):
	if action != "" or carrier.stun_remaining > 0 or not support.eligible(carrier,shown_hold()>0):
		local_hold = -1.0
	elif local_hold < support.HOLD_TIME:
		local_hold = minf(support.HOLD_TIME,maxf(local_hold,0.0)+dt) if pressed else 0.0
		if local_hold >= support.HOLD_TIME-0.00001: local_hold = support.HOLD_TIME
	pressed = false

func receive_hold(milliseconds:int):
	if freight: return
	if action != "" or carrier.stun_remaining > 0 or not support.eligible(carrier,hold>0): return
	remote_timed = true
	hold = clampf(milliseconds * 0.001,0.0,support.HOLD_TIME)
	held_until = support.world.elapsed + 1.0
	if hold >= support.HOLD_TIME: place(true)

func place(activate: bool):
	if not action.is_empty() or carrier == null: return
	axis = carrier.facing
	if freight:
		destination = support.freight_position(carrier)
		if not destination.is_finite(): return
	else:
		destination = carrier.position + Vector2.from_angle(axis)*86
		if not support.world.line_clear(carrier.position,destination):
			destination = carrier.position + Vector2.from_angle(axis)*30
		destination = destination.clamp(Vector2.ZERO,Vector2(Session.city.width,Session.city.height))
	action = "place"
	planting = activate and not freight
	progress = 0
	hold = 0

func detach():
	if is_instance_valid(carrier):
		carrier.cargo = null
		carrier.visual.last_art_key = -1
		carrier.visual.pose_valid = false
		carrier.visual.submitted_frame = null
	carrier = null
	arm_layer = null
	z_index = GROUND_Z
	visible = true
	held_until = -1.0
	local_hold = -1.0
	remote_timed = false
	action = ""
	hold = 0
	pressed = false
	grip = 0
	queue_redraw()

func retire():
	hp = 0
	detach()
	if freight: support.training_crate = null
	else: support.devices.erase(self)
	support.refresh_map()
	queue_free()

func strike(a, weapon: Dictionary):
	hit(float(weapon.get("damage",weapon.get("damagePerShot",0))))
	support.world.confirm_hit(a,weapon,-1)

func hit(amount: float):
	if not support.world.is_authority or hp <= 0 or amount <= 0: return
	hp = maxf(0,hp-amount)
	impact = 0.15
	if hp <= 0:
		support.world.asset_effect("Explosion_Hit_1",position,0)
		retire()

func step(dt: float):
	impact = maxf(0,impact-dt)
	if fuse >= 0:
		fuse -= dt
		if fuse <= 0:
			support.detonate(self)
			return
	if carrier != null:
		# Arm damage prevents pickup but must not cancel a deployment already
		# in progress. A real stagger still interrupts it below.
		var deploying := hold > 0 or (action == "place" and planting)
		if not support.eligible(carrier,deploying) or carrier.emergency_return_remaining >= 0:
			if action != "pickup": position = carrier.position
			detach()
			support.refresh_map()
			return
		if carrier.stun_remaining > 0:
			if not stunned: arm_epoch += 1
			if action == "pickup":
				position = from
				detach()
				support.refresh_map()
				return
			action = ""
			held_until = -1.0
			hold = 0
			pressed = false
		stunned = carrier.stun_remaining > 0
		if action == "" and not freight:
			if remote_timed:
				# Loss may hide a release. Never arm from wall time alone.
				if held_until <= support.world.elapsed: hold = 0.0
			else:
				hold = hold+dt if pressed or held_until > support.world.elapsed else 0.0
			if hold >= support.HOLD_TIME-0.00001: place(true)
		elif action != "":
			progress = minf(1,progress+dt/support.PLACE_TIME)
			if progress >= 0.99999:
				if action == "place":
					position = destination
					if planting:
						operator = carrier
						fuse = support.COUNTDOWN
						GameAudio.cue("warning")
					detach()
					support.refresh_map()
					return
				action = ""
		var t := smoothstep(0.12,0.88,progress)
		grip = t if action == "pickup" else (1-t if action == "place" else 1.0)
		sync_grip(carrier.visual)
		pressed = false
	queue_redraw()

# Sample the same resolved frame as the visible arm, including visual height
# and client-side movement interpolation. Legacy rigs use a model-space mount.
func sync_grip(visual):
	if carrier == null: return
	# Keep the grip behind the visible forearm even when animation art changes Z.
	var arm_z := arm_layer.z_index if is_instance_valid(arm_layer) else 40
	z_index = carrier.z_index + visual.z_index + arm_z - 1
	visual.ensure_rig_pose()
	var mount := "ArmR_WeaponRoot" if visual.rig_rest.has("ArmR_WeaponRoot") else "RightArm"
	var base: Dictionary = visual.rig_rest[mount]
	var pose: Dictionary = visual.bone_delta(mount)
	var angle := deg_to_rad(float(base.get("endDirOffset",0))+float(base.get("drawDirOffset",0))+float(pose.get("dir",0)))
	var local := Vector2(float(base.y)+float(pose.get("y",0)),float(base.x)+float(pose.get("x",0))-float(pose.get("height",0)))
	if mount == "RightArm": local += Vector2(11.5,1).rotated(angle)
	var hand: Vector2 = support.to_local(visual.to_global(local))
	position = hand if action == "" else (from if action == "pickup" else destination).lerp(hand,grip)
	axis = wrapf(visual.global_rotation+angle-support.global_rotation,-PI,PI)
	queue_redraw()

# Use a private pose, leaving the shared locomotion frames untouched.
func carry_pose(base: Dictionary) -> Dictionary:
	var pose := base.duplicate()
	var bend := sin(progress*PI) if action != "" else 0.0
	for bone in ["RightArm","RightShoulder","Body","Head"]:
		var delta: Dictionary = base.get(bone,{}).duplicate()
		if bone == "RightArm":
			delta.x = 0.5+float(delta.get("x",0))*0.4
			delta.y = 4.0+4.0*bend+float(delta.get("y",0))*0.4
			delta.dir = -9.0-24.0*bend+float(delta.get("dir",0))*0.4
		else:
			delta.y = float(delta.get("y",0))+bend*(3 if bone=="RightShoulder" else 1.6)
			delta.dir = float(delta.get("dir",0))-bend*9
		pose[bone] = delta
	return pose

func _draw():
	if hp <= 0: return
	var carrying := carrier != null
	if fuse >= 0: danger()
	var tex := sprite()
	var box := Rect2(-tex.get_size()*1.2,tex.get_size()*2.4)
	var tint := Color("ff7660") if impact > 0 else Color.WHITE
	# The cage handle is above its center. Keep that point at the hand as
	# the forearm rotates. The strategic device has a recessed central grip.
	var offset := Vector2(0,14.4*grip).rotated(axis) if freight else Vector2.ZERO
	draw_set_transform(offset,axis if grip > 0.42 else 0.0)
	draw_texture_rect(tex,Rect2(box.position+Vector2(-5,6),box.size),false,Color(0,0,0,0.38))
	if not carrying and (highlight or targeted):
		var outline := Color("ffb456") if targeted else Color("5bfff4")
		for sign_xy in [Vector2(-1,-1),Vector2(-1,1),Vector2(1,-1),Vector2(1,1)]:
			var corner: Vector2 = sign_xy*Vector2(36,40)
			draw_polyline(PackedVector2Array([corner-Vector2(12*sign_xy.x,0),corner,corner-Vector2(0,12*sign_xy.y)]),outline,2.0)
	draw_texture_rect(tex,box,false,tint)
	if fuse >= 0:
		var glow := 0.08+0.08*(1.0+cos(fuse*TAU*2))
		for lamp in [Vector2(-1,-8),Vector2(-6,0),Vector2(4.5,0)]:
			draw_circle(lamp*2.4,11.0,Color(1,0.18,0.58,glow))
	draw_set_transform(Vector2.ZERO)
	if freight: return
	if not carrying:
		draw_rect(Rect2(-48,-55,96,10),Color("0b131b"))
		draw_rect(Rect2(-46,-53,92*hp/MAX_HP,6),Color("ffbb66"))
	elif shown_hold() > 0:
		draw_rect(Rect2(-55,55,110,10),Color("0b131b"))
		draw_rect(Rect2(-53,57,106*shown_hold()/support.HOLD_TIME,6),Color("ffbf42"))

# Keep the danger line at the actual blast radius. Three layers of moving
# sparks converge on the device without covering terrain or silhouettes.
func danger():
	var r: float = support.BLAST_RADIUS
	var ratio: float = 1-fuse/support.COUNTDOWN
	var pulse := 0.5+0.5*cos(fuse*TAU*2)
	var rim := PackedVector2Array()
	var inner := PackedVector2Array()
	for i in 520:
		var direction := Vector2.from_angle(i*2.399963+ratio*0.32)
		var phase := fposmod(i*0.618034+ratio*5,1.0)
		var edge := direction*(r-38.0*phase)
		rim.append(edge)
		rim.append(edge-direction*(12+22*(1-phase)))
		var t := fposmod(i*0.41421356+ratio*2.5,1.0)
		var rad := r*(1-t)
		var spark := direction*rad
		inner.append(spark)
		inner.append(spark-direction*minf(rad,8+20*t))
	draw_multiline(rim,Color(1,0.32+0.26*pulse,0.09,0.78+0.22*pulse),5)
	draw_multiline(inner,Color(1,0.44,0.12,0.46+0.32*ratio),3.5)
	for i in 40:
		var n := Vector2.from_angle(TAU*i/40+ratio*0.75)
		draw_circle(n*90,4,Color("ffd277") if i<ratio*40 else Color(1,0.23,0.1,0.32))
