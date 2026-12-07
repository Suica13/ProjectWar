extends Control
const SessionData=preload("res://scripts/developer/developer_session.gd")
const Stats=preload("res://scripts/ui/unit_statistics.gd")
const Atlas=preload("res://scripts/rendering/unit_texture_atlas.gd")
const PERFORMANCE=[
 ["耐久",["stats","hp"],30000,1], ["基础 COST",["stats","cost"],0,1],
 ["DP 上限",["duel","dpMax"],1000,1], ["步行速度",["mobility","moveSpeed"],0.75,240],
 ["推进速度",["mobility","boostSpeed"],1.25,240], ["步行转向",["mobility","moveRotateSpeed"],90,1],
 ["推进转向",["mobility","boostRotateSpeed"],90,1], ["推进器容量",["boostCapacity"],100,1],
 ["推进消耗 / 秒",["duel","boostFuelUsePerSecond"],10,1], ["推进恢复 / 秒",["duel","boostRecoverSpeed"],25,1],
 ["过热恢复 / 秒",["duel","boostOverHeatRecoverSpeed"],35,1]]
var session
var page=0
var comparison="RX_78_2"
var slot_kind="default_main"
var slot_index=0
var weapon_id=""
var skill_index=0
var picker
var picker_callback:Callable
var file_picker:FileDialog
var asset_callback:Callable
var selected_action=""
var preview_button:Button
var preview_clip=""
var preview_age=0.0
@onready var middle=$Margin/Layout/Body/Middle/Content
@onready var right=$Margin/Layout/Body/Right/Content
@onready var preview=$Margin/Layout/Body/Left/Preview
@onready var radar=$Margin/Layout/Body/Left/Lower/Radar
@onready var slots=$Margin/Layout/Body/Left/Lower/Slots
@onready var toolbar=$Margin/Layout/Toolbar
func _ready():
 session=SessionData.new();add_child(session);session.status.hide()
 session.loaded.connect(render);session.changed.connect(render)
 for i in range(3):toolbar.get_child(i).pressed.connect(func():page=i;selected_action="";render())
 toolbar.get_node("Choose").pressed.connect(func():choose_unit(false))
 toolbar.get_node("Reset").pressed.connect(confirm_reset)
 toolbar.get_node("Save").pressed.connect(func():session.save_all();render())
 $Margin/Layout/Body/Left/Kit.hide()
 make_picker()
 file_picker=FileDialog.new();file_picker.access=FileDialog.ACCESS_FILESYSTEM;file_picker.file_mode=FileDialog.FILE_MODE_OPEN_FILE
 file_picker.filters=PackedStringArray(["*.png,*.webp,*.jpg;图片"]);add_child(file_picker);file_picker.file_selected.connect(import_asset)
 get_tree().auto_accept_quit=false
func stop_animation_preview():
 if is_instance_valid(preview_button):preview_button.text="播放"
 preview_button=null;preview_clip="";preview_age=0.0
 if preview!=null and preview.visual!=null:
  preview.visual.attack_clip="";preview.apply_preview_pose();preview.viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
func toggle_animation_preview(button_node,clip):
 var same=preview_button==button_node
 stop_animation_preview()
 if same or clip.is_empty():return
 preview_button=button_node;preview_clip=clip;button_node.text="停止"
 preview.viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS
func _process(_delta):
 if not preview_clip.is_empty() and is_instance_valid(preview_button):
  preview_age+=_delta
  var visual=preview.visual
  visual.attack_clip=preview_clip
  visual.current_pose=visual.pose_for(preview_clip,preview_age,true)
  visual.apply_pose()
  preview.viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS
 $Margin/Layout/Status.text=session.status.text if session!=null else "正在加载…"
func _notification(what):
 if what==NOTIFICATION_WM_CLOSE_REQUEST:
  if session==null or not session.pending():get_tree().quit();return
  var dialog=ConfirmationDialog.new();dialog.dialog_text="尚有未保存改动，确定退出？";add_child(dialog);dialog.confirmed.connect(func():get_tree().quit());dialog.popup_centered()
func clear(node):
 for child in node.get_children():node.remove_child(child);child.queue_free()
func label(parent,text,size_value=16):
 var item=Label.new();item.text=text;item.add_theme_font_size_override("font_size",size_value);item.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS;item.size_flags_horizontal=SIZE_EXPAND_FILL;parent.add_child(item);return item
