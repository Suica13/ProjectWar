extends Control
var screen
var world
var textures: Dictionary = {}
var boost_extent := Vector2.ZERO
var boost_lines := PackedVector3Array()

func _prepare_boost() -> void:
	boost_lines.resize(40)
	for i in 40:
		var d := Vector2.from_angle(i*2.39996323)
		var edge := minf((size.x/2+80)/maxf(0.01,absf(d.x)),(size.y/2+90)/maxf(0.01,absf(d.y)))
		boost_lines[i] = Vector3(d.x,d.y,edge)
	boost_extent = size

var airflow_offset := 0.0
var airflow_time := -1.0

static func airflow_strength(actor) -> float:
	if actor.in_space: return 0.0
	var height := smoothstep(20.0,30.0,actor.elevation)
	if actor.relief != null:
		height = smoothstep(actor.relief.HIGH_AIR-actor.relief.LEVEL,actor.relief.HIGH_AIR,actor.relief.combat_height(actor))
	return height*clampf((actor.velocity.length()-35)/240,0,1)

func texture(path: String) -> Texture2D:
	if not path.begins_with("res://"): path = "res://assets/" + path
	if not textures.has(path): textures[path] = load(path)
	return textures[path]
var amber_falloff:GradientTexture2D
var shock_start:=0.0
var shock_previous:=0.0

func _draw_disruption(remaining:float,down:bool):
	if amber_falloff==null:
		amber_falloff=GradientTexture2D.new()
		amber_falloff.width=128
		amber_falloff.height=4
		amber_falloff.fill_to=Vector2.RIGHT
		amber_falloff.gradient=Gradient.new()
		amber_falloff.gradient.offsets=PackedFloat32Array([0.0,0.14,0.47,1.0])
		amber_falloff.gradient.colors=PackedColorArray([Color.WHITE,Color(1,1,1,0.58),Color(1,1,1,0.17),Color.TRANSPARENT])
	if remaining>shock_previous:shock_start=remaining
	shock_previous=remaining
	var fade:=smoothstep(0,0.12,remaining)
	var ratio:=clampf(remaining/maxf(shock_start,0.001),0.0,1.0)
	var energy:=fade*(0.86+0.14*cos(world.elapsed*TAU*1.3))
	var amber:=Color("ffae30") if down else Color("ffcf54")
	var reach:=minf(size.x*0.09,104 if down else 70)
	var center_y:=roundf(size.y*0.5)
	var span:=minf(size.y*0.18,104 if down else 77)
	# Only the two narrow edge strips are shaded. Each side drains toward the center.
	for side in [1,-1]:
		draw_set_transform(Vector2(0 if side==1 else size.x,center_y),0,Vector2(side,1))
		draw_texture_rect(amber_falloff,Rect2(0,-center_y,reach,size.y),false,Color(amber,energy*(0.44 if down else 0.27)))
		for sign_y in [-1,1]:
			var path:=PackedVector2Array([Vector2(0,(span+30)*sign_y),Vector2(13,(span+10)*sign_y),Vector2(13,24*sign_y),Vector2(6,14*sign_y)])
			draw_polyline(path,Color("311c10",fade*0.82),6,true)
			draw_polyline(path,Color(amber,energy),2,true)
			var length:=span-16
			draw_rect(Rect2(5,24 if sign_y>0 else -24-length,4,length),Color("271908",0.52*fade))
			draw_rect(Rect2(5,24 if sign_y>0 else -24-length*ratio,4,length*ratio),Color(amber,fade))
		for i in (2 if down else 1):
			var x:=10.0+i*12
			var chevron:=PackedVector2Array([Vector2(x,-12),Vector2(x+10,0),Vector2(x,12)])
			draw_polyline(chevron,Color("351a09",fade*0.72),7,true)
			draw_polyline(chevron,Color(amber,energy),4,true)
	draw_set_transform(Vector2.ZERO)

# The spectator cut must land in full black even if the wreck exploded early.
# Match the transition playback rate used by the redeployment timer.
static func death_black_alpha(config: Dictionary, since_cut: float) -> float:
	if since_cut < 0.0:
		var duration := float(config.duration) / 1.25
		return clampf(1.0 + since_cut / duration, 0.0, 1.0) if duration > 0.0 else 0.0
	var fade_age := since_cut - float(config.get("hold", 0.0))
	if fade_age <= 0.0: return 1.0
	var fade := float(config.fade) / 1.25
	return maxf(0.0, 1.0 - fade_age / fade) if fade > 0.0 else 0.0

