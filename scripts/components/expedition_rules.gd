extends RefCounted

const Layout = preload("res://scripts/maps/expedition.gd")
var world
var sites:Dictionary
var state := {"done":[],"hold":0.0,"carrier":-1,"timers":{},"evacuated":[],"lost":{},"active":{},"wave_at":0.0,"waves":0,"patrol_respawn":{},"rally":[],"won":false}

func _init(battle):
	world = battle
	sites = Session.city.expedition

func point(key:String) -> Vector2:
	return Vector2(sites[key].x,sites[key].y)

func entrance() -> Dictionary:
	return sites["entry%d"%int(Session.room.get("entry",0))]

func live(actor) -> bool:
	return actor.hp>0 and not actor.awaiting_deployment and not actor.actor_id in state.evacuated

func formation(actor) -> Array:
	if world.network!=null:
		var humans:Array=LobbyClient.battle.members.filter(func(m):return int(m.team)==0)
		return humans[actor.spawn_index].formation
	return Session.formation

func available(actor) -> int:
	var slots := formation(actor)
	for i in range(slots.size()):
		if slots[i].enabled and not i in state.lost.get(actor.actor_id,[]):return i
	return -1

func died(actor) -> void:
	if actor.team!=0:
		if actor.spawn_index in [8,9]:state.patrol_respawn[actor.actor_id]=world.elapsed+60
		return
	var id:int=actor.actor_id
	if not state.lost.has(id):state.lost[id]=[]
	var slot:int=state.active.get(id,0)
	if not slot in state.lost[id]:state.lost[id].append(slot)
	state.timers.erase(id)
	if state.carrier==id:state.carrier=-1

func choices() -> Array:
	var result := []
	for actor in world.actors:
		if actor.team==0 and live(actor) and (world.network==null or actor.owner_peer>0):
			result.append({"id":"ally%d"%actor.actor_id,"name":actor.network_name if actor.network_name!="" else "小队成员","x":actor.position.x,"y":actor.position.y})
	for key in state.done:result.append(sites[key])
	if result.is_empty():result.append(entrance())
	return result

func near(actor,key:String,radius:float=200) -> bool:
	return actor.position.distance_squared_to(point(key))<=radius*radius

func interact(actor) -> void:
	if not live(actor) or actor.team!=0:return
	if not "cargo" in state.done:
		if state.carrier==actor.actor_id and near(actor,"delivery"):
			state.done.append("cargo");state.carrier=-1
		elif state.carrier==-1 and near(actor,"cargo"):state.carrier=actor.actor_id
	if state.done.size()==4 and near(actor,"exit") and not state.timers.has(actor.actor_id):
		state.timers[actor.actor_id]=5.0

func step(delta:float) -> void:
	for id in state.patrol_respawn.keys():
		if world.elapsed<float(state.patrol_respawn[id]):continue
		var patrol=world.actors[id]
		patrol.configure(patrol.config);patrol.position=enemy_home(patrol.spawn_index)
		patrol.reset_physics_interpolation();state.patrol_respawn.erase(id)
	var players:Array=world.actors.filter(func(a):return a.team==0 and (world.network==null or a.owner_peer>0))
	var survivors:Array=players.filter(live)
	if not "hold" in state.done:
		var defended:bool=survivors.any(func(a):return near(a,"hold",310))
		var contested:bool=world.actors.any(func(a):return a.team==1 and live(a) and near(a,"hold",310))
		if defended and not contested:state.hold=minf(30.0,state.hold+delta)
		elif not defended:state.hold=0.0
		if state.hold>=30:state.done.append("hold")
	if not "elite" in state.done and not world.actors.any(func(a):return a.team==1 and a.spawn_index<3 and a.hp>0):state.done.append("elite")
	if not "base" in state.done and not world.city.base_alive(sites.base):state.done.append("base")
	for a in survivors:
		if not state.timers.has(a.actor_id):continue
		if not near(a,"exit"):state.timers.erase(a.actor_id);continue
		state.timers[a.actor_id]-=delta
		if state.timers[a.actor_id]<=0:
			state.evacuated.append(a.actor_id);state.timers.erase(a.actor_id)
			a.set_deployment_pending(true)
	var remaining:Array=players.filter(func(a):return not a.actor_id in state.evacuated and (live(a) or available(a)>=0))
	if remaining.is_empty():
		state.won=not players.is_empty() and players.all(func(a):return a.actor_id in state.evacuated)
		world.finish_match()
	elif survivors.is_empty() and state.done.is_empty() and not players.any(func(a):return a.emergency_return_ready):
		# Remember the entire wiped squad before the first replacement lands.
		for a in remaining:
			if not a.actor_id in state.rally:state.rally.append(a.actor_id)
	for a in remaining:
		if not a.actor_id in state.rally or world.network==null or a.owner_peer<=0:continue
		var slot:=available(a)
		if slot>=0:
			world.network.spawn(a,{"slot":slot,"base":0,"spawn_id":entrance().id})
			state.rally.erase(a.actor_id)

func enemy_home(index:int) -> Vector2:
	var key:String="elite" if index<3 else ("base" if index<6 else ("hold" if index<8 else "delivery"))
	return point(key)+Vector2.from_angle(index*2.4)*350

func objective(actor,target) -> Dictionary:
	var i:int=actor.spawn_index
	var goal:=enemy_home(i)
	if i>=8 and i<10:
		var route:Array=Session.city.patrol_route
		var leg:int=actor.get_meta("patrol_leg",0)
		goal=point(route[leg])+Vector2(0,100*(i-8))
		if actor.position.distance_to(goal)<160:actor.set_meta("patrol_leg",(leg+1)%4)
		if target!=null and world.elapsed>=state.wave_at:
			state.wave_at=world.elapsed+45
			state.waves+=1
			for reserve in world.actors:
				if reserve.team!=1 or reserve.spawn_index<10:continue
				if state.waves>1 and live(reserve):continue
				reserve.configure(reserve.config)
				reserve.position=Vector2(100 if state.waves%2 else Session.city.width-100,clampf(target.position.y+reserve.spawn_index*16,180,Session.city.height-180))
				reserve.set_deployment_pending(false);reserve.reset_physics_interpolation()
	elif i>=10:
		var best:=INF
		for a in world.actors:
			if a.team!=0 or not live(a):continue
			var d:float=a.position.distance_squared_to(actor.position)
			if d<best:best=d;goal=a.position
	return {"position":goal,"hq":false}

func hint(actor) -> String:
	if actor.actor_id in state.evacuated:return "已撤离 · 等待小队"
	if state.timers.has(actor.actor_id):return "留在撤离区  %.1f 秒"%state.timers[actor.actor_id]
	if state.done.size()==4:return "撤离区已开放 · 前往「撤」，按 F 等待 5 秒"
	if state.waves>0 and world.elapsed<state.wave_at-40:return "巡逻队已呼叫援军 · 注意战区边缘"
	if state.carrier==actor.actor_id:return "携带物资 · 前往 3B 按 F 提交"
	if state.carrier==-1 and not "cargo" in state.done and near(actor,"cargo"):return "按 F 拾取重要物资"
	if not "hold" in state.done and near(actor,"hold",360):return "守住据点  %d / 30 秒"%int(state.hold)
	if near(actor,"supply",400):return "米迪亚补给点 · 原地停留补给"
	return "打开战术地图查看剩余目标"
