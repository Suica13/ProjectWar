extends Control
const SessionData=preload("res://scripts/developer/developer_session.gd")
const Stats=preload("res://scripts/ui/unit_statistics.gd")
const Atlas=preload("res://scripts/rendering/unit_texture_atlas.gd")
const SkillGrades=preload("res://scripts/core/skill_grades.gd")
const PERFORMANCE=[
 ["耐久",["stats","hp"],30000,1], ["单位基础 COST",["stats","cost"],0,1],
 ["DP 上限",["duel","dpMax"],1000,1], ["步行速度",["mobility","moveSpeed"],65,1],
 ["推进速度",["mobility","boostSpeed"],140,1], ["步行转向",["mobility","moveRotateSpeed"],200,1],
 ["推进转向",["mobility","boostRotateSpeed"],200,1], ["推进器容量",["boostCapacity"],100,1],
 ["推进恢复 / 秒",["duel","boostRecoverSpeed"],100.0/7.5,1],
 ["过热恢复 / 秒",["duel","boostOverHeatRecoverSpeed"],20,1]]
const ViewState=preload("res://scripts/developer/editor_view_state.gd")
var session
var training_screen
var page=0
var comparison="RX_78_2"
var slot_kind="default_main"
var slot_index=0
var weapon_id=""
var skill_index=0
var picker
var picker_callback:Callable
var file_picker:FileDialog
var excel_picker:FileDialog
var asset_callback:Callable
var selected_action=""
var preview_button:Button
var preview_clip=""
var preview_age=0.0
var weapon_scroll := 0
@onready var middle=$Margin/Layout/Body/Middle/Content
@onready var right=$Margin/Layout/Body/Right/Content
@onready var preview=$Margin/Layout/Body/Left/Preview
@onready var radar=$Margin/Layout/Body/Left/Lower/Radar
@onready var slots=$Margin/Layout/Body/Left/Lower/Slots
@onready var toolbar=$Margin/Layout/Toolbar
func _ready():
 session=SessionData.new();add_child(session);session.status.hide()
 session.loaded.connect(restore_editor_view);session.changed.connect(render)
 for i in range(3):toolbar.get_child(i).pressed.connect(func():page=i;selected_action="";render())
 toolbar.get_node("Choose").pressed.connect(func():choose_unit(false))
 toolbar.get_node("Reset").pressed.connect(confirm_reset)
 toolbar.get_node("Save").pressed.connect(func():session.save_all();render())
 $Margin/Layout/Body/Left/KitRow/Kit.item_selected.connect(func(i):
  session.kit_index=$Margin/Layout/Body/Left/KitRow/Kit.get_meta("kit_order",[])[i];reset_kit_selection();session.select_form("");render())
 $Margin/Layout/Body/Left/Form.item_selected.connect(func(i):
  reset_kit_selection();session.select_form($Margin/Layout/Body/Left/Form.get_item_metadata(i));render())
 $Margin/Layout/Body/Left/KitRow/Add.pressed.connect(new_kit)
 $Margin/Layout/Body/Left/KitRow/Rename.pressed.connect(_kit_name_dialog.bind(true))
 $Margin/Layout/Body/Left/KitRow/Delete.pressed.connect(func():
  if not session.ready_catalog:return
  reset_kit_selection();session.delete_kit())
 $Margin/Layout/Body/Left/DefaultKit.pressed.connect(func():
  if session.ready_catalog:session.set_default_kit())
 make_picker()
 if OS.has_feature("editor"):
  button($Margin/Layout/Footer,"\u4efb\u52a1\u7f16\u8f91\u5668",func():get_tree().change_scene_to_file("res://scenes/developer/task_editor.tscn"))
 excel_picker=FileDialog.new();excel_picker.access=FileDialog.ACCESS_FILESYSTEM;excel_picker.filters=PackedStringArray(["*.xlsx;Excel 工作簿"]);add_child(excel_picker)
 excel_picker.file_selected.connect(process_workbook)
 $Margin/Layout/Footer/ImportExcel.pressed.connect(func():open_workbook(false))
 $Margin/Layout/Footer/ExportExcel.pressed.connect(func():open_workbook(true))
 file_picker=FileDialog.new();file_picker.access=FileDialog.ACCESS_FILESYSTEM;file_picker.file_mode=FileDialog.FILE_MODE_OPEN_FILE
 file_picker.filters=PackedStringArray(["*.png,*.webp,*.jpg;图片"]);add_child(file_picker);file_picker.file_selected.connect(import_asset)
 if OS.has_feature("editor"):
  button($Margin/Layout/Footer,"发光件",open_led_editor).name="EditLED"
  var test=button($Margin/Layout/Footer,"返回训练场 / 应用草稿" if is_instance_valid(training_screen) else "训练场测试草稿",test_training);test.name="TrainingTest"
 get_tree().auto_accept_quit=false
