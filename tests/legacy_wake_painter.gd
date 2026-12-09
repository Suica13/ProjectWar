extends Node2D
# Previous CPU drawing retained only for an identical-particle performance comparison.
var fx
func _draw()->void:
 for p in fx.wakes:
  var t: float = (fx.clock-float(p.birth))/0.8
  var size := 20*(1+t*1.8)
  var center: Vector2 = p.p-Vector2.from_angle(p.angle)*(fx.clock-float(p.birth))*18
  if p.wet:
   center.y -= (fx.clock-float(p.birth))*11
   for i in range(3):
    var theta: float = fx.clock*19+i*2.1+t*3
    water_stamp(center+Vector2.from_angle(theta)*(4+i*3+t*9),1.5+i*0.65+t,0,0,Color(0.62,0.8,0.83,pow(1-t,1.5)*0.4))
   water_stamp(center,size*0.4,p.angle,1,Color(0.62,0.8,0.83,(1-t)*0.18))
  elif p.water:
   water_stamp(center,size*0.65,p.angle+PI*0.55,2,Color(0.77,0.93,0.96,pow(1-t,1.25)*0.55))
   for i in range(3): water_stamp(center+Vector2.from_angle(p.angle+PI*0.65+i*PI*0.35)*size*(0.6+t*0.5),1.4*(1-t)+0.4,0,0,Color(0.89,0.97,1,(1-t)*0.5))
  else:
   draw_set_transform(Vector2.ZERO)
   draw_texture_rect(fx.dust,Rect2(center-Vector2.ONE*size,Vector2.ONE*size*2),false,Color(1,1,1,1-t))
 draw_set_transform(Vector2.ZERO)
func water_stamp(center: Vector2,radius: float,angle: float,cell: int,color: Color) -> void:
 draw_set_transform(center,angle)
 var extent := radius/0.8
 draw_texture_rect_region(fx.water_marks,Rect2(-extent,-extent,extent*2,extent*2),Rect2(cell*64,0,64,64),color)
