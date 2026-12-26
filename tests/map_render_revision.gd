extends SceneTree
func _initialize(): call_deferred("run")
func run():
 root.size = Vector2i(800, 500)
 var cache = root.get_node("MapCache")
 var view = load("res://scripts/deployment_map.gd").new()
 view.size = Vector2(800, 500)
 root.add_child(view)
 var failures = 0
 # Exercise previews without a battle scene retaining the same textures.
 for id in ["NEWCITY_01", "HK_XMAS", "HK_NEWYEAR", "DENSE_FOREST", "PVP_NY_1", "DOANS_ISLAND", "ORBITAL_FRONT_3BASE", "NEWCITY_01"]:
  root.get_node("Session").select_map(id)
  cache.refresh()
  for i in range(12): await process_frame
  await RenderingServer.frame_post_draw
  var image = cache.texture().get_image()
  image.save_png("res://artifacts/verification/map-cache-" + id + ".png")
  root.get_texture().get_image().save_png("res://artifacts/verification/map-display-" + id + ".png")
  var white = 0
  var count = 0
  for y in range(0,image.get_height(),20):
   for x in range(0,image.get_width(),20):
    var c = image.get_pixel(x,y)
    if c.r > 0.95 and c.g > 0.95 and c.b > 0.95: white += 1
    count += 1
  var valid = count > 0 and white < count / 2 and not cache.source_textures.is_empty()
  if not valid: failures += 1
  print("MAP ",id," white pixels: ",white," / ",count," PASS=" ,valid)
 print("MAP RENDER failures=",failures)
 quit(1 if failures else 0)
