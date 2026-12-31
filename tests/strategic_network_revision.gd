extends SceneTree

const Codec = preload("res://scripts/network/battle_codec.gd")
const Delta = preload("res://scripts/network/snapshot_delta.gd")
var tx = Delta.new()
var rx = Delta.new()
var host
var guest
var lobby
var sequence := 0
var failures := 0

func _initialize(): call_deferred("run")

func check(ok,label):
	print("PASS " if ok else "FAIL ",label)
	if not ok: failures+=1

func create_world(peer):
	lobby.peer_id=peer
	load("res://scripts/network/online_battle.gd").configure_session()
	var world=load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.network.set_physics_process(false)
	world.network.phase="playing"
	world.suspended=false
	world.network.owners.initialized=true
	for actor in world.actors:
		actor.set_deployment_pending(false)
		actor.entry_remaining=0
		actor.invulnerable=0
		actor.position=Vector2(1000+actor.actor_id*400,1000)
	world.spatial.rebuild(world.actors)
	return world

func send(command):
	sequence+=1
	lobby.peer_id=2
	var net=guest.network
	net.sequence=sequence
	net.compact_inputs=true
	net.command(command)
	# Closing the map clears normal movement before the next 20 Hz sample.
	if command.has("support_point"):net.command({"move":Vector2.ZERO,"fire":false})
	var packet=net.input_packet(net.pending,Rect2(0,0,1600,900))
	net.pending={}
	lobby.peer_id=1
	host.network.receive({"type":"battle_input","peer":2,"data":Codec.pack(packet)})

func replicate():
	lobby.peer_id=1
	var msg=tx.encode(host.network.make_snapshot())
	lobby.peer_id=2
	guest.network.apply_snapshot(rx.decode(Codec.unpack(Codec.pack(msg))))
	lobby.peer_id=1

func step(n):
	for i in n:
		host.elapsed+=1.0/60.0
		host.strategic.step(1.0/60.0)

func guest_hold(ticks:int, pressed:=true):
	lobby.peer_id=2
	for i in ticks:
		guest.transport.submit_command(guest.player.actor_id,{"fire":pressed})
		guest._physics_process(1.0/60)
	lobby.peer_id=1

