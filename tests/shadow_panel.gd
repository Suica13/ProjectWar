extends Node
const System = preload("res://scripts/components/projectile_system.gd")
const Batch = preload("res://scripts/components/beam_batch.gd")
const ROWS = [
 ["机枪弹","ZN_MMP80MG",6],["高爆机枪弹","ZN_120mmMG_AntiAir",6],
 ["实弹霰弹","EF_RX_81AS_Shotgun",8],["小型集群导弹","EF_RX_78GP02A_MRLS_S",5],
 ["喷火器","EF_RTX_440_Flamethrower",4],["加农炮弹","Common_Cannon",3],
 ["电磁炮弹","EF_Railgun_79_D_RG",3],["实弹狙击弹","EF_75mmSniperRifle",3],
 ["迫击炮弹","Common_Mortar",2],["大型导弹","EF_PublicClass_AntiShipMS",2],
 ["火箭筒弹","EF_HypeBazooka",3],["手榴弹","Common_Grenade_A",3],
 ["空袭炸弹","",0],["名称与血条","",0]]
const H=100
const W=480
class Sample extends System:
 func _ready():
  add_child(modules)
  add_child(irradiation)
  mortar_layer=Node2D.new()
  add_child(mortar_layer)
  mortar_layer.draw.connect(_draw_mortar_flight)
var view=SubViewport.new()
var sys=Sample.new()
var world=WarBattleWorld.new()
var font=SystemFont.new()
var bomb=load("res://assets/projectiles/Grenade_2.png")
var shots=[]
var out=""
@onready var root=get_tree().root
func capture():
 for i in 4:await RenderingServer.frame_post_draw
 return view.get_texture().get_image()
func run():
 out=OS.get_cmdline_user_args()[0]
 font.font_names=["Microsoft YaHei","SimHei"]
 root.content_scale_mode=Window.CONTENT_SCALE_MODE_DISABLED
 root.size=Vector2i(1000,760)
 view.render_target_update_mode=SubViewport.UPDATE_ALWAYS
 view.transparent_bg=true
 view.size=Vector2i(W,H*ROWS.size())
 root.add_child(view)
 world.city={"shadow_direction":Vector2(0.65,0.76)}
 world.render_rect=Rect2(0,0,W,H*ROWS.size())
 sys.world=world
 view.add_child(sys)
 var extras=Node2D.new()
 view.add_child(extras)
 extras.draw.connect(draw_extras.bind(extras))
 for i in 12:
  var id=ROWS[i][1]
  var w=JSON.parse_string(FileAccess.get_file_as_string("res://data/library/weapons/"+id+"/weapon.json"))
  w=Batch.prepare_shot(w)
  if i==4:
   w.projectile.frames=6
   w.projectile.scale=0.24
   w.projectile.forwardOffset=0
  var count=ROWS[i][2]
  for j in count:
   var p=System.Shot.new()
   p.weapon=w
   var angle=(j-3.5)*0.063 if i==2 else -0.07
   p.direction=Vector2.RIGHT.rotated(angle)
   var x=60+(j+0.5)*370/count
   if i==2:x=200+65*(j%3)
   p.position=Vector2(x,H*i+50+(j-3.5)*8 if i==2 else H*i+50)
   p.elevation=14
   p.speed=1600
   p.flight=1
   p.age=0.0
   p.start=p.position
   p.destination=p.position+Vector2(900,0)
   sys.active.append(p)
 var session=root.get_node("Session")
 var original=session.settings.shadows
 for state in [true,false,true]:
  session.settings.shadows=state
  shots.append(await capture())
 session.settings.shadows=original
 sys.set_process(false)
 var passed=true
 for i in ROWS.size():
  var area=Rect2i(0,i*H,W,H)
  var a=shots[0].get_region(area)
  var b=shots[1].get_region(area)
  var changed=a.get_data()!=b.get_data()
  var ok=changed==(i<12 and i not in [0,1,2,4]) and a.get_data()==shots[2].get_region(area).get_data() and b.get_used_rect().size!=Vector2i.ZERO
  passed=passed and ok
  print(i," ",ROWS[i][1]," changed=",changed," PASS=",ok)
 view.size=Vector2i(1240,H*ROWS.size()+100)
 sys.hide()
 extras.hide()
 var sheet=Node2D.new()
 view.add_child(sheet)
 var textures=[ImageTexture.create_from_image(shots[0]),ImageTexture.create_from_image(shots[1])]
 sheet.draw.connect(draw_sheet.bind(sheet,textures))
 var image=await capture()
 var err=image.save_png(out+"/shadow-reference.png")
 print("PNG ",err," CHECKS ",passed)
 for item in [world.radar,world.part_debris,world.ship_loss,world.engineering.feedback,world.engineering.sfs,world.engineering,world.pilots]:
  if item is Node and item.get_parent()==null:item.free()
 world.free()
 if "--exit" in OS.get_cmdline_user_args():
  get_tree().quit(0 if passed and err==OK else 1)
  return
 view.render_target_update_mode=SubViewport.UPDATE_DISABLED
 var scroll=ScrollContainer.new()
 root.add_child(scroll)
 scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 var pic=TextureRect.new()
 pic.texture=ImageTexture.create_from_image(image)
 pic.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
 pic.custom_minimum_size=Vector2(930,1125)
 pic.size_flags_horizontal=Control.SIZE_SHRINK_CENTER
 scroll.add_child(pic)
func draw_extras(c):
 for j in 4:
  var pt=Vector2(96+j*96,1230)
  c.draw_circle(pt+Vector2(12,31),7,Color(0,0,0,0.42))
  c.draw_line(pt-Vector2(56,0),pt,Color(0.94,0.91,0.82,0.42),3)
  c.draw_set_transform(pt,PI/2,Vector2.ONE*2)
  c.draw_texture(bomb,-bomb.get_size()/2)
  c.draw_set_transform(Vector2.ZERO)
 for j in 3:
  var pt=Vector2(60+j*128,1350)
  var ink=Color("08131c")
  var tint=Color("5ae1fc") if j<2 else Color("ff7474")
  c.draw_string_outline(font,pt,"AI-"+str(41+j),1,100,17,3,ink)
  c.draw_string(font,pt,"AI-"+str(41+j),1,100,17,tint)
  c.draw_rect(Rect2(pt+Vector2(0,6),Vector2(100,10)),ink)
  c.draw_rect(Rect2(pt+Vector2(2,8),Vector2(90-j*18,6)),tint)
func draw_sheet(c,tex):
 var ink=Color("718699")
 c.draw_string(font,Vector2(22,52),"地面弹体投影",0,250,26,ink)
 for i in 2:
  c.draw_string(font,Vector2(270+480*i,52),["开启阴影","关闭阴影"][i],1,W,26,ink)
  c.draw_texture(tex[i],Vector2(270+480*i,86))
 for i in ROWS.size():
  var y=86+i*H
  c.draw_line(Vector2(20,y),Vector2(1220,y),Color(0.5,0.6,0.7,0.24),1)
  c.draw_string(font,Vector2(22,y+47),"%02d   %s"%[i+1,ROWS[i][0]],0,250,22,ink)
  var note="始终无投影" if i in [0,1,2,4] else ("跟随阴影开关" if i<12 else ("保留独立投影 · 示意" if i==12 else "界面示意 · 保持原样"))
  if i==4:note='始终无投影 · 单帧缩放'
  c.draw_string(font,Vector2(74,y+73),note,0,200,15,ink)