func open_led_editor():
 if not session.ready_catalog:return
 var dialog=preload("res://scripts/developer/led_editor.gd").new()
 add_child(dialog)
 dialog.setup(session)
 dialog.popup_centered_clamped(Vector2i(980,610),0.94)

func remember_editor_view():
 if session==null or not session.ready_catalog:return
 var list=middle.get_node_or_null("WeaponList")
 if list!=null:weapon_scroll=list.scroll_vertical
 ViewState.write("editor",{"unit":session.current_unit,"kit":str(session.base_variant().id),"form":session.active_form,"page":page,"comparison":comparison,"slot_kind":slot_kind,"slot_index":slot_index,"weapon_id":weapon_id,"selected_action":selected_action,"skill_index":skill_index,"weapon_scroll":weapon_scroll})
func restore_editor_view():
 var state=ViewState.read("editor")
 if state.is_empty():render();return
 var id=str(state.get("unit",session.current_unit))
 if Catalog.index.has(id):session.load_unit(id)
 for i in range(session.documents[session.current_unit].variants.size()):
  if str(session.documents[session.current_unit].variants[i].id)==str(state.get("kit","")):session.kit_index=i;break
 session.select_form(str(state.get("form","")))
 page=clampi(int(state.get("page",0)),0,2)
 var compare=str(state.get("comparison",comparison))
 if Catalog.index.has(compare):comparison=compare
 slot_kind=str(state.get("slot_kind","default_main"))
 if not slot_kind in ["default_main","default_secondary"]:slot_kind="default_main"
 slot_index=clampi(int(state.get("slot_index",0)),0,SessionData.Store.WEAPON_SLOT_LIMIT-1)
 weapon_id=str(state.get("weapon_id",""));selected_action=str(state.get("selected_action",""))
 skill_index=int(state.get("skill_index",0));weapon_scroll=int(state.get("weapon_scroll",0))
 clear(middle);render()
func _exit_tree():remember_editor_view()
func reset_kit_selection():
 slot_index=0;slot_kind="default_main";weapon_id="";selected_action="";skill_index=0;weapon_scroll=0
func new_kit():_kit_name_dialog(false)
func _kit_name_dialog(renaming:bool):
 if not session.ready_catalog:return
 var dialog=ConfirmationDialog.new()
 dialog.title="修改套件名称" if renaming else "新增套件"
 dialog.ok_button_text="确认" if renaming else "创建"
 var content=VBoxContainer.new();dialog.add_child(content)
 label(content,"当前套件名称" if renaming else "以当前套件为基础创建，可继续修改武器和 COST。",16)
 var name_edit=LineEdit.new();name_edit.text=str(session.variant().get("name","套件"))+("" if renaming else "（副本）");content.add_child(name_edit)
 dialog.register_text_enter(name_edit)
 dialog.confirmed.connect(func():
  if renaming:session.rename_kit(name_edit.text)
  else:reset_kit_selection();session.add_kit(name_edit.text)
  dialog.queue_free())
 name_edit.text_changed.connect(func(value):dialog.get_ok_button().disabled=value.strip_edges().is_empty())
 dialog.canceled.connect(dialog.queue_free);add_child(dialog);dialog.popup_centered(Vector2i(480,140));name_edit.grab_focus();name_edit.select_all()
