extends Node2D
# Each marker has its own canvas bounds and can be culled independently.
var city
var spec:Dictionary={}
var kind:=""
var marker_id:=""
var site_key:=""
var signature:Array=[]
var redraw_count:=0
func _init()->void:
 material=preload("res://shaders/unlit_canvas.tres")

func refresh(value:Array)->void:
 if value==signature:return
 signature=value;redraw_count+=1;queue_redraw()
func _draw()->void:
 if kind=="site":
  var color:=Color("6adbb3") if signature[0] else Color("ffcf80")
  draw_arc(Vector2.ZERO,310 if site_key=="hold" else 200,0,TAU,64,color,3)
  draw_string(ThemeDB.fallback_font,Vector2(-170,-86),tr(spec.name),HORIZONTAL_ALIGNMENT_CENTER,340,26,color)
  return
 var owner:=int(spec.get("owner",-1))
 if kind=="hq":
  var hq:Dictionary=city.buildings.get(marker_id,{})
  if float(hq.get("hp",0))<=0:return
  halo(city.base_radius(spec),owner,true)
  var origin:=Vector2(-100,285*float(spec.get("battleScale",1.0)))
  if spec.has("ship"): origin.y = hq.wall.end.y - spec.y + 44.0
  draw_rect(Rect2(origin,Vector2(200,8)),Color("182630"))
  draw_rect(Rect2(origin,Vector2(200*clampf(hq.hp/hq.max_hp,0,1),8)),Color("67d6ee") if owner==0 else Color("f77878"))
  draw_string(ThemeDB.fallback_font,origin-Vector2(0,8),"%d / %d"%[hq.hp,hq.max_hp],HORIZONTAL_ALIGNMENT_LEFT,-1,18)
  return
 var team:=owner if owner>=0 else int(spec.get("capturing",-1))
 var radius:=float(spec.get("radius",180))
 halo(radius,owner,false)
 var progress:=clampf(float(spec.get("progress",0)),0,1)
 if progress>0:draw_arc(Vector2.ZERO,radius,-PI/2,-PI/2+TAU*progress,maxi(2,ceili(96*progress)),Color(team_color(team),0.85),8,true)
func team_color(team:int)->Color:
 return Color("54b8e0") if team==0 else Color("e07a69") if team==1 else Color("ddc679")
func halo(radius:float,team:int,base:bool)->void:
 var color:=team_color(team)
 draw_circle(Vector2.ZERO,radius,Color(color,0.055))
 draw_arc(Vector2.ZERO,radius,0,TAU,96,Color(color,0.12),18,true)
 draw_arc(Vector2.ZERO,radius,0,TAU,96,Color(color,0.26),8 if base else 2.5,true)
 if base:draw_arc(Vector2.ZERO,radius,0,TAU,96,Color(color,0.85),2.5,true)
