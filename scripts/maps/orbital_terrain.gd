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