func stop_animation_preview():
 if is_instance_valid(preview_button):preview_button.text="播放"
 preview_button=null;preview_clip="";preview_age=0.0
 if preview!=null and preview.visual!=null:
  preview.visual.attack_clip="";preview.apply_preview_pose();preview.viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
func toggle_animation_preview(button_node,clip):
 var same=preview_button==button_node
 stop_animation_preview()
 if same or clip.is_empty():return
 preload("res://scripts/core/melee_library.gd").include_clip(preview.visual.model,clip)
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
 $Margin/Layout/Footer/Status.text=session.status.text if session!=null else "正在加载…"
func _notification(what):
 if what==NOTIFICATION_WM_CLOSE_REQUEST:
  remember_editor_view()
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
 if step == 0.001: item.custom_arrow_step = 0.01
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
 var kit_picker=$Margin/Layout/Body/Left/KitRow/Kit
 kit_picker.clear()
 var kit_variants:Array=session.documents[session.current_unit].variants
 var default_id=session.default_kit_id()
 var kit_order:Array=range(kit_variants.size())
 kit_order.sort_custom(func(a,b):return str(kit_variants[a].id)==default_id and str(kit_variants[b].id)!=default_id)
 kit_picker.set_meta("kit_order",kit_order)
 for index in kit_order:kit_picker.add_item(str(kit_variants[index].get("name",kit_variants[index].id)))
 kit_picker.select(kit_order.find(session.kit_index))
 var form_picker:OptionButton=$Margin/Layout/Body/Left/Form
 form_picker.clear()
 var options:Dictionary=session.form_choices()
 for key in options:
  form_picker.add_item(options[key])
  form_picker.set_item_metadata(form_picker.item_count-1,key)
  if key==session.active_form:form_picker.select(form_picker.item_count-1)
 form_picker.visible=form_picker.item_count>1
 var is_default=str(session.base_variant().id)==session.default_kit_id()
 $Margin/Layout/Body/Left/DefaultKit.set_pressed_no_signal(is_default)
 $Margin/Layout/Body/Left/DefaultKit.disabled=is_default
 $Margin/Layout/Body/Left/KitRow/Delete.disabled=session.documents[session.current_unit].variants.size()<=1
 var trail_overlay=preview.visual.get_node_or_null("SurfaceTrailOverlay")
 if trail_overlay!=null:
  preview.visual.remove_child(trail_overlay);trail_overlay.queue_free()
 var model=session.preview_model();preview.visual.model=model;preview.visual.weapon_slot=int(model.main_slots[mini(1,model.main_slots.size()-1)]) if not model.main_slots.is_empty() else 0
 preview.visual.build_model();preview.apply_preview_pose();preview.fit()
 radar.values=Stats.ratings(model.unit);radar.queue_redraw();radar.visible=true;slots.visible=false
 var old_list=middle.get_node_or_null("WeaponList")
 if old_list!=null:weapon_scroll=old_list.scroll_vertical
 clear(middle);clear(right)
 match page:
  0:render_attributes()
  1:render_weapons()
  2:render_skills()
 if page==1 and selected_action.is_empty() and not candidates().is_empty():
  var v=session.variant();var weapon_index=-1
  for index in candidates():
   if str(v.weapons[index].id)==weapon_id:weapon_index=index;break
  if weapon_index>=0:
   preview.visual.model=session.preview_model();preview.visual.weapon_slot=weapon_index
   preview.visual.build_model();preview.apply_preview_pose();preview.fit()
func bonuses():
 var fields=[]
 for pair in [["shooting","射击"],["melee","格斗"],["beam","光束"],["shell","实弹"]]:fields.append([pair[1]+"加成 %",["attackBonuses",pair[0]],0,1])
 for pair in [["shell","实弹"],["beam","光束"],["melee","格斗"],["dp","DP"],["sp","SP"]]:
  fields.append([pair[1]+"抗性 %",["defenses",pair[0],"percent"],0,1]);fields.append([pair[1]+"固定减伤",["defenses",pair[0],"flat"],0,1])
 for pair in [["ground","地面"],["space","宇宙"],["water","水中"],["air","空中"],["atmosphere","大气层"]]:fields.append([pair[1]+"适应性 %",["stats","adaptability",pair[0]],0,1])
 return fields