func run():
	lobby=root.get_node("LobbyClient")
	var config=root.get_node("Session").default_config("RGM_79")
	var formation=[config,config,config,config]
	lobby.battle={"id":905,"authority":1,"members":[{"id":1,"team":0,"name":"Host","formation":formation},{"id":2,"team":1,"name":"Guest","formation":formation}],"room":{"map":"DENSE_FOREST","duration":180},"capacity":2,"seed":1}
	host=create_world(1)
	guest=create_world(2)
	var pos=guest.player.position+Vector2(96,0)
	var s=host.strategic
	var r=guest.strategic
	check(s!=null and r!=null and host.network.make_snapshot().has("strategic"),"production tactical support enabled")
	var hq=host.recall_bases(1)[0]
	var enemy=host.recall_bases(0)[0]
	var call_device={"support_kind":"device","support_point":Vector2(hq.x,hq.y)}
	send(call_device)
	check(s.devices.is_empty(),"no credit for unaffordable orders")
	host.gauge=[900,800]
	step(60)
	replicate()
	check(guest.economy.tactical_points==[10.0,12.5] and r.paid_second==1,"team income including half points replicated")
	host.economy.tactical_points=[1000.0,5000.0]
	send({"support_kind":"device","support_point":Vector2(enemy.x,enemy.y)})
	send({"support_kind":"device","support_point":pos})
	check(s.devices.is_empty() and host.economy.tactical_points[1]==5000,"no enemy HQ or arbitrary deployment")
	send(call_device)
	send(call_device)
	check(s.devices.size()==1 and s.devices[0].position.distance_to(call_device.support_point)<630 and host.economy.tactical_points[1]==3500,"one charge for repeated guest order at friendly HQ")
	if s.devices.is_empty():quit(1);return
	# Move it within reach of the pickup fixture after checking the actual HQ spawn.
	s.devices[0].position=pos
	send({"support_kind":"field","support_point":pos})
	s.deploy("field",Vector2(enemy.x,enemy.y))
	replicate()
	check(r.jammed(Vector2(enemy.x,enemy.y)) and r.previous_remaining==60 and r.cooldown(1,"field")==180 and r.cooldown(1,"device")==180,"independent teams share two live jam zones and replicated deadlines")
	check(guest.economy.tactical_points==[0.0,2500.0] and not r.deploy("bombing",pos),"only authority charges and launches support")
	check(s.devices.size()==1 and r.devices.size()==1 and r.jammed(pos) and r.remaining==60,"authority deployment and jam snapshot")
	var radar = load("res://scripts/deployment_map.gd").new()
	radar.radar=true
	radar.size=Vector2(240,240)
	root.add_child(radar)
	radar.set_process(false)
	radar._interference(guest)
	check(radar.interference.visible and radar.interference.material==null and radar.interference.blind and radar.interference.centers.size()==2,"guest jam displays both zones on standard canvas")
	var overlay = radar.interference
	for i in 30:
		guest.StrategicSync.apply(r,host.StrategicSync.snapshot(s))
		radar._interference(guest)
		if DisplayServer.get_name()!="headless":
			await process_frame
			await RenderingServer.frame_post_draw
	radar._interference(null)
	check(not overlay.visible,"interference clears on map exit")
	radar._interference(guest)
	check(radar.interference==overlay and overlay.get_child_count()==1,"guest reuses interference layer on repeated snapshots")
	radar.queue_free()
	if r.devices.is_empty():quit(1);return
	var d=r.devices[0]
	host.player.arsenal.lock_targets[0]=s.devices[0]
	replicate()
	check(guest.actors[0].arsenal.lock_targets[0]==d,"device lock survives snapshot decoding")
	var unit=host.network.actor_for(2)
	send({"interact":true})
	step(31)
	replicate()
	check(d.carrier==guest.player and unit.cargo==s.devices[0],"remote pickup and stable identity")
	guest_hold(21)
	send({"fire":true})
	step(25)
	replicate()
	check(is_equal_approx(d.shown_hold(),0.35) and is_equal_approx(s.devices[0].hold,0.35),"420ms input gap does not reset or advance confirmed hold")
	guest_hold(1,false)
	send({"fire":false})
	step(5)
	check(s.devices[0].hold==0,"explicit early release cancels remote preparation")
	guest_hold(60)
	send({"fire":true})
	step(5)
	var before_stun=d.arm_epoch
	check(s.devices[0].action=="place","completed local hold reaches placement")
	unit.stun_remaining=0.1
	step(1)
	unit.stun_remaining=0.0
	send({"fire":true})
	check(s.devices[0].action=="" and s.devices[0].arm_epoch!=before_stun,"stagger interrupts and invalidates late completion packet")
	replicate()
	check(d.shown_hold()==0 and d.action=="","stun resets local progress on authority acknowledgement")
	guest_hold(25)
	send({"fire":true})
	step(29)
	guest_hold(35)
	guest_hold(6,false)
	step(10)
	check(s.devices[0].action=="" and d.shown_hold()==1.0,"release after full charge retains request during packet loss")
	send({"fire":false})
	step(3)
	var prior_hp=unit.hp
	unit.apply_weapon_hit({"damage":1,"trueDamage":1,"category":"shell"},host.player.position,host.player)
	unit.broken_parts["rightArm"]=true
	send({"fire":false})
	step(3)
	replicate()
	check(unit.hp<prior_hp and unit.stun_remaining==0 and d.action=="place" and d.progress>0.15,"ordinary damage and duplicate commit do not restart placement")
	guest.StrategicSync.present(r,0.17)
	var progress=d.progress
	step(1)
	replicate()
	check(d.progress>=progress,"late snapshots do not rewind placement")
	step(25)
	replicate()
	check(d.carrier==null and d.fuse>4.8,"weak network completes exactly one deployment")
	unit.broken_parts.erase("rightArm")
	s.devices[0].retire()
	s.spawn(pos)
	replicate()
	d=r.devices[0]
	send({"interact":true})
	step(31)
	replicate()
	send({"fire":true})
	step(45)
	check(s.devices[0].hold==0,"missing inputs cancel hold")
	send({"drop_device":true})
	step(31)
	replicate()
	check(d.carrier==null and d.fuse<0 and guest.player.cargo==null,"remote manual drop")
	send({"interact":true})
	step(31)
	for i in 20:
		send({"fire":true})
		step(3)
	step(31)
	replicate()
	check(d.fuse>4.8 and d.operator==guest.player,"host times one second and replicates operator")
	guest.StrategicSync.present(r,6)
	check(r.devices.size()==1 and r.bursts.is_empty(),"no client explosion on lost snapshots")
	s.devices[0].hit(40000)
	replicate()
	check(r.devices.is_empty() and r.bursts.is_empty(),"destruction cancels countdown on replica")
	var bomb=s.spawn(Vector2(3000,3000))
	bomb.operator=unit
	bomb.fuse=0.05
	step(4)
	replicate()
	replicate()
	check(r.bursts.size()==1 and r.bursts[0].center==Vector2(3000,3000),"one visual per detonation across deltas")
	var target=s.spawn(unit.position+Vector2(260,0))
	replicate()
	lobby.peer_id=2
	var gun=guest.player.weapon_data(int(guest.player.model.main_slots[1])).duplicate(true)
	gun.projectile.spreadAngle=0
	guest.network.owners.shot(guest.player,guest.player.position+Vector2(75,0),Vector2.RIGHT,gun)
	for i in 60: guest.projectile_system.step(1.0/60)
	check(r.devices[0].hp==40000 and guest.network.owners.outbox.any(func(row):return row[1][0]=="hit" and row[1][3]==target.actor_id),"guest reports impact without applying damage")
	send({})
	var hp=target.hp
	send({})
	replicate()
	check(hp<40000 and target.hp==hp and r.devices[0].hp==hp,"authority applies confirmed hit exactly once")
	send({"support_kind":"bombing","support_point":host.player.position})
	replicate()
	check(r.raids.runs.size()==1 and r.raids.runs[0].owner==unit.actor_id and r.raids.runs[0].side==1,"guest raid uses team and requesting player")
	var health=guest.actors[0].hp
	guest.StrategicSync.present(r,8)
	check(guest.actors[0].hp==health,"replica never decides bomb damage")
	var previous_hp=host.player.hp
	# A run does not retire until the formation leaves the far boundary.
	# Account for the map width, ingress clock and trailing aircraft.
	var through: float = float(root.get_node("Session").city.width)+s.raids.TRAIL+300
	s.step(-float(s.raids.runs[0].time) + maxf(through/s.raids.SPEED, s.raids.release_at(1,2)+s.raids.FALL) + 0.1)
	replicate()
	check(host.player.hp<previous_hp and r.raids.runs.is_empty(),"authority applies bomb damage and retires run")
	target.position=unit.position+Vector2(70,0)
	send({"interact":true})
	step(31)
	check(unit.cargo==target,"can pick up damaged device")
	host.network.release_peer(2)
	replicate()
	check(unit.cargo==null and target.carrier==null and r.devices[0].carrier==null,"disconnect drops device before AI takes over")
	print("STRATEGIC NETWORK failures=",failures)
	quit(1 if failures else 0)
