from pathlib import Path
Path('shaders').mkdir(exist_ok=True)
Path('shaders/underwater.gdshader').write_text('''shader_type canvas_item;
uniform float wet = 0.0;
void fragment(){
 vec2 uv=UV;
 uv.x+=sin(floor(UV.y/ (TEXTURE_PIXEL_SIZE.y*12.0))*TEXTURE_PIXEL_SIZE.y*12.0*38.0+TIME*1.8)*TEXTURE_PIXEL_SIZE.x*1.5*wet;
 vec4 scene=texture(TEXTURE,uv);
 scene.rgb=mix(scene.rgb,vec3(0.0745,0.3294,0.4118),0.1255*wet);
 float edge=smoothstep(0.28,0.7,length(UV-vec2(0.5)));
 scene.rgb=mix(scene.rgb,vec3(0.035,0.216,0.263),edge*0.53*wet);
 COLOR=scene;
}
''','utf-8')
p=Path('scripts/battle_screen.gd');s=p.read_text('utf-8-sig').replace('var zoom_level := 0.5','var zoom_level := 0.5\nvar altitude_zoom := 1.0\nvar water_material: ShaderMaterial');s=s.replace('\tGameAudio.attach_world(world)','\tGameAudio.attach_world(world)\n\twater_material = ShaderMaterial.new(); water_material.shader = preload("res://shaders/underwater.gdshader"); $WorldView.material = water_material');s=s.replace('func _process(delta: float) -> void:', '''func _process(delta: float) -> void:
	water_material.set_shader_parameter("wet",1.0 if world.player.submerged else 0.0)
	GameAudio.set_underwater(world.player.submerged)
	var target_zoom := 1.0/clampf(1+(world.player.elevation-1)*0.008,0.85,1.65)
	altitude_zoom = lerpf(altitude_zoom,target_zoom,1-exp(-minf(delta,0.1)/0.25))
	world.camera.zoom = Vector2.ONE*zoom_level*altitude_zoom/view_shrink
	world.player.visual.scale = Vector2.ONE*2.6/altitude_zoom
''');p.write_text(s,'utf-8')
p=Path('scripts/core/game_audio.gd');s=p.read_text('utf-8-sig').replace('var audio_view:', 'var underwater := false\nvar water_filter := AudioEffectLowPassFilter.new()\nvar audio_view:');s=s.replace('\tmusic_player = AudioStreamPlayer.new()', '''	AudioServer.add_bus(); var environment_bus := AudioServer.bus_count-1
	AudioServer.set_bus_name(environment_bus,"Environment")
	water_filter.cutoff_hz = 22000; water_filter.resonance = 0.6
	AudioServer.add_bus_effect(environment_bus,water_filter)
	for name in ["Sfx","Footsteps","Propulsion"]: AudioServer.set_bus_send(AudioServer.get_bus_index(name),"Environment")
	music_player = AudioStreamPlayer.new()''').replace('func stop_battle() -> void:','func stop_battle() -> void:\n\tset_underwater(false)');s+='''
func set_underwater(wet: bool) -> void:
 underwater = wet
func _process(delta: float) -> void:
 water_filter.cutoff_hz = lerpf(water_filter.cutoff_hz,850.0 if underwater else 22000.0,1-exp(-delta/0.12))
''';p.write_text(s,'utf-8')
p=Path('scripts/battle_world.gd');s=p.read_text('utf-8-sig').replace('var propulsion_fx','var environment_fx\nvar propulsion_fx',1);s=s.replace('\tMapCache.world = self;', '\tenvironment_fx = load("res://scripts/components/environment_effects.gd").new(); environment_fx.world = self; add_child(environment_fx)\n\tMapCache.world = self;');s=s.replace('\tpropulsion_fx.step(delta)','''	propulsion_fx.step(delta)
	environment_fx.step(delta)
	for actor in actors:
		actor.silhouette = actor.Environment.silhouette(actor,player)
		actor.visual.modulate = Color.BLACK if actor.silhouette else Color.WHITE''');s=s.replace('\tcombat_event.emit(actor, event, details)','''	combat_event.emit(actor, event, details)
	if event == "waterTransition" and environment_fx != null:
		environment_fx.splash(actor.position)
		GameAudio.play_at({"file":"res://assets/effects/water/EnterWater_1.ogg","volume":0.25},actor.position,player.position)
	if event == "landing" and (actor.over_water or actor.in_space): return''');s=s.replace('str(actor.model.unit.get("presentation", {}).get("deathEffect", "Explosion_Ground_1"))','("Explosion_Space_1" if actor.in_space else ("Explosion_Water_1" if actor.submerged else str(actor.model.unit.get("presentation", {}).get("deathEffect", "Explosion_Ground_1"))))');s=s.replace('if effects_by_event.has(event):','if effects_by_event.has(event) and not (event == "boostStart" and (actor.over_water or actor.in_space)):');p.write_text(s,'utf-8')
p=Path('scripts/components/unit_motor.gd');s=p.read_text('utf-8-sig').replace('\tif rate > 0 and not actor.abilities.active.is_empty():','\tif rate > 0 and actor.in_space: rate *= 0.75\n\tif rate > 0 and not actor.abilities.active.is_empty():');p.write_text(s,'utf-8')
p=Path('scripts/components/propulsion_effects.gd');s=p.read_text('utf-8-sig').replace('if not actor.presentation_active or','if actor.over_water or actor.in_space: return\n if not actor.presentation_active or',1).replace('(actor.boosting or actor.abilities.flying or','((actor.in_space and actor.velocity.length_squared() > 1) or actor.boosting or actor.abilities.flying or').replace('"life":1.0,','"life":0.625 if actor.in_space and not actor.boosting else 1.0,"wet":actor.submerged,"space":actor.in_space,').replace('var fade: float = pow(1-p.age/p.life,2)','var fade: float = pow(1-p.age/p.life,2)*(0.64 if p.wet else 1.0)*(0.65 if p.space else 1.0)');p.write_text(s,'utf-8')