func update_effective_mobility(badge:Label,unit:Dictionary,effective_unit:Dictionary,field:String):
 var index=["moveSpeed","boostSpeed","moveRotateSpeed","boostRotateSpeed"].find(field)
 if index<0:return
 var base=unit.duplicate(true)
 base.erase("equipmentBoostSpeedPenalty");base.erase("equipmentTurnSpeedPenalty")
 var equipped=base.duplicate(true)
 equipped.equipmentBoostSpeedPenalty=effective_unit.get("equipmentBoostSpeedPenalty",0)
 equipped.equipmentTurnSpeedPenalty=effective_unit.get("equipmentTurnSpeedPenalty",0)
 var original=roundi(float(Stats.movement(base)[index]))
 var actual=roundi(float(Stats.movement(equipped)[index]))
 var delta=actual-original
 badge.text="\u5f53\u524d\u5957\u4ef6 %d (%+d)" % [actual,delta]
 badge.add_theme_color_override("font_color",Color("ff9292") if delta<0 else Color("7ce4a0") if delta>0 else Color("aabdc6"))

func stat_columns(parent,unit,editable,effective_unit:Dictionary={}):
 var row=box(parent,true);row.size_flags_vertical=SIZE_EXPAND_FILL
 for group in [["性能",PERFORMANCE],["加成",bonuses()]]:
  var col=box(row);label(col,group[0],18);var list=scroll(col)
  var recovery_inputs:Dictionary={}
  for field in group[1]:
   var path:Array=field[1];var scale=float(field[3]);var value=float(session.get_value(unit,path,field[2]))*scale
   var input=number(list,field[0],value,func(v):
    session.put(unit,path,v/scale)
    if path==["boostCapacity"]:
     preload("res://scripts/core/unit_balance.gd").reset_boost_recovery(unit)
     for key in recovery_inputs:recovery_inputs[key].set_value_no_signal(unit.duel[key])
    if path==["stats","cost"]:
     for variant in session.attribute_targets():variant.unit.stats.cost=v/scale
    session.touch_unit();radar.values=Stats.ratings(session.preview_model().unit);radar.queue_redraw(),editable,0.001 if path[-1] in ["boostRecoverSpeed","boostOverHeatRecoverSpeed"] else 0.1)
   if path[-1] in ["boostRecoverSpeed","boostOverHeatRecoverSpeed"]:recovery_inputs[path[-1]]=input
   if editable and path.size()==2 and path[0]=="mobility" and path[1] in ["moveSpeed","boostSpeed","moveRotateSpeed","boostRotateSpeed"]:
    var badge=label(input.get_parent(),"",12);badge.name="EffectiveMobility";badge.set_meta("field",path[1])
    update_effective_mobility(badge,unit,effective_unit,path[1])
    input.value_changed.connect(func(_v):update_effective_mobility(badge,unit,effective_unit,path[1]))
  if editable and group[0]=="性能":
   preload("res://scripts/developer/surface_trail_editor.gd").new().build(self,list,unit)
