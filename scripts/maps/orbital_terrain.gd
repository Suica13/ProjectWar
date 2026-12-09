extends RefCounted
# Same seeded stars as paintPvpTerrain; commands are cached by CanvasItem.
static func paint(canvas: CanvasItem, map: Dictionary, factor: float = 1.0):
 canvas.draw_rect(Rect2(Vector2.ZERO, Vector2(map.width,map.height)*factor),Color("080e19"))
 var seed_value: int = 8123
 var count := roundi(1400.0*float(map.width)*float(map.height)/(6400.0*4200.0))
 for i in range(count):
  seed_value = (seed_value*1664525+1013904223)&0xffffffff
  var x := float(seed_value)/4294967296.0*float(map.width)
  seed_value = (seed_value*1664525+1013904223)&0xffffffff
  var y := float(seed_value)/4294967296.0*float(map.height)
  seed_value = (seed_value*1664525+1013904223)&0xffffffff
  var radius := float(seed_value)/4294967296.0*2+1
  canvas.draw_rect(Rect2(Vector2(x,y)*factor,Vector2.ONE*radius*2*factor),Color("526274") if i%9 else Color("9daeb9"))

const CHUNK_SIZE := 1024.0
static func build_chunks(parent:Node2D,map:Dictionary)->void:
 var background:=Node2D.new();background.name="SpaceBackground";background.z_index=-2
 parent.add_child(background)
 background.draw.connect(func():background.draw_rect(Rect2(Vector2.ZERO,Vector2(map.width,map.height)),Color("080e19")))
 var groups:Dictionary={}
 var seed_value:int=8123
 var count:=roundi(1400.0*float(map.width)*float(map.height)/(6400.0*4200.0))
 for i in range(count):
  seed_value=(seed_value*1664525+1013904223)&0xffffffff
  var x:=float(seed_value)/4294967296.0*float(map.width)
  seed_value=(seed_value*1664525+1013904223)&0xffffffff
  var y:=float(seed_value)/4294967296.0*float(map.height)
  seed_value=(seed_value*1664525+1013904223)&0xffffffff
  var radius:=float(seed_value)/4294967296.0*2+1
  var key:=Vector2i(floori(x/CHUNK_SIZE),floori(y/CHUNK_SIZE))
  if not groups.has(key):groups[key]=[]
  groups[key].append({"point":Vector2(x,y)-Vector2(key)*CHUNK_SIZE,"size":radius*2,"bright":i%9==0})
 for key in groups:
  var chunk:=Node2D.new();chunk.name="StarChunk_%d_%d"%[key.x,key.y];chunk.z_index=-1;chunk.position=Vector2(key)*CHUNK_SIZE
  parent.add_child(chunk)
  chunk.draw.connect(paint_chunk.bind(chunk,groups[key]))
  chunk.queue_redraw()
static func paint_chunk(canvas:Node2D,stars:Array)->void:
 for star in stars:canvas.draw_rect(Rect2(star.point,Vector2.ONE*star.size),Color("9daeb9") if star.bright else Color("526274"))
