extends SceneTree
var failures := 0
var checks := 0
func _initialize(): call_deferred("run")
func check(value, title):
 checks += 1; print("PASS: " if value else "FAIL: ",title)
 if not value: failures += 1
func run():
 var session = root.get_node("Session"); var cache = root.get_node("MapCache")
 session.reset_formation(); session.create_room(); session.room.team_size=1;session.room.enemies=1
 for id in ["PVP_NY_1","PVP_RIVER_DAY","ODESSA_01"]:
  check(session.map_catalog.any(func(m):return m.id==id),"lobby map "+id)
 for spec in session.map_catalog:
  session.select_map(spec.id)
  var world = load("res://scripts/battle_world.gd").new(); root.add_child(world);world.set_physics_process(false)
  check(world.actors.size()==2 and world.city.grid.region.size.x==int(spec.width/80),spec.id+" battle grid and actors")
  # Defensive guns share the HQ prefix, but are separate destructible buildings.
  var hqs = world.city.buildings.keys().filter(func(k):return world.city.buildings[k].headquarters)
  check(hqs.size()==session.city.bases.size() and session.city.bases.all(func(b):return "hq-"+str(b.id) in hqs),spec.id+" original headquarters count without duplication")
  var front_walls = world.city.buildings.keys().filter(func(k):return k.begins_with("hq-") and "-wall-" in k)
  check(front_walls.size()==(0 if spec.environment=="space" else hqs.size()*2),spec.id+" front walls")
  check(cache.map.id==spec.id and cache.atlas.size.y==int(1920.0*float(spec.height)/float(spec.width)),spec.id+" shared map dimensions")
  var a=world.player;var b=world.actors[1]
  if str(session.city.get("waterTileMask","")).contains("1"):
   var map: Dictionary=session.city;var index: int=map.waterTileMask.find("1")
   var wet_point := Vector2((index%int(map.columns)+0.5)*float(map.tileWidth),(index/int(map.columns)+0.5)*float(map.tileHeight))
   a.position=wet_point;a.elevation=1;a.submerged=false;a.boosting=false
   check(a.UnitEnvironment.water_at(map,wet_point),"original tile water mask sampled")
   a.UnitEnvironment.step(a,0.1);check(a.elevation<1 and not a.submerged,"water entry sinks before underwater threshold")
   for i in range(120):a.UnitEnvironment.step(a,1.0/60)
   check(a.elevation-1 == -10 and a.submerged,spec.id+" shallow water at -10")
   check(world.environment_fx.splashes.size()==1,"enter water emits original splash exactly once")
   check(world.projectile_system._surface_elevation(wet_point)==-9,"shallow projectile height")
   b.submerged=false;check(not a.UnitEnvironment.silhouette(b,a) and not a.UnitEnvironment.silhouette(a,b),"shallow shore is visible from both sides")
   a.abilities.flying=true;a.UnitEnvironment.step(a,0.1)
   check(a.elevation > -9 and not a.submerged and world.environment_fx.splashes.size()==2,"flight exits water with exit splash")
   a.abilities.flying=false;a.stun_remaining=1
   for i in range(120):a.UnitEnvironment.step(a,1.0/60)
   check(a.submerged,"stagger does not freeze sinking")
   a.submerged=false;a.elevation=30;b.elevation=1
   check(not a.UnitEnvironment.silhouette(a,b),"ground viewer sees full aircraft model")
   a.stun_remaining=0;a.abilities.flying=true;a.elevation=1;a.UnitEnvironment.step(a,0.1)
   check(is_equal_approx(a.elevation,5.5),"flight ascends at original forty five units per second")
  if spec.environment=="space":
   check(world.ai.formation_choices.values().all(func(items):return items.all(func(config):return float(session.model(config).unit.stats.adaptability.get("space",0))>=90)),"space AI uses original ninety percent aptitude threshold")
   a.elevation=25;a.UnitEnvironment.step(a,1.0)
   check(a.in_space and a.elevation==25 and not a.submerged,"space preserves height and disables gravity")
  world.queue_free();await process_frame;await process_frame
 var audio=root.get_node("GameAudio");audio.set_underwater(true);audio._process(2)
 check(absf(audio.water_filter.cutoff_hz-850)<1,"underwater world audio 850 Hz low pass")
 audio.stop_battle();audio._process(2);check(audio.water_filter.cutoff_hz>21999,"menu restores dry audio")
 session.select_map("NEWCITY_01")
 print("ENVIRONMENT ",checks," checks, ",failures," failures");quit(1 if failures else 0)