func render_attributes():
 var heading=box(middle,true);heading.name="AttributeHeading"
 label(heading,"当前单位属性",22)
 var roles=preload("res://scripts/core/unit_roles.gd")
 var role=OptionButton.new();role.name="CombatRole";role.tooltip_text="单位属性";heading.add_child(role)
 for title in roles.LABELS:role.add_item(title)
 role.select(roles.IDS.find(roles.value(session.variant().unit)))
 role.item_selected.connect(func(index):
  for variant in session.attribute_targets():variant.unit.combatRole=roles.IDS[index]
  session.touch_unit())
 var wip=CheckBox.new();wip.name="WIP";wip.text="WIP";wip.button_pressed=bool(session.variant().unit.get("wip",false));heading.add_child(wip)
 wip.toggled.connect(func(value):
  for variant in session.attribute_targets():variant.unit.wip=value
  session.touch_unit())
 text_field(middle,"单位名称",str(session.variant().unit.name),func(value):
  for v in session.attribute_targets():v.unit.name=value
  session.touch_unit();$Margin/Layout/Body/Left/UnitTitle.text=value)
 number(middle,"购买价格 · 资金",int(session.documents[session.current_unit].get("purchasePrice",0)),func(value):
  session.documents[session.current_unit].purchasePrice=maxi(0,int(value));session.touch_unit(),true,1)
 number(middle,"购买价格 · 物资",int(session.documents[session.current_unit].get("purchaseMaterials",0)),func(value):
  session.documents[session.current_unit].purchaseMaterials=maxi(0,int(value));session.touch_unit(),true,1)
 stat_columns(middle,session.variant().unit,true,session.preview_model().unit)
 var top=box(right,true);label(top,"对比单位属性",20).size_flags_horizontal=SIZE_EXPAND_FILL;button(top,"选择对比单位",func():choose_unit(true))
 if not Catalog.index.has(comparison):comparison=session.current_unit
 var model=Catalog.model({"unit":comparison});label(right,str(model.unit.name),18)
 label(right,"已保存配置 · 只读",12)
 stat_columns(right,model.unit,false)
func candidates()->Array:
 var v=session.variant();session.ensure_loadout(v)
 var values=v["main_slots" if slot_kind=="default_main" else "secondary_slots"]
 return [int(values[slot_index])] if slot_index<values.size() else []
