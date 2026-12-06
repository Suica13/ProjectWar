extends SubViewportContainer
signal bone_selected(name:String)
signal bone_moved(name:String, offset:Vector2)
var dragging_bone:=""
var drag_origin:=Vector2.ZERO
var drag_last:=Vector2.ZERO
var attacking:=false
var viewport:SubViewport
var visual
var zoom:=4.0
var clip:=""
var time:=0.0
var playing:=false
var show_bones:=true
var selected_bone:=""
var bone_overlay:Node2D
func _ready():
 stretch=true;size_flags_horizontal=Control.SIZE_EXPAND_FILL;size_flags_vertical=Control.SIZE_EXPAND_FILL
 viewport=SubViewport.new();viewport.world_2d=World2D.new();viewport.size=Vector2i(600,500);viewport.transparent_bg=true;add_child(viewport)
 visual=load("res://scripts/gm_visual.gd").new();visual.set_process(false)
 bone_overlay=Node2D.new();bone_overlay.z_index=1000;viewport.add_child(bone_overlay);bone_overlay.draw.connect(draw_bones)
 resized.connect(layout)
func set_model(model:Dictionary):
 if visual.get_parent()==null:
  visual.model=model;viewport.add_child(visual);visual.set_process(false)
 else:visual.model=model;visual.build_model()
 visual.local_animation_ids.clear();visual.clock=0;visual.dead=false;visual.state_clip="";visual.attack_clip=""
 visual.weapon_slot=int(model.main_slots[0]) if not model.main_slots.is_empty() else 0
 layout();pose()
func layout():
 if visual==null:return
 visual.position=size/2;visual.rotation=PI/2;visual.scale=Vector2.ONE*zoom
 bone_overlay.queue_redraw()
func _process(delta):
 if visual==null or visual.model.is_empty():return
 if playing:time+=delta
 pose()
func pose():
 if visual==null or visual.model.is_empty():return
 visual.attack_clip=clip if attacking else ""
 if not clip.is_empty():visual.current_pose=visual.pose_for(clip,time,true);visual.apply_pose()
 else:visual.update_pose(0)
 bone_overlay.queue_redraw()
func draw_bones():
 if not show_bones or visual==null or visual.model.is_empty():return
 for name in visual.model.unit.skeleton:
  var bone:Dictionary=visual.model.unit.skeleton[name];var delta:Dictionary=visual.current_pose.get(name,{})
  var point=visual.transform*Vector2(float(bone.get("y",0))+float(delta.get("y",0)),float(bone.get("x",0))+float(delta.get("x",0)))
  bone_overlay.draw_circle(point,4,Color.YELLOW if name==selected_bone else Color(0.2,0.8,1,0.8))
  if name==selected_bone:bone_overlay.draw_string(ThemeDB.fallback_font,point+Vector2(8,-8),name,HORIZONTAL_ALIGNMENT_LEFT,-1,16,Color.WHITE)
func bone_point(name:String)->Vector2:
 var data:Dictionary=visual.model.unit.skeleton[name];var delta:Dictionary=visual.current_pose.get(name,{})
 return visual.transform*Vector2(float(data.get("y",0))+float(delta.get("y",0)),float(data.get("x",0))+float(delta.get("x",0)))
func _gui_input(event):
 if visual==null or visual.model.is_empty():return
 if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
  if event.pressed and show_bones:
   var distance=14.0
   for name in visual.model.unit.skeleton:
    var candidate=bone_point(name).distance_to(event.position)
    if candidate<distance:dragging_bone=name;distance=candidate
   if not dragging_bone.is_empty():selected_bone=dragging_bone;drag_origin=event.position;drag_last=event.position;bone_selected.emit(selected_bone);accept_event()
  elif not event.pressed and not dragging_bone.is_empty():
   var delta=visual.transform.affine_inverse().basis_xform(event.position-drag_origin)
   bone_moved.emit(dragging_bone,Vector2(delta.y,delta.x));dragging_bone="";accept_event()

 if event is InputEventMouseMotion and not dragging_bone.is_empty():
  var delta=visual.transform.affine_inverse().basis_xform(event.position-drag_last);drag_last=event.position
  var b:Dictionary=visual.model.unit.skeleton[dragging_bone];b.x=float(b.get("x",0))+delta.y;b.y=float(b.get("y",0))+delta.x
  pose();accept_event()
 if event is InputEventMouseButton and event.pressed:
  if event.button_index==MOUSE_BUTTON_WHEEL_UP:zoom=minf(16,zoom*1.1);layout()
  elif event.button_index==MOUSE_BUTTON_WHEEL_DOWN:zoom=maxf(0.3,zoom/1.1);layout()

func _exit_tree():
 if visual!=null and is_instance_valid(visual) and visual.get_parent()==null:visual.free()
