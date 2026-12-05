extends SceneTree
var failures:=0
var checks:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 checks+=1
 if not ok:failures+=1;print("FAIL: ",label)
func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room()
 var city=load("res://scripts/city_map.gd").new();root.add_child(city)
 var rng:=RandomNumberGenerator.new();rng.seed=7919
 for query in range(700):
  var point:=Vector2(rng.randf_range(-600,session.city.width+600),rng.randf_range(-600,session.city.height+600))
  var radius:=rng.randf_range(0,1300)
  if query<city.buildings.size():point=city.buildings.values()[query].wall.position;radius=0
  var expected:Array=[]
  for id in city.buildings:
   var b:Dictionary=city.buildings[id]
   if b.hp>0 and point.distance_squared_to(point.clamp(b.wall.position,b.wall.end))<=radius*radius:expected.append(id)
  var actual:Array=city.nearby_buildings(point,radius).map(func(b):return b.body.get_meta("building_id"))
  actual.sort();expected.sort();check(actual==expected,"building query %d"%query)
 var removed:=0;var micros:=0
 for id in city.buildings:
  if removed>=40:break
  if city.buildings[id].headquarters:continue
  var started:=Time.get_ticks_usec();city.apply_building_health(id,0);micros+=Time.get_ticks_usec()-started;removed+=1
  for sample in range(200):
   var cell:=Vector2i(rng.randi_range(0,city.grid.region.size.x-1),rng.randi_range(0,city.grid.region.size.y-1))
   var position:Vector2=city.grid.get_point_position(cell)
   var blocked:=false
   for b in city.buildings.values():
    if b.hp>0 and b.wall.grow(42).has_point(position):blocked=true;break
   check(city.grid.is_point_solid(cell)==blocked,"incremental navigation preserves overlap")
 check(not city.nearby_buildings(Vector2.ZERO,20000).any(func(b):return b.hp<=0),"destroyed buildings excluded")
 print("BUILDING INDEX ",checks," checks, ",failures," failures; destruction_mean_us=",micros/maxi(1,removed))
 city.queue_free();await process_frame;quit(1 if failures else 0)