func button(parent,text,action):
 var item=Button.new();item.text=text;item.clip_text=true;item.custom_minimum_size=Vector2(minf(160,get_theme_default_font().get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x+24),34);parent.add_child(item);item.pressed.connect(action);return item
func box(parent,horizontal=false):
 var item=HBoxContainer.new() if horizontal else VBoxContainer.new();item.size_flags_horizontal=SIZE_EXPAND_FILL;item.add_theme_constant_override("separation",8);parent.add_child(item);return item
func scroll(parent):
 var sc=ScrollContainer.new();sc.size_flags_vertical=SIZE_EXPAND_FILL;sc.size_flags_horizontal=SIZE_EXPAND_FILL;sc.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;parent.add_child(sc)
 return box(sc)
func number(parent,title,value,callback,editable=true,step=0.1):
 var column=box(parent);label(column,title,13)
 var item=SpinBox.new();item.min_value=-1000000;item.max_value=10000000;item.step=step;item.value=value;item.editable=editable;item.size_flags_horizontal=SIZE_EXPAND_FILL;column.add_child(item)
 if editable:item.value_changed.connect(callback)
 return item
func text_field(parent,title,value,callback,multiline=false):
 label(parent,title,13)
 if multiline:
  var edit=TextEdit.new();edit.text=value;edit.custom_minimum_size.y=100;edit.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY;parent.add_child(edit);edit.text_changed.connect(func():callback.call(edit.text));return edit
 var edit=LineEdit.new();edit.text=value;edit.size_flags_horizontal=SIZE_EXPAND_FILL;parent.add_child(edit);edit.text_changed.connect(callback);return edit
func icon_button(parent,path,callback):
 var item=button(parent,"",callback);item.custom_minimum_size=Vector2(80,64);item.icon=Atlas.texture(path) if not path.is_empty() else null;item.expand_icon=true;item.tooltip_text="从项目图库选择图片";return item
func asset(parent,path,callback,category=0):
 return icon_button(parent,path,func():
  var gallery=load("res://scripts/developer/asset_gallery.gd").new();add_child(gallery)
  gallery.setup(session,func(value):callback.call(value);render();gallery.queue_free(),category)
  gallery.popup_centered(Vector2i(900,650)))
func import_asset(path):
 var destination=SessionData.Store.ROOT+"/assets/"+path.get_file().get_basename().validate_filename()+"_"+FileAccess.get_sha256(path).substr(0,10)+"."+path.get_extension()
 DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(destination.get_base_dir()))
 if DirAccess.copy_absolute(path,ProjectSettings.globalize_path(destination))!=OK:session.status.text="图标导入失败";return
 asset_callback.call(destination);render()
func render():
 stop_animation_preview()
 if not session.ready_catalog:return
 for i in range(3):toolbar.get_child(i).modulate=Color("58e7e2") if page==i else Color.WHITE
 $Margin/Layout/Body/Left/UnitTitle.text=str(session.variant().unit.name)+" · "+session.current_unit
 var model=session.preview_model();preview.visual.model=model;preview.visual.weapon_slot=int(model.main_slots[mini(1,model.main_slots.size()-1)]) if not model.main_slots.is_empty() else 0
 preview.visual.build_model();preview.apply_preview_pose();preview.fit()
 radar.values=Stats.ratings(model.unit);radar.queue_redraw();radar.visible=page!=1;slots.visible=page==1
 clear(middle);clear(right)
 match page:
  0:render_attributes()
  1:render_weapons()
  2:render_skills()
 if page==1 and selected_action.is_empty() and not candidates().is_empty():
  var v=session.variant();var equipped=v.loadout[slot_kind].duplicate();var weapon_index=-1
  for index in candidates():
   if str(v.weapons[index].id)==weapon_id:weapon_index=index;break
  if weapon_index>=0:
   equipped[slot_index]=weapon_index
   var config={};config["main_slots" if slot_kind=="default_main" else "secondary_slots"]=equipped
   preview.visual.model=session.preview_model(config);preview.visual.weapon_slot=weapon_index
   preview.visual.build_model();preview.apply_preview_pose();preview.fit()
