extends SceneTree
# Real lobby sockets, with only the battle frame and elapsed grace period seeded.
const CLIENT_PATH := "res://scripts/network/lobby_client.gd"
var failures := 0
var server
var endpoint := ""
var rid := 0
var pilot := 0
var match_id := 0

func _initialize():
	call_deferred("run")

func check(ok:bool, label:String) -> bool:
	print("PASS: " if ok else "FAIL: ",label)
	if not ok: failures+=1
	return ok

func wait_for(predicate:Callable, label:String) -> bool:
	var deadline := Time.get_ticks_msec()+5000
	while not predicate.call() and Time.get_ticks_msec()<deadline: await process_frame
	return check(predicate.call(),label)

func take_back(guest) -> bool:
	guest.connect_server(endpoint,"Rejoin")
	if not await wait_for(func():return guest.state=="connected" and not guest.rooms.is_empty(),"reconnected to room browser"): return false
	var summary: Dictionary=guest.rooms[0]
	if not check(guest.peer_id==pilot and summary.get("returning",false) and not summary.has("played") and summary.teams.is_empty(),"own seat offered even inside final two minutes"):return false
	guest.join_room(rid, match_id)
	if not await wait_for(func():return guest.battle.get("returning",false),"return preview arrived"):return false
	guest.confirm_loaded()
	if not await wait_for(func():return guest.battle.get("released",false),"host committed returning seat"):return false
	var room:Dictionary=server.rooms[rid]
	return check(room.members.size()==2 and room.battle.members[1].id==pilot and room.battle.departed.is_empty() and not server.relief.holds_seat(pilot),"original slot restored without duplicate")

func exercise(host,guest):
	host.connect_server(endpoint,"Host")
	guest.connect_server(endpoint,"Rejoin")
	if not await wait_for(func():return host.state=="connected" and guest.state=="connected","connected"):return
	pilot=guest.peer_id
	host.create_room("Resume Test",18)
	if not await wait_for(func():return not host.room.is_empty(),"room created"):return
	rid=int(host.room.id)
	host.send({"type":"configure","settings":{"faction":false}})
	if not await wait_for(func():return not host.room.settings.faction,"shared test formation allowed"):return
	guest.join_room(rid)
	if not await wait_for(func():return not guest.room.is_empty(),"joined"):return
	guest.set_ready(true)
	if not await wait_for(func():return host.room.members.size()==2 and host.room.members[1].ready,"ready"):return
	host.start_battle()
	if not await wait_for(func():return not guest.battle.is_empty() and not host.battle.is_empty(),"battle loaded"):return
	match_id=int(host.battle.id)
	host.confirm_loaded()
	guest.confirm_loaded()
	if not await wait_for(func():return guest.battle.get("released",false),"initial deployment"):return
	server.battles.stream(rid).latest={"time":5,"remaining":60,"phase":"playing","gauge":[4000,4000],"actors":[]}
	guest.wire.close()
	if not await wait_for(func():return guest.state=="reconnecting","brief interruption"):return
	if not await wait_for(func():return guest.state=="connected" and guest.battle.get("id")==match_id and server.rooms[rid].battle.departed.is_empty(),"live world automatically resumes"):return
	guest.wire.close()
	if not await wait_for(func():return guest.state=="reconnecting" and server.clients[pilot].get("detached",false),"app suspended"):return
	server.clients[pilot].seen-=server.RECONNECT_GRACE_MS+50
	if not await wait_for(func():return guest.state=="connected" and guest.room.is_empty() and guest.battle.is_empty() and guest.rooms.size()==1 and guest.rooms[0].get("returning",false),"resume after server timeout closes stale world and offers the seat"):return
	guest.join_room(rid,match_id)
	if not await wait_for(func():return guest.battle.get("returning",false),"suspended client rejoins"):return
	guest.confirm_loaded()
	if not await wait_for(func():return guest.battle.get("released",false),"suspended seat restored"):return
	guest.wire.close()
	if not await wait_for(func():return guest.state=="reconnecting" and server.clients[pilot].get("detached",false),"lost socket during match"):return
	guest.disconnect_server()
	server.clients[pilot].seen-=server.RECONNECT_GRACE_MS+50
	if not await wait_for(func():return server.relief.holds_seat(pilot),"expired grace leaves a reserved AI"):return
	if not await take_back(guest):return
	guest.wire.close()
	if not await wait_for(func():return guest.state=="reconnecting" and server.clients[pilot].get("detached",false),"restart while reconnecting"):return
	guest.disconnect_server()
	var fresh=load(CLIENT_PATH).new()
	root.add_child(fresh)
	if await take_back(fresh):
		fresh.disconnect_server()
		if await wait_for(func():return server.relief.holds_seat(pilot),"regular exit leaves seat"):
			await take_back(fresh)
	fresh.disconnect_server()
	fresh.queue_free()

func run():
	var session=root.get_node("Session")
	session.save_path="user://rejoin_test.json"
	session.reset_formation()
	server=load("res://server/lobby_server.gd").new()
	server.port=0
	root.add_child(server)
	if not check(server.listen()==OK,"listen"):quit(1);return
	endpoint="127.0.0.1:"+str(server.listener.get_local_port())
	var host=root.get_node("LobbyClient")
	var guest=load(CLIENT_PATH).new()
	root.add_child(guest)
	await exercise(host,guest)
	guest.disconnect_server()
	host.disconnect_server()
	guest.queue_free()
	server.queue_free()
	await process_frame
	print("BATTLE REJOIN failures=",failures)
	quit(failures)