func render_weapons():
 var v=session.variant();session.ensure_loadout(v)
 clear(slots)
 var cost_row=box(middle,true);cost_row.name="KitCost"
 label(cost_row,"套件 COST",16)
 var cost_input=SpinBox.new();cost_input.name="Value";cost_input.min_value=0;cost_input.max_value=10000000;cost_input.step=1;cost_input.value=float(v.get("cost",0));cost_input.update_on_text_changed=true
 cost_input.size_flags_horizontal=SIZE_EXPAND_FILL;cost_row.add_child(cost_input)
 var confirm_cost=button(cost_row,"确认",func():v.cost=int(cost_input.value);session.base_variant().cost=v.cost;session.touch_unit();render())
 confirm_cost.name="Confirm"
 var adjustments=box(middle,true)
 adjustments.name="KitMobility"
 for field in [["boostSpeedDelta","套件推进速度 ±"],["turnSpeedDelta","套件转向速度 ±"]]:
  var key:String=field[0]
  var input=number(adjustments,field[1],float(v.get(key,0)),func(value):
   v[key]=value
   session.touch_unit()
   radar.values=Stats.ratings(session.preview_model().unit)
   radar.queue_redraw(),true,1)
  input.name=key
  input.get_parent().size_flags_horizontal=SIZE_EXPAND_FILL
 var sc=ScrollContainer.new();sc.name="WeaponList";sc.size_flags_vertical=SIZE_EXPAND_FILL
 sc.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
 sc.vertical_scroll_mode=ScrollContainer.SCROLL_MODE_SHOW_ALWAYS;middle.add_child(sc)
 var list=box(sc);list.name="Cards"
 for pair in [["default_main","main_slots","主武器"],["default_secondary","secondary_slots","副武器"]]:
  var values:Array=v[pair[1]]
  for i in range(maxi(SessionData.Store.WEAPON_SLOT_LIMIT,values.size())):
   var kind=str(pair[0]);var place=i
   var index=int(values[i]) if i<values.size() else -1
   var id=str(v.weapons[index].id) if index>=0 else ""
   var w=session.weapon(id) if not id.is_empty() else {}
   var row=box(list,true);row.set_meta("slot_kind",kind);row.set_meta("slot_index",place)
   var title=str(pair[2])+" "+str(i+1)
   var card=button(row,title+" · "+str(w.get("name","未配置"))+"\n"+(id if index>=0 else "选择武器加入套件"),func():select_weapon_card(kind,place))
   card.name="Card";card.custom_minimum_size=Vector2(0,94);card.size_flags_horizontal=SIZE_EXPAND_FILL
   card.alignment=HORIZONTAL_ALIGNMENT_LEFT;card.tooltip_text=title+"\n"+str(w.get("name","未配置"))+"\n"+id
   var art=str(w.get("icon",""))
   if not art.is_empty():card.icon=Atlas.texture(art);card.expand_icon=true;card.add_theme_constant_override("icon_max_width",52)
   card.modulate=Color("58e7e2") if selected_action.is_empty() and slot_kind==kind and slot_index==place else Color.WHITE
   var change=button(row,"变更",func():select_weapon_card(kind,place);choose_weapon())
   change.name="Change";change.custom_minimum_size=Vector2(64,94)
   change.disabled=place>values.size()
 for action in ["shield","counter"]:
  var row=box(list,true);row.set_meta("action",action)
  var title="盾牌" if action=="shield" else "格斗反击"
  var detail=str(v.loadout.get("default_shield","")) if action=="shield" else ("冲撞动作" if v.unit.get("counterMode","weapon_f")=="push" else "当前格斗武器 F 段")
  var card=button(row,title+"\n"+(detail if not detail.is_empty() else "未装备"),func():selected_action=action;weapon_id="";render())
  card.custom_minimum_size=Vector2(0,94);card.size_flags_horizontal=SIZE_EXPAND_FILL
  card.modulate=Color("58e7e2") if selected_action==action else Color.WHITE
  var change=button(row,"变更",func():selected_action=action;weapon_id="";render());change.custom_minimum_size=Vector2(64,94)
 # The scrollbar's range is only valid after the new cards have been laid out.
 if weapon_scroll>0:restore_weapon_scroll(sc,weapon_scroll)
 if not selected_action.is_empty():render_action();return
 var choices=candidates()
 if not choices.is_empty():
  weapon_id=str(v.weapons[choices[0]].id);render_weapon_detail(weapon_id)
  var actions=box(right,true)
  var swap=MenuButton.new();swap.name="Swap";swap.text="对调槽位 ▾";swap.size_flags_horizontal=SIZE_EXPAND_FILL
  actions.add_child(swap)
  var menu=swap.get_popup()
  for pair in [["default_main","main_slots","主武器"],["default_secondary","secondary_slots","副武器"]]:
   var values:Array=v[pair[1]]
   for i in values.size():
    if pair[0]==slot_kind and i==slot_index:continue
    var other=v.weapons[int(values[i])]
    menu.add_item("%s %d · %s"%[pair[2],i+1,other.get("name",other.id)])
    menu.set_item_metadata(menu.item_count-1,[pair[0],i])
  swap.disabled=menu.item_count==0
  menu.index_pressed.connect(func(i):
   var target=menu.get_item_metadata(i)
   if session.swap_slots(slot_kind,slot_index,target[0],target[1]):select_weapon_card(target[0],target[1]))
  button(actions,"移除此槽位武器",func():set_candidates([])).size_flags_horizontal=SIZE_EXPAND_FILL
 else:label(right,"点击该卡片旁的“变更”选择套件武器",18)

func restore_weapon_scroll(sc:ScrollContainer,offset:int):
 await get_tree().process_frame
 if is_instance_valid(sc) and sc.is_inside_tree():sc.set_deferred("scroll_vertical",offset)

func select_weapon_card(kind:String,index:int):
 slot_kind=kind;slot_index=index;selected_action="";weapon_id="";render()

func set_candidates(ids):
 var v=session.variant();session.ensure_loadout(v)
 var equipped=v["main_slots" if slot_kind=="default_main" else "secondary_slots"]
 if slot_index<0 or slot_index>equipped.size():session.status.text="请先按顺序配置前面的空槽位";return
 if ids.is_empty():
  if slot_index<equipped.size():
   equipped.remove_at(slot_index);session.touch_unit();render()
  return
 session.slot_selected={str(ids[0]):true}
 session.slot_default=ids[0]
 session.slot_context={"defaults":slot_kind,"index":slot_index if slot_index<equipped.size() else -1};session.apply_slot()