func bonuses():
 var fields=[]
 for pair in [["shooting","射击"],["melee","格斗"],["beam","光束"],["shell","实弹"]]:fields.append([pair[1]+"加成 %",["attackBonuses",pair[0]],0,1])
 for pair in [["shell","实弹"],["beam","光束"],["melee","格斗"],["dp","DP"],["sp","SP"]]:
  fields.append([pair[1]+"抗性 %",["defenses",pair[0],"percent"],0,1]);fields.append([pair[1]+"固定减伤",["defenses",pair[0],"flat"],0,1])
 for pair in [["ground","地面"],["space","宇宙"],["water","水中"],["air","空中"],["atmosphere","大气层"]]:fields.append([pair[1]+"适应性 %",["stats","adaptability",pair[0]],0,1])
 return fields
func stat_columns(parent,unit,editable):
 var row=box(parent,true);row.size_flags_vertical=SIZE_EXPAND_FILL
 for group in [["性能",PERFORMANCE],["加成",bonuses()]]:
  var col=box(row);label(col,group[0],18);var list=scroll(col)
  for field in group[1]:
   var path:Array=field[1];var scale=float(field[3]);var value=float(session.get_value(unit,path,field[2]))*scale
   number(list,field[0],value,func(v):
    session.put(unit,path,v/scale)
    if path==["stats","cost"]:session.variant().cost=v
    session.touch_unit();radar.values=Stats.ratings(unit);radar.queue_redraw(),editable)
func render_attributes():
 label(middle,"当前单位属性",22)
 text_field(middle,"单位名称",str(session.variant().unit.name),func(value):
  for v in session.documents[session.current_unit].variants:v.unit.name=value
  session.touch_unit();$Margin/Layout/Body/Left/UnitTitle.text=value)
 stat_columns(middle,session.variant().unit,true)
 var top=box(right,true);label(top,"对比单位属性",20).size_flags_horizontal=SIZE_EXPAND_FILL;button(top,"选择对比单位",func():choose_unit(true))
 if not Catalog.index.has(comparison):comparison=session.current_unit
 var model=Catalog.model({"unit":comparison});label(right,str(model.unit.name),18)
 label(right,"已保存配置 · 只读",12)
 stat_columns(right,model.unit,false)
func slot_options():return "main_options" if slot_kind=="default_main" else "secondary_options"
func candidates()->Array:
 var v=session.variant();session.ensure_loadout(v)
 return v.loadout[slot_options()][slot_index].map(func(i):return int(i)) if slot_index<v.loadout[slot_options()].size() else []
func render_weapons():
 clear(slots)
 for i in range(5):
  slot_button("主武器 "+str(i+1),"default_main",i)
  if i<3:slot_button("副武器 "+str(i+1),"default_secondary",i)
  else:
   var action="shield" if i==3 else "counter"
   var b=button(slots,"盾牌" if i==3 else "格斗反击",func():selected_action=action;render());b.size_flags_horizontal=SIZE_EXPAND_FILL;b.size_flags_vertical=SIZE_EXPAND_FILL
 if not selected_action.is_empty():render_action();return
 label(middle,("主武器 " if slot_kind=="default_main" else "副武器 ")+str(slot_index+1)+" · 候选武器",20)
 var list=scroll(middle);var v=session.variant();var choices=candidates();var defaults=v.loadout[slot_kind]
 if choices.is_empty():label(list,"该槽位尚未配置武器",16)
 else:
  var default_index=int(defaults[slot_index]);choices.erase(default_index);choices.push_front(default_index)
  if not choices.any(func(i):return str(v.weapons[i].id)==weapon_id):weapon_id=str(v.weapons[choices[0]].id)
  for index in choices:
   var id=str(v.weapons[index].id);var w=session.weapon(id);var card=box(list);var row=box(card,true)
   var choose=button(row,str(w.get("name",id))+"\n"+id+"\nCOST "+str(w.get("costIncrement",0)),func():weapon_id=id;render());choose.size_flags_horizontal=SIZE_EXPAND_FILL;choose.custom_minimum_size.y=86;choose.tooltip_text=id
   choose.modulate=Color("58e7e2") if id==weapon_id else Color.WHITE
   button(row,"删除",func():remove_candidate(index))
 var actions=box(middle,true)
 for spec in [["默认装备设置",show_defaults],["＋ 添加武器",choose_weapon]]:
  var action_button=button(actions,spec[0],spec[1]);action_button.size_flags_horizontal=SIZE_EXPAND_FILL;action_button.custom_minimum_size.x=0
 if not choices.is_empty():render_weapon_detail(weapon_id)
 else:label(right,"添加候选武器后在此编辑属性",18)
