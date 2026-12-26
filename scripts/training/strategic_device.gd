extends Node2D

const RADIUS := 36.0
const GROUND_Z := -4 # Above unit shadows (-10), below the unit body.
const MAX_HP := 40000.0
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
var fuse := -1.0
var progress := 0.0
var planting := false
var from := Vector2.ZERO
var destination := Vector2.ZERO
var axis := 0.0
var grip := 0.0
var arm_layer: Sprite2D
var impact := 0.0

# The 0079 portable radar occupies roughly 20 x 44 pixels of a 55 x 64 canvas.
static func whitebox(standing: bool) -> Texture2D:
	var size := Vector2i(20,24) if standing else Vector2i(42,17)
	var im := Image.create(size.x,size.y,false,Image.FORMAT_RGBA8)
	im.fill(Color("141c24"))
	var w := size.x
	var h := size.y
	im.fill_rect(Rect2i(1,1,w-2,h-2),Color("a5b4bf"))
	im.fill_rect(Rect2i(2,2,w-4,h-6),Color("f1f4f2"))
	for x in [4,w-6]:
		im.fill_rect(Rect2i(x,1,2,h-2),Color("556375"))
	if standing:
		for y in [2,14]:
			im.fill_rect(Rect2i(1,y,w-2,2),Color("344858"))
		im.fill_rect(Rect2i(6,6,8,6),Color("334354"))
		im.fill_rect(Rect2i(7,7,6,2),Color("ffae4b"))
		im.fill_rect(Rect2i(1,19,18,3),Color("667481"))
	else:
		im.fill_rect(Rect2i(15,5,12,7),Color("344858"))
		im.fill_rect(Rect2i(17,7,8,3),Color("a9f8ff"))
		im.fill_rect(Rect2i(31,3,3,8),Color("f3ab52"))
	return ImageTexture.create_from_image(im)

func _ready():
	z_as_relative = false
	z_index = GROUND_Z
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func set_viewer_lock(value: bool):
	targeted = value
	queue_redraw()

func pickup(a):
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

func place(activate: bool):
	if not action.is_empty() or carrier == null: return
	axis = carrier.facing
	destination = carrier.position + Vector2.from_angle(axis)*86
	if not support.world.line_clear(carrier.position,destination):
		destination = carrier.position + Vector2.from_angle(axis)*30
	destination = destination.clamp(Vector2.ZERO,Vector2(Session.city.width,Session.city.height))
	action = "place"
	planting = activate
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
	action = ""
	hold = 0
	pressed = false
	grip = 0
	queue_redraw()

func retire():
	hp = 0
	detach()
	support.devices.erase(self)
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
		if not support.eligible(carrier) or carrier.emergency_return_remaining >= 0:
			if action != "pickup": position = carrier.position
			detach()
			support.refresh_map()
			return
		if carrier.stun_remaining > 0:
			if action == "pickup":
				position = from
				detach()
				support.refresh_map()
				return
			action = ""
			held_until = -1.0
			hold = 0
			pressed = false
		if action == "":
			hold = hold+dt if pressed or held_until > support.world.elapsed else 0.0
			if hold >= support.HOLD_TIME-0.00001: place(true)
		else:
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
	var tex: Texture2D = support.horizontal if grip>0.42 else support.upright
	var box := Rect2(-tex.get_size()*1.3,tex.get_size()*2.6)
	var tint := Color("ff7660") if fuse >= 0 or impact > 0 else Color.WHITE
	draw_set_transform(Vector2.ZERO,axis*grip)
	draw_rect(Rect2(box.position+Vector2(-5,6),box.size),Color(0,0,0,0.38))
	if highlight or targeted:
		draw_rect(box.grow(3),Color("ffb456") if targeted else Color("5bfff4"),false,4)
	draw_texture_rect(tex,box,false,tint)
	draw_set_transform(Vector2.ZERO)
	if not carrying:
		draw_rect(Rect2(-48,-55,96,10),Color("0b131b"))
		draw_rect(Rect2(-46,-53,92*hp/MAX_HP,6),Color("ffbb66"))
	elif hold > 0:
		draw_rect(Rect2(-55,55,110,10),Color("0b131b"))
		draw_rect(Rect2(-53,57,106*hold/support.HOLD_TIME,6),Color("ffbf42"))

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
