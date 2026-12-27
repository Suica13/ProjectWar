extends SceneTree

const Plans = preload("res://scripts/maps/field_structures.gd")
const Events = preload("res://scripts/network/battle_events.gd")
const CHIP := {"damageComponents":{"shell":200}}
const LETHAL := {"damageComponents":{"shell":500000}}
var failures := 0
var world

func _initialize(): call_deferred("run")

func check(ok:bool, title:String):
	if not ok:
		failures += 1
		print("FAIL ",title)

func defeat(b:Dictionary, killer, helper, amount:int):
	var first:float = world.stats_for(killer).points
	var second:float = world.stats_for(helper).points
	var prior:float = world.economy.balance(killer.actor_id)
	world.city.damage_building(b.body,CHIP,helper)
	world.city.damage_building(b.body,CHIP,helper)
	world.city.damage_building(b.body,CHIP,killer)
	check(world.stats_for(killer).points==first and world.stats_for(helper).points==second,"no partial rewards")
	world.city.damage_building(b.body,LETHAL,killer)
	world.city.damage_building(b.body,LETHAL,killer)
	check(b.hp==0 and world.stats_for(killer).points-first==amount*2,"destroy reward "+str(amount))
	check(world.stats_for(helper).points-second==amount,"single assist "+str(amount))
	check(world.economy.balance(killer.actor_id)-prior==amount*2,"budget "+str(amount))

func run():
	var s=root.get_node("Session")
	s.reset_formation()
	s.create_room()
	s.room.team_size=2
	s.room.enemies=1
	s.select_map("DENSE_FOREST")
	world=load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	var killer = world.player
	var helper = world.actors[1]
	var enemy = world.actors[2]
	var initial:Array=world.gauge.duplicate()
	var tower = world.ground_defense.towers[4].building
	var id = tower.body.get_meta("building_id")
	var hq = world.city.buildings[tower.parent_hq]
	var hq_before:float=hq.hp
	defeat(tower,killer,helper,300)
	world.city.apply_building_health(id,1000)
	defeat(tower,killer,helper,0)
	world.city.apply_building_health(id,80000)
	defeat(tower,killer,helper,300)
	check(hq.hp==hq_before and world.hq_contributions.is_empty(),"mount independent of fortress")
	var prices := {"wall1h":50,"wall1v":50,"radar":100,"mg_a":200,"aa_a":200,"depot":500}
	var serial:=900004000
	for kind in prices:
		var key := str(serial)
		serial+=1
		world.engineering.spawn_site(key,kind,enemy.team,Vector2(2400+serial%100*200,1800))
		var b:Dictionary = world.engineering.sites[key]
		b.hp = b.max_hp
		world.engineering.commission(b)
		check(Plans.combat_cost(kind)==prices[kind],"combat COST "+kind)
		defeat(b,killer,helper,prices[kind])
	check(Plans.cost("wall1v")==100 and Plans.cost("depot")==600,"build prices independent of combat COST")
	var incomplete:=str(serial)
	world.engineering.spawn_site(incomplete,"depot",enemy.team,Vector2(2600,2300))
	var points:float=world.stats_for(killer).points
	world.city.damage_building(world.engineering.sites[incomplete].body,LETHAL,killer)
	var own_wall = world.city.buildings[tower.parent_hq+"-wall-top"]
	world.city.damage_building(own_wall.body,CHIP,killer)
	world.city.damage_building(own_wall.body,LETHAL,enemy)
	check(world.stats_for(enemy).points==0 and world.stats_for(killer).points==points,"no friendly or unfinished structure rewards")
	check(world.gauge==initial and world.kills==0 and world.stats_for(killer).kills==0,"no unit kills or gauge changes")
	world.city.apply_building_health(tower.parent_hq,0)
	check(world.stats_for(killer).points==points,"parent collapse does not award bounty")
	for key in ["structureScore","structureAssistScore"]:
		check(Events.critical(["event",0,key,{}]),"reliable event "+key)
	print("STRUCTURE SCORE failures=",failures)
	quit(1 if failures else 0)

