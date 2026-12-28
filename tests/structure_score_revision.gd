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
	var key := str(serial+1)
	var origin := Vector2(1350,1600)
	var builder = world.player
	world.engineering.spawn_site(key,"mg_a",builder.team,origin,false,builder.actor_id)
	var structure = world.engineering.sites[key]
	structure.hp = structure.max_hp
	world.engineering.commission(structure)
	var saved = world.engineering.snapshot()
	world.engineering.remove_site(key)
	world.engineering.restore(saved)
	var gun = world.ground_defense.towers.back()
	check(gun.building.builder_id==builder.actor_id and gun.weapon.tower_builder==builder.actor_id,"builder survives site reconstruction")
	enemy.position=origin+Vector2.RIGHT*170
	enemy.set_deployment_pending(false)
	enemy.invulnerable=0
	enemy.entry_remaining=0
	enemy.shield_hp=0
	enemy.hp=1
	world.spatial.rebuild(world.actors)
	var before = world.stats_for(builder).duplicate()
	var start = world.economy.balance(builder.actor_id)
	var shot={"ship":gun,"origin":origin,"point":enemy.position,"dir":Vector2.RIGHT,"age":0.05}
	world.ground_defense.contact(shot,enemy.position-Vector2.RIGHT*50)
	var stats = world.stats_for(builder)
	check(enemy.hp<=0 and stats.kills==before.kills and stats.assists==before.assists+1,"turret kill gives one assist without personal damage")
	check(stats.points==before.points+enemy.model.cost and world.economy.balance(builder.actor_id)==start+enemy.model.cost,"turret assist score and budget")
	print("STRUCTURE SCORE failures=",failures)
	quit(1 if failures else 0)