func remove_candidate(index):
 var v=session.variant();var ids=candidates().filter(func(i):return i!=index).map(func(i):return str(v.weapons[i].id));set_candidates(ids)
func choose_weapon():
 var rows=[]
 for id in session.weapon_templates:
  var w=session.weapon(id);rows.append({"id":id,"name":str(w.get("name",id)),"type":str(w.get("category",w.get("type","other")))})
 open_picker("选择套件武器",rows,func(id):
  weapon_id=id;set_candidates([id]),SessionData.CATEGORIES)
func weapon_number(parent,id,title,path,fallback=0,step=0.1):
 number(parent,title,float(session.get_value(session.weapon(id),path,fallback)),func(value):session.change_weapon(id,path,value),true,step)
func render_weapon_detail(id):preload("res://scripts/developer/weapon_fields.gd").build(self,id)
func render_action():
 if selected_action=="shield":
  preload("res://scripts/developer/weapon_fields.gd").shields(self);return
 label(right,"格斗反击",22)
 label(right,"使用当前装备格斗武器的 F 段",14)
 button(right,"冲撞反击动作",func():session.variant().unit.counterMode="push";session.touch_unit();render())
 button(right,"对应武器 F 格斗动作",func():session.variant().unit.counterMode="weapon_f";session.touch_unit();render())
 label(right,"当前："+("冲撞动作" if session.variant().unit.get("counterMode","weapon_f")=="push" else "武器 F 段"),20)
 label(right,"F 段伤害与动画在对应格斗武器中编辑。",14)
func render_skills():
 label(middle,"单位技能",22);var list=scroll(middle);var abilities=session.variant().unit.get("abilities",[])
 for i in range(abilities.size()):
  var skill=abilities[i];var row=box(list,true)
  var title=str(skill.get("name",skill.id))
  if SkillGrades.descriptions.has(skill.id):title+="  Lv.%d"%int(skill.get("level",1))
  var b=button(row,title,func():skill_index=i;render());b.size_flags_horizontal=SIZE_EXPAND_FILL;b.custom_minimum_size.y=72;b.modulate=Color("58e7e2") if i==skill_index else Color.WHITE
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
 var types={"passive":"被动","overdrive":"系统强化","overboost":"超限推进","fullboost":"全力推进","transform":"变形 / 展开","flight":"飞行","armor_purge":"爆甲","ejection":"脱出"}
 label(row,"类型 · "+str(types.get(skill.get("type","passive"),skill.get("type","被动"))),16)
 text_field(right,"技能名称",str(skill.get("name",skill.id)),func(value):skill.name=value;session.touch_unit())
 var body=scroll(right);label(body,"操作与效果参数",18)
 label(body,"技能 ID · "+str(skill.id),12)
 if SkillGrades.descriptions.has(skill.id):
  var level=number(body,"技能等级",int(skill.get("level",1)),func(value):
   SkillGrades.apply(skill,int(value))
   session.touch_unit()
   call_deferred("render"),true,1)
  level.name="SkillGrade"
  level.min_value=1
  level.max_value=3
 for timing in [["meleeSpeedMultiplier","格斗速度倍率"],["shootingSpeedMultiplier","射击速度倍率"]]:
  var property=timing[0]
  if not skill.has(property):continue
  var rate=number(body,timing[1],float(skill[property]),func(value):skill[property]=value;session.touch_unit(),true,0.01)
  rate.min_value=0.1
  rate.max_value=5.0
  rate.suffix="×"
 if skill.type in ["armor_purge","ejection"]:
  text_field(body,"脱离后机体 ID",str(skill.get("targetUnit","")),func(value):skill.targetUnit=value.strip_edges();session.touch_unit())
  var kit_id=str(session.variant().id)
  text_field(body,"脱离后套件 ID",str(skill.get("targetKits",{}).get(kit_id,"" if skill.type=="ejection" else kit_id)),func(value):session.put(skill,["targetKits",kit_id],value.strip_edges());session.touch_unit())
 var controls={"emergency_evasion":"紧急回避键","tackle":"E / 冲撞","emergency_return":"Z / 紧急归投"}
 label(body,controls.get(str(skill.id),"操作键 · "+str(skill.key) if skill.has("key") else "按技能既定触发条件执行"),14)
 for field in [["duration","持续时间 / 秒"],["cooldown","冷却时间 / 秒"],["chargeSeconds","启动时间 / 秒"],["speedMultiplier","速度倍率"],["level","技能等级"],["heal","启动恢复耐久比例"],["hpDrain","每秒耐久消耗比例"],["minHp","最低启动耐久比例"],["stopHp","终止耐久比例"],["startDuration","发动演出时长"],["height","飞行高度"],["heatPerSecond","每秒推进器消耗"],["boostConsumptionMultiplier","推进器消耗倍率"],["boostRecoveryMultiplier","推进器恢复倍率"],["boostSpeedBonus","推进速度加成"]]:
  if field[0]=="level" and SkillGrades.descriptions.has(skill.id):continue
  if field[0]=="cooldown" and skill.get("requiresPartRepair",false):
   label(body,"结束后需维修零件",14)
  elif skill.has(field[0]):
   var key=field[0];number(body,field[1],float(skill[key]),func(value):skill[key]=value;session.touch_unit(),true,0.01)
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

