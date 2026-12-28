extends SceneTree
var failures := 0
var checks := 0

func _initialize():
	call_deferred("run")

func check(value: bool, label: String):
	checks += 1
	if not value: failures += 1
	print("PASS " if value else "FAIL ",label)

func run():
	var World=load("res://scripts/battle_world.gd")
	var Codec=load("res://scripts/network/battle_codec.gd")
	var session = root.get_node("Session")
	var lobby = root.get_node("LobbyClient")
	var gm = session.default_config("RGM_79")
	var gp = session.default_config("RX_78GP03D")
	var roster := [{"id":1,"team":0,"name":"Host","formation":[gm,gm,gm,gm]},
		{"id":2,"team":1,"name":"Guest","formation":[gm,gm,gm,gm]}]
	lobby.battle={"id":42,"authority":1,"members":roster,"room":{"map":"ORBITAL_FRONT_3BASE","duration":180},"capacity":2,"seed":123}
	lobby.peer_id=1
	load("res://scripts/network/online_battle.gd").configure_session()
	var host=World.new()
	root.add_child(host)
	host.set_physics_process(false)
	host.ai_enabled=false
	host.audio_enabled=false
	host.network.phase="playing"
	var a=host.actors[0]
	var b=host.actors[1]
	a.configure(gp)
	a.set_deployment_pending(false)
	b.set_deployment_pending(false)
	a.position=Vector2(9600,6400)
	b.position=a.position+Vector2(720,0)
	a.facing=0
	a.invulnerable=0
	a.entry_remaining=0
	a.fog_hidden=false
	a.silhouette=false
	var f=a.health.field
	check(f!=null and f.charge==250000 and a.field_fraction==1,"GP03D starts with a full field")
	if f==null:quit(1);return
	var incoming:Vector2=a.position+Vector2(410,0)
	check(absf(f.intercept(incoming,Vector2.LEFT,24,800)-12)<.01,"beam stops on the visible surface")
	check(not is_finite(f.intercept(incoming+Vector2(0,sqrt(a.hit_radius_squared)+10),Vector2.LEFT,500,800)),"a near miss still misses")
	check(not is_finite(f.intercept(incoming,Vector2.LEFT,24,50)),"field cannot extend a weapon's range")
	host.spatial.rebuild(host.actors)
	var rays=host.projectile_system.irradiation
	var stop:Dictionary=rays._contact(b,incoming,Vector2.LEFT,24,12,INF,800)
	check(stop.get("target")==a and absf(float(stop.get("distance",0))-12)<.01,"continuous beams use the same contact surface")
	var beam={"type":"beam","damageComponents":{"beam":10000.0}}
	var hp:float=a.hp
	f.set_charge(0)
	check(not is_finite(f.intercept(incoming,Vector2.LEFT,24,800)),"depleted field does not shorten the beam")
	check(rays._contact(b,incoming,Vector2.LEFT,24,12,INF,800).is_empty(),"continuous beams pass through the depleted field")
	a.apply_weapon_hit(beam,b.position,null)
	var base:float=hp-a.hp
	check(base>0,"empty field does not block damage")
	f.set_charge(f.capacity)
	hp=a.hp
	host.network.shot_effect_owner=2
	a.apply_weapon_hit(beam,b.position,null)
	check(absf(hp-a.hp-base*.05)<.1 and absf(f.capacity-f.charge-base*.95)<.1,"95 percent block costs exactly the absorbed damage")
	check(f.visible and f.material!=null and f.last_angle==0.0,"first shot produces a directional pulse")
	var events=host.network.events.filter(func(e):return e[0]=="effect" and e[1]=="I_Field_2")
	check(events.size()==1 and events[0][4]!=2,"confirmation also reaches the firing client")
	var packet=host.network.make_snapshot()
	var visible=load("res://scripts/network/battle_interest.gd").new().select(packet,2,false)
	var replica=Codec.unpack(Codec.pack(visible))
	check(absf(float(replica.i_fields[0])-f.charge)<.1,"peer-filtered snapshot retains other pilot's field")
	var reserve:float=f.charge
	hp=a.hp
	var pierce=beam.duplicate()
	pierce.penetrationCount=2
	a.apply_weapon_hit(pierce,b.position,null)
	check(absf(hp-a.hp-base*.50)<.1,"piercing beams lose 50 percent")
	f.set_charge(100)
	hp=a.hp
	a.apply_weapon_hit(beam,b.position,null)
	check(f.charge==0 and absf(hp-a.hp-base+100)<.1,"overkill carries through to the hull")
	a.health.step(1.0)
	check(f.charge==500,"recovery uses the imported rate")
	f.set_charge(reserve)
	a.apply_weapon_hit({"type":"shell","damage":100},b.position,null)
	a.apply_weapon_hit({"type":"melee","damageComponents":{"meleeBeam":300.0}},b.position,null)
	a.apply_weapon_hit({"type":"beam","damage":200,"trueDamage":200},b.position,null)
	check(f.charge==reserve,"shells, sabers and direct true damage bypass the field")
	var saved=host.pilots.save_state(a)
	host.pilots.restore_state(a,gp,saved)
	check(a.health.field.charge==reserve,"boarding cannot refill a damaged field")
	a.restore()
	check(a.health.field.charge==250000,"respawn resets capacity")
	a.configure(session.default_config("MA_08"))
	check(host.projectile_system.i_fields.is_empty(),"changing hull removes the interception volume")
	check(a.health.field==null and a.field_fraction<0,"other imported field specs stay disabled")
	host.queue_free()
	await process_frame
	await process_frame
	print("GP03D FIELD ",checks," checks, ",failures," failures")
	quit(failures)
