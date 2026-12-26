extends SceneTree
var failures:=0
var checks:=0
var w
var a
func _initialize(): call_deferred("run")
func check(ok:bool,label:String):
 checks+=1
 print("PASS " if ok else "FAIL ",label)
 if not ok: failures+=1

func place(id:String,kind:String,offset:Vector2,friendly:=false):
 w.engineering.spawn_site(id,kind,a.team if friendly else 1-a.team,a.position+offset)
 var b:Dictionary=w.engineering.sites[id]
 b.hp=b.max_hp
 w.engineering.commission(b)
 return b

func engage(state:Dictionary,target:Vector2)->Dictionary:
 var plan:Dictionary=w.ai.Combat.plan(w.ai,a,state,null,target,false,1)
 w.ai.StructureCombat.engage(w.ai,a,state,plan,target,false)
 return plan

func run():
 var session=root.get_node("Session")
 session.reset_formation()
 session.create_room()
 session.room.team_size=1
 session.room.enemies=1
 session.select_map("DENSE_FOREST")
 w=load("res://scripts/battle_world.gd").new()
 root.add_child(w)
 w.set_physics_process(false)
 w.suspended=false
 w.ai_enabled=false
 w.elapsed=10
 a=w.actors[1]
 w.player.set_deployment_pending(true)
 a.configure(session.default_config("RGM_79"))
 a.set_deployment_pending(false)
 a.entry_remaining=0
 a.invulnerable=0
 a.position=Vector2(2900,2100)
 a.facing=0
 a.velocity=Vector2.ZERO
 a.arsenal.switch_remaining=0
 for building in w.city.buildings.values():
  if not building.headquarters and not building.has("parent_hq"):building.body.collision_layer=0
 w.spatial.rebuild(w.actors)
 var friend=place("910000001","mg_a",Vector2(0,300),true)
 var wall=place("910000002","wall1v",Vector2(250,0))
 var gun=place("910000003","mg_a",Vector2(0,-360))
 var state:Dictionary={}
 var goal:Vector2=a.position+Vector2(700,0)
 await physics_frame
 var plan:=engage(state,goal)
 check(plan.clear and state.get("structure_id")=="910000003" and plan.aim.y<0,"exposed gun ahead of blocking wall")
 w.city.apply_building_health("910000003",0)
 plan=engage(state,goal)
 check(plan.clear and state.get("structure_id")=="910000002" and (plan.fire or plan.secondary),"destroyed gun drops lock and breach opens fire")
 check(plan.target.x<=wall.wall.position.x+1,"aim at near face")
 plan=engage({},a.position+Vector2.LEFT*800)
 check(not plan.clear,"off-route wall and allied gun ignored")
 w.ai.StructureCombat.engage(w.ai,a,{},plan,a.position+Vector2.UP*800,false,{},Vector2.RIGHT)
 check(plan.clear and plan.target.x<=wall.wall.position.x+1,"wall blocking next waypoint engaged")
 w.player.set_deployment_pending(false)
 w.player.entry_remaining=0
 w.player.position=goal
 plan=w.ai.Combat.plan(w.ai,a,{"fire_after":0},w.player,goal,false,1)
 check(plan.get("structure",false) and plan.target.x<goal.x,"screening wall targeted instead of firing through it")
 w.player.set_deployment_pending(true)
 w.engineering.remove_site("910000003")
 w.engineering.remove_site("910000002")
 await physics_frame
 plan=engage(state,goal)
 check(not plan.clear and not state.has("structure_id"),"removed site safe")
 for kind in ["radar","depot","aa_a","mg_a"]:
  var site=place("910000004",kind,Vector2(380,0))
  await physics_frame
  plan=engage({},a.position+Vector2.LEFT*600)
  check(plan.clear and (plan.fire or plan.secondary),kind+" acquired without enemy unit")
  w.engineering.remove_site("910000004")
  await physics_frame
 var depot=place("910000005","depot",Vector2(340,0))
 await physics_frame
 w.ai.memory.clear()
 w.ai.think(a)
 var cmd:Dictionary=w.commands[a.actor_id]
 check((cmd.fire or cmd.secondary) and cmd.target.x<=depot.wall.position.x+1 and cmd.target.y==a.position.y,"AI command aims at independent depot")
 for tick in 150:
  w.ai.think(a)
  w._physics_process(1.0/60)
 check(depot.hp<depot.max_hp,"simulated rounds damage depot")
 var friendly_wall=place("910000006","wall1v",Vector2(160,0),true)
 await physics_frame
 plan=engage({},a.position+Vector2(800,0))
 check(not plan.clear,"no direct fire on friendly wall or hidden depot")
 w.engineering.remove_site("910000006")
 w.engineering.remove_site("910000005")
 var tower:Dictionary=w.city.tower_sites[0]
 var spot:=Vector2(tower.x,tower.y)
 a.position=spot-Vector2(0,320)
 a.facing=PI/2
 a.velocity=Vector2.ZERO
 await physics_frame
 state={}
 plan=engage(state,a.position+Vector2.LEFT*300)
 check(plan.clear and state.get("structure_id")==tower.id,"hostile HQ mount is a distinct target")
 print("AI STRUCTURES ",checks," checks, ",failures," failures")
 w.queue_free()
 await process_frame
 quit(failures)