func slot_button(title,kind,index):
 var b=button(slots,title,func():slot_kind=kind;slot_index=index;selected_action="";weapon_id="";render());b.size_flags_horizontal=SIZE_EXPAND_FILL;b.size_flags_vertical=SIZE_EXPAND_FILL
 b.modulate=Color("58e7e2") if selected_action.is_empty() and kind==slot_kind and index==slot_index else Color.WHITE
func set_candidates(ids):
 var v=session.variant();session.ensure_loadout(v)
 if slot_index>v.loadout[slot_kind].size():session.status.text="请先按顺序配置前面的空槽位";return
 if ids.is_empty():
  if slot_index<v.loadout[slot_kind].size():
   session.normalize_presets(v);v.loadout[slot_kind].remove_at(slot_index);v.loadout[slot_options()].remove_at(slot_index);v.loadout["ai_"+slot_kind].remove_at(slot_index)
   v["main_slots" if slot_kind=="default_main" else "secondary_slots"]=v.loadout[slot_kind].duplicate();session.touch_unit();render()
  return
 session.slot_selected={}
 for id in ids:session.slot_selected[id]=true
 session.slot_default=str(v.weapons[int(v.loadout[slot_kind][slot_index])].id) if slot_index<v.loadout[slot_kind].size() else ids[0]
 session.slot_context={"defaults":slot_kind,"options":slot_options(),"index":slot_index if slot_index<v.loadout[slot_kind].size() else -1};session.apply_slot()
func remove_candidate(index):
 var v=session.variant();var ids=candidates().filter(func(i):return i!=index).map(func(i):return str(v.weapons[i].id));set_candidates(ids)
func choose_weapon():
 var rows=[]
 for id in session.weapon_templates:
  var w=session.weapon(id);rows.append({"id":id,"name":str(w.get("name",id)),"type":str(w.get("category",w.get("type","other")))})
 open_picker("添加候选武器",rows,func(id):
  var v=session.variant();var ids=candidates().map(func(i):return str(v.weapons[i].id))
  if not id in ids:ids.append(id)
  weapon_id=id;set_candidates(ids),SessionData.CATEGORIES)
func weapon_number(parent,id,title,path,fallback=0,step=0.1):
 number(parent,title,float(session.get_value(session.weapon(id),path,fallback)),func(value):session.change_weapon(id,path,value),true,step)
func render_weapon_detail(id):preload("res://scripts/developer/weapon_fields.gd").build(self,id)
func render_action():
 if selected_action=="shield":
  preload("res://scripts/developer/weapon_fields.gd").shields(self);return
 label(middle,"格斗反击",22)
 label(middle,"使用当前装备格斗武器的 F 段",14)
 button(middle,"冲撞反击动作",func():session.variant().unit.counterMode="push";session.touch_unit();render())
 button(middle,"对应武器 F 格斗动作",func():session.variant().unit.counterMode="weapon_f";session.touch_unit();render())
 label(right,"当前："+("冲撞动作" if session.variant().unit.get("counterMode","weapon_f")=="push" else "武器 F 段"),20)
 label(right,"F 段伤害与动画在对应格斗武器中编辑。",14)
func show_defaults():
 var dialog=AcceptDialog.new();dialog.title="玩家 / AI 默认装备";dialog.ok_button_text="完成";add_child(dialog)
 var viewport=ScrollContainer.new();viewport.custom_minimum_size=Vector2(580,490);dialog.add_child(viewport);var body=box(viewport)
 var v=session.variant();session.normalize_presets(v)
 for pair in [["default_main","main_options","主武器"],["default_secondary","secondary_options","副武器"]]:
  for index in range(v.loadout[pair[0]].size()):
   label(body,pair[2]+str(index+1),16);var row=box(body,true)
   for ai in [false,true]:
    var column=box(row);label(column,"AI 默认" if ai else "玩家默认",13)
    var option=OptionButton.new();option.fit_to_longest_item=false;option.custom_minimum_size.x=250;column.add_child(option)
    var key=("ai_" if ai else "")+str(pair[0]);var values=v.loadout[pair[1]][index]
    for wi in values:
     option.add_item(str(session.weapon(str(v.weapons[int(wi)].id)).get("name","")))
     if int(wi)==int(v.loadout[key][index]):option.select(option.item_count-1)
    option.item_selected.connect(func(i):session.set_slot_default(pair[0],index,int(values[i]),ai))
 dialog.popup_centered(Vector2i(620,580))