func _draw() -> void:
	if world == null or world.player == null or world.ended: return
	var actor = world.player
	if actor.hp > 0:
		if actor.submerged:
			for i in range(16):
				var y := size.y-fmod(world.elapsed*28+i*79,size.y+40)
				var x: float = size.x-15-(i%4)*13 if i%2 else 15+(i%4)*13
				draw_arc(Vector2(x+sin(world.elapsed+i)*4,y),2+i%3,0,TAU,12,Color(0.64,0.85,0.89,0.33),1.4,true)
		var airflow := airflow_strength(actor)
		var elapsed := clampf(world.elapsed-airflow_time,0.0,0.1)
		airflow_time = world.elapsed
		if airflow > 0 and world.environment_fx.cloud != null:
			var extent := size.length()*0.6
			airflow_offset = fmod(airflow_offset+elapsed*(30.0+actor.velocity.length()*0.45),extent*2)
			draw_set_transform(size/2,actor.velocity.angle())
			for i in range(14):
				var x := extent-fmod(airflow_offset+i*173,extent*2)
				var y := (1 if i%2 else -1)*(size.y*0.22+fmod(i*47,size.y*0.3))+sin(world.elapsed*0.6+i)*9
				draw_texture_rect(world.environment_fx.cloud,Rect2(x-90,y-12,180+(i%3)*35,24+(i%4)*5),false,Color(1,1,1,airflow*pow(sin(PI*(x+extent)/(extent*2)),2)*0.65))
			draw_set_transform(Vector2.ZERO)

		if actor.boosting:
			var strength := 0.15 + 0.15*exp(-actor.motor.boost_age*4)
			if boost_extent != size or boost_lines.is_empty(): _prepare_boost()
			for i in range(40):
				var line := boost_lines[i]
				var direction := Vector2(line.x,line.y)
				var phase := fmod(world.elapsed*1.5+i*0.61803399,1)
				var edge := line.z
				var r := edge*(0.64+phase*0.35)
				draw_line(size/2+direction*r,size/2+direction*(r+65+phase*90),Color(0.76,0.91,0.98,strength*sin(phase*PI)),2,true)
		if actor.stun_remaining>0 and not screen.deploying and not screen.spectating:
			_draw_disruption(actor.stun_remaining,actor.health.knocked_down)
		else:
			shock_previous=0.0
		if actor.abilities.active.get("type", "") == "overdrive" and not screen.deploying and screen.intro_remaining <= 0 and actor.entry_remaining <= 0:
			var age: float = actor.abilities.age
			var image := texture("ui/system-filter/%02d.png" % (int(age * 12) % 12 + 1))
			var half := image.get_height()/2.0
			var scaled_height := half*size.x/image.get_width()
			var visible_height := minf(size.y/2,scaled_height)
			var source_height := visible_height*image.get_width()/size.x
			draw_texture_rect_region(image,Rect2(0,0,size.x,visible_height),Rect2(0,0,image.get_width(),source_height))
			draw_texture_rect_region(image,Rect2(0,size.y-visible_height,size.x,visible_height),Rect2(0,image.get_height()-source_height,image.get_width(),source_height))
			var effect: Dictionary = Catalog.effects.get(actor.abilities.active.get("effect", ""),{})
			if not effect.is_empty() and age < float(effect.duration):
				var stamp := texture(effect.texture)
				var width := stamp.get_width()/float(effect.frames)
				var frame := mini(int(effect.endFrame),int(age*float(effect.fps)))
				var ratio := minf(size.x*0.47/width,size.y*0.52/stamp.get_height())
				var dimensions := Vector2(width,stamp.get_height())*ratio
				var alpha := clampf(minf(age/0.12,(float(effect.duration)-age)/0.2),0,1)
				draw_texture_rect_region(stamp,Rect2((size-dimensions)/2,dimensions),Rect2(frame*width,0,width,stamp.get_height()),Color(1,1,1,alpha))
		return
	var redeploy_alpha:float=screen.redeploy_black_alpha()
	if redeploy_alpha>0:draw_rect(Rect2(Vector2.ZERO,size),Color(0,0,0,redeploy_alpha))
	var config: Dictionary = actor.model.presentation.get("deathTransition", {})
	if config.is_empty(): return
	var since_cut: float = screen.death_elapsed - screen.death_black_time()
	var cracks: Array = config.get("crackTextures", [])
	if not cracks.is_empty() and since_cut < 0.0:
		draw_texture_rect(texture(str(cracks[actor.actor_id % cracks.size()])), Rect2(Vector2.ZERO, size), false, Color(1, 1, 1, minf(1, screen.death_elapsed / float(config.get("crackFade", 0.35)))))
	var darkness := death_black_alpha(config, since_cut)
	if darkness <= 0.0: return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, darkness))
	if since_cut < 0.0:
		var image := texture(str(config.texture))
		var width := float(image.get_width()) / int(config.frames)
		var frame := mini(int(config.frames) - 1, int(darkness * int(config.frames)))
		draw_texture_rect_region(image, Rect2(Vector2.ZERO, size), Rect2(frame * width, 0, width, image.get_height()))
