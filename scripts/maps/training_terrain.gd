extends RefCounted
const TILE=240.0
static func paint(canvas:CanvasItem,map:Dictionary,factor:float=1.0):
	canvas.draw_set_transform(Vector2.ZERO)
	var bounds=Vector2(map.width,map.height)
	canvas.draw_rect(Rect2(Vector2.ZERO,bounds*factor),Color("444c50"))
	for y in range(ceili(bounds.y/TILE)):
		for x in range(ceili(bounds.x/TILE)):
			var origin=Vector2(x,y)*TILE
			var dimensions=Vector2(minf(TILE,bounds.x-origin.x),minf(TILE,bounds.y-origin.y))
			canvas.draw_rect(Rect2((origin+Vector2.ONE)*factor,(dimensions-Vector2.ONE*2)*factor),Color("505a5e") if (x+y)%2==0 else Color("4b5559"))
	canvas.draw_line(Vector2(0,bounds.y/2)*factor,Vector2(bounds.x,bounds.y/2)*factor,Color("a69b69"),4*factor)