func open_workbook(exporting:bool):
 if not session.ready_catalog:session.status.text="请等待目录加载完成";return
 excel_picker.file_mode=FileDialog.FILE_MODE_SAVE_FILE if exporting else FileDialog.FILE_MODE_OPEN_FILE
 excel_picker.title="导出非 WIP 单位基础属性" if exporting else "导入单位基础属性（写入草稿）"
 var directory=ProjectSettings.globalize_path("res://artifacts/exports")
 DirAccess.make_dir_recursive_absolute(directory)
 excel_picker.current_dir=directory
 excel_picker.current_file="非WIP单位基础属性.xlsx" if exporting else ""
 excel_picker.popup_centered(Vector2i(1000,650))
func process_workbook(path:String):
 var workbook=preload("res://scripts/developer/unit_attribute_workbook.gd")
 if excel_picker.file_mode==FileDialog.FILE_MODE_SAVE_FILE:
  if not path.to_lower().ends_with(".xlsx"):path+=".xlsx"
  var result=workbook.export_file(path,Catalog,session.documents)
  session.status.text=result.error if not result.error.is_empty() else "已导出 %d 个非 WIP 单位：%s"%[result.count,path]
 else:
  var result=workbook.import_file(path,Catalog,session.documents)
  if not result.error.is_empty():session.status.text="未导入："+result.error;return
  for id in result.documents:
   session.documents[id]=result.documents[id];session.dirty_units[id]=true
  session.select_form(session.active_form)
  session.status.text="已导入 %d 个单位、%d 项属性到草稿；点击保存配置生效"%[result.count,result.cells]
  render()

func test_training():
 if not OS.has_feature("editor") or not session.ready_catalog:return
 if is_instance_valid(training_screen):
  training_screen.training_panel.apply_editor(self);return
 var old_room=Session.room.duplicate(true);var old_city=Session.city;var old_formation=Session.formation.duplicate(true)
 preload("res://scripts/training/training_session.gd").prepare()
 training_screen=load("res://scenes/battle/battle_screen.tscn").instantiate()
 training_screen.returned.connect(func():
  training_screen=null;Session.room=old_room;Session.city=old_city;Session.formation=old_formation;MapCache.set_map(old_city)
  show();process_mode=Node.PROCESS_MODE_INHERIT;GameAudio.stop_battle())
 get_tree().root.add_child(training_screen)
 training_screen.training_panel.editor=self
 training_screen.training_panel.apply_editor(self)
