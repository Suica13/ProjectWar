extends SceneTree
var failures:=0
var checks:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 checks+=1
 if not ok:failures+=1;print("FAIL: ",label)
func length_of(path:PackedVector2Array)->float:
 var length:=0.0
 for i in range(1,path.size()):length+=path[i-1].distance_to(path[i])
 return length
func run():
 var s=root.get_node("Session");s.reset_formation();s.create_room()
 var rng:=RandomNumberGenerator.new();rng.seed=79190
 for map in s.map_catalog:
  s.select_map(map.id)
  var city=load("res://scripts/city_map.gd").new();root.add_child(city)
  var old_us:=0;var new_us:=0
  for n in range(150):
   var from:Vector2i=city.open_cell(Vector2(rng.randf_range(0,s.city.width),rng.randf_range(0,s.city.height)))
   var to:Vector2i=city.open_cell(Vector2(rng.randf_range(0,s.city.width),rng.randf_range(0,s.city.height)))
   if city.grid.is_point_solid(from) or city.grid.is_point_solid(to):continue
   city.grid.jumping_enabled=false;var start:=Time.get_ticks_usec();var original:PackedVector2Array=city.grid.get_point_path(from,to);old_us+=Time.get_ticks_usec()-start
   city.grid.jumping_enabled=true;start=Time.get_ticks_usec();var jump:PackedVector2Array=city.grid.get_point_path(from,to);new_us+=Time.get_ticks_usec()-start
   check(original.is_empty()==jump.is_empty(),"same reachability "+str(map.id))
   if jump.is_empty():continue
   check(jump[0]==city.grid.get_point_position(from) and jump[-1]==city.grid.get_point_position(to),"same endpoints")
   check(absf(length_of(original)-length_of(jump))<0.2,"same route length")
   for i in range(1,jump.size()):
    var a:Vector2i=city.cell_for(jump[i-1]);var b:Vector2i=city.cell_for(jump[i]);var diff:=b-a
    var step:=Vector2i(signi(diff.x),signi(diff.y));var previous:=a
    check(diff.x==0 or diff.y==0 or absi(diff.x)==absi(diff.y),"axis/diagonal segment")
    for k in range(maxi(absi(diff.x),absi(diff.y))):
     var next:=previous+step
     check(not city.grid.is_point_solid(next),"jump segment avoids obstacles")
     if step.x!=0 and step.y!=0:check(not city.grid.is_point_solid(previous+Vector2i(step.x,0)) and not city.grid.is_point_solid(previous+Vector2i(0,step.y)),"no diagonal corner cutting")
     previous=next
  print("NAVIGATION ",map.id," original_us=",old_us," jump_us=",new_us)
  city.queue_free();await process_frame
 print("NAVIGATION ",checks," checks, ",failures," failures");quit(1 if failures else 0)