func render_skills():
 label(middle,"单位技能",22);var list=scroll(middle);var abilities=session.variant().unit.get("abilities",[])
 for i in range(abilities.size()):
  var skill=abilities[i];var row=box(list,true)
  var b=button(row,str(skill.get("name",skill.id)),func():skill_index=i;render());b.size_flags_horizontal=SIZE_EXPAND_FILL;b.custom_minimum_size.y=72;b.modulate=Color("58e7e2") if i==skill_index else Color.WHITE
  button(row,"删除",func():abilities.remove_at(i);session.touch_unit();render())
 button(middle,"＋ 添加技能",func():
  var rows=[]
  for id in session.skill_templates:rows.append({"id":id,"name":str(session.skill_templates[id].get("name",id)),"type":str(session.skill_templates[id].get("type","passive"))})
  open_picker("添加技能",rows,func(id):
   if abilities.any(func(a):return str(a.id)==id):session.status.text="该单位已拥有此技能";return
   if not session.variant().unit.has("abilities"):session.variant().unit.abilities=[];abilities=session.variant().unit.abilities
   abilities.append(session.skill_templates[id].duplicate(true));skill_index=abilities.size()-1;session.touch_unit();render()))
 if abilities.is_empty():label(right,"从左侧添加技能后编辑",18);return
 skill_index=clampi(skill_index,0,abilities.size()-1);var skill=abilities[skill_index];var row=box(right,true)
 asset(row,str(skill.get("icon","")),func(path):skill.icon=path;session.touch_unit(),3)
 var types={"passive":"被动","overdrive":"系统强化","overboost":"超限推进","fullboost":"全力推进","transform":"变形 / 展开","flight":"飞行"}
 label(row,"类型 · "+str(types.get(skill.get("type","passive"),skill.get("type","被动"))),16)
 text_field(right,"技能名称",str(skill.get("name",skill.id)),func(value):skill.name=value;session.touch_unit())
 var body=scroll(right);label(body,"操作与效果参数",18)
 label(body,"技能 ID · "+str(skill.id),12)
 var controls={"emergency_evasion":"紧急回避键","tackle":"E / 冲撞","emergency_return":"Z / 紧急归投"}
 label(body,controls.get(str(skill.id),"操作键 · "+str(skill.key) if skill.has("key") else "按技能既定触发条件执行"),14)
 for field in [["duration","持续时间 / 秒"],["cooldown","冷却时间 / 秒"],["chargeSeconds","启动时间 / 秒"],["speedMultiplier","速度倍率"],["level","技能等级"],["heal","启动恢复耐久比例"],["hpDrain","每秒耐久消耗比例"],["minHp","最低启动耐久比例"],["stopHp","终止耐久比例"],["startDuration","发动演出时长"],["height","飞行高度"],["heatPerSecond","每秒推进器消耗"],["boostConsumptionMultiplier","推进器消耗倍率"]]:
  if skill.has(field[0]):
   var key=field[0];number(body,field[1],float(skill[key]),func(value):skill[key]=value;session.touch_unit())
 for field in [["attackBonus","melee","格斗加成 %"],["attackBonus","shooting","射击加成 %"],["selfDestruct","shellDamage","自爆伤害"],["selfDestruct","radius","自爆半径"],["selfDestruct","dp","自爆 DP"]]:
  var path=[field[0],field[1]]
  if session.get_value(skill,path)!=null:number(body,field[2],float(session.get_value(skill,path)),func(value):session.put(skill,path,value);session.touch_unit())
 text_field(body,"描述",str(skill.get("description","")),func(value):skill.description=value;session.touch_unit(),true)
func choose_unit(compare):
 var rows=[]
 for entry in Catalog.entries:rows.append({"id":entry.id,"name":entry.name,"type":session.unit_kind(entry)})
 open_picker("选择对比单位" if compare else "选择单位（未保存改动会保留）",rows,func(id):
  if compare:comparison=id;render()
  else:slot_index=0;weapon_id="";session.load_unit(id),SessionData.UNIT_TYPES)
func make_picker():
 picker=preload("res://scenes/developer/catalog_picker.tscn").instantiate();add_child(picker)
func open_picker(title,rows,callback,_types={}):
 picker_callback=callback
 var kind="weapon" if "武器" in title else ("skill" if "技能" in title else "unit")
 picker.open(kind,rows,session,callback,title)
func confirm_reset():
 var dialog=ConfirmationDialog.new();dialog.dialog_text="取消所有未保存的单位、武器和技能改动？";add_child(dialog);dialog.confirmed.connect(func():session.reset());dialog.popup_centered()
