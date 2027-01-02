extends ConfirmationDialog
const Stats=preload("res://scripts/ui/unit_statistics.gd")
const Factions=preload("res://scripts/core/faction_rules.gd")
const Atlas=preload("res://scripts/rendering/unit_texture_atlas.gd")
const Widgets=preload("res://scripts/ui/menu_widgets.gd")
const TYPES={"passive":"被动","overdrive":"系统强化","overboost":"超限推进","fullboost":"全力推进","transform":"变形 / 展开","flight":"飞行","armor_purge":"爆甲","ejection":"脱出"}
const ViewState=preload("res://scripts/developer/editor_view_state.gd")
const PAGE_SIZE=12
var opened=false
var restore_version=0
var page=0
var previous_button:Button
var next_button:Button
var page_label:Label
var rows=[]
var filtered=[]
var filters={}
var selected_id=""
var picker_kind="unit"
var callback:Callable
var session
@onready var search=$Layout/Search
@onready var filter_bar=$Layout/Filters
@onready var grid=$Layout/Scroll/CardMargin/Cards
@onready var scroll=$Layout/Scroll
@onready var count=$Layout/Count
func _ready():
 visibility_changed.connect(func():
  if not visible:remember_view())
 ok_button_text="确认选择";cancel_button_text="取消"
 add_theme_stylebox_override("panel",Widgets.style("0a1c25","527687"))
 search.text_changed.connect(func(_text):refresh())
 confirmed.connect(func():
  if not selected_id.is_empty():callback.call(selected_id))
 scroll.get_v_scroll_bar().custom_minimum_size.x=22
 var pager=HBoxContainer.new();$Layout.add_child(pager);$Layout.move_child(pager,count.get_index())
 previous_button=Widgets.button("上一页",func():page-=1;refresh(false));pager.add_child(previous_button)
 page_label=Label.new();page_label.size_flags_horizontal=Control.SIZE_EXPAND_FILL;page_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;pager.add_child(page_label)
 next_button=Widgets.button("下一页",func():page+=1;refresh(false));pager.add_child(next_button)
func open(kind:String,source:Array,owner_session,action:Callable,caption:String):
 remember_view()
 session=owner_session;picker_kind=kind;callback=action;title=caption;selected_id="";rows=[];filters.clear();search.set_block_signals(true);search.text="";search.set_block_signals(false);page=0
 for child in filter_bar.get_children():filter_bar.remove_child(child);child.queue_free()
 for source_row in source:rows.append(describe(source_row))
 if picker_kind=="unit":
  var factions={}
  for entry in Factions.options():factions[entry.id]=entry.name
  add_filter("faction",factions)
  add_filter("role",{"":"全部属性","raid":"突击","general":"泛用","support":"支援","other":"一般"})
  add_filter("era",distinct("era","全部年代"))
  add_filter("terrain",{"":"地面 / 宇宙","ground":"地面 ≥90","space":"宇宙 ≥90","both":"地面与宇宙 ≥90"})
 else:
  var types={"":"全部武器类型" if picker_kind=="weapon" else "全部技能类型"}
  for row in rows:types[row.type]=session.CATEGORIES.get(row.type,row.type) if picker_kind=="weapon" else TYPES.get(row.type,row.type)
  add_filter("type",types);add_filter("level",distinct("level","全部等级"))
  if picker_kind=="weapon":add_filter("mount",distinct("mounts","全部安装部位"))
 add_filter("wip",{"":"WIP / 非 WIP","yes":"仅 WIP","no":"非 WIP"})
 var sorts={"name":"名称 ↑","name_desc":"名称 ↓"}
 if picker_kind!="skill":sorts={"cost":"COST ↑","cost_desc":"COST ↓","name":"名称 ↑","name_desc":"名称 ↓"}
 add_filter("sort",sorts)
 grid.columns=1 if picker_kind=="skill" else 2
 var state=ViewState.read("picker_"+picker_kind)
 search.set_block_signals(true);search.text=state.get("search","");search.set_block_signals(false)
 for key in filters:
  var option=filters[key]
  for i in range(option.item_count):
   if str(option.get_item_metadata(i))==str(state.get("filters",{}).get(key,"")):option.select(i);break
 page=int(state.get("page",0));selected_id=str(state.get("selected_id",""));opened=true
 refresh(false);popup_centered(Vector2i(1140,650));search.grab_focus()
 restore_scroll(int(state.get("scroll",0)),restore_version)
func remember_view():
 if not opened:return
 var choices={}
 for key in filters:choices[key]=value(key)
 ViewState.write("picker_"+picker_kind,{"search":search.text,"filters":choices,"page":page,"selected_id":selected_id,"scroll":scroll.scroll_vertical})
func _exit_tree():remember_view()
func restore_scroll(offset:int,version:int):
 await get_tree().process_frame
 await get_tree().process_frame
 if is_inside_tree() and version==restore_version:scroll.scroll_vertical=offset
func distinct(key,title_text):
 var result={"":title_text};var values=[]
 for row in rows:
  var choices=row[key] if row[key] is Array else [row[key]]
  for value in choices:
   if not str(value) in values:values.append(str(value))
 values.sort()
 for value in values:result[value]="等级 "+value if key=="level" else value
 return result
func add_filter(key,choices):
 var option=OptionButton.new();option.fit_to_longest_item=false;option.clip_text=true;option.size_flags_horizontal=Control.SIZE_EXPAND_FILL;option.custom_minimum_size=Vector2(100,34);filter_bar.add_child(option)
 for id in choices:option.add_item(str(choices[id]));option.set_item_metadata(option.item_count-1,id)
 option.item_selected.connect(func(_index):refresh());filters[key]=option
func value(key):
 if not filters.has(key):return ""
 var option=filters[key];return str(option.get_item_metadata(option.selected)) if option.selected>=0 else ""
func describe(source):
 var row=source.duplicate(true)
 row.cost=0;row.icon="";row.wip=false;row.level="未标注";row.mounts=[];row.description="";row.operation="被动触发"
 if picker_kind=="unit":
  var entry=Catalog.index[row.id];var meta=session.picker_metadata(row.id)
  row.merge({"icon":entry.get("icon",""),"cost":meta.get("cost",entry.kits[0].cost),"wip":meta.get("wip",entry.get("wip",false)),"tags":entry.get("tags",[]),"labels":meta.get("labels",[]),"role":meta.get("role","other"),"terrain":meta.get("adaptability",{})},true)
  row.era="未标注"
  for tag in row.tags:
   if (str(tag).contains("T") and str(tag).left(1).is_valid_int()) or str(tag).begins_with("UC_"):row.era=str(tag)
 else:
  var data=session.weapon(row.id) if picker_kind=="weapon" else session.skill_templates[row.id]
  for key in ["icon","wip","description"]:row[key]=data.get(key,row[key])
  row.name=str(data.get("name",row.name));row.level=str(int(data.level)) if data.has("level") else "未标注"
  row.operation="按 "+str(data.key)+" 发动" if data.has("key") else "被动触发"
  if row.id=="emergency_evasion":row.operation="双击推进 · 紧急回避"
  if picker_kind=="weapon":
   var bones={"RightWeapon":"右手","LeftWeapon":"左手","ArmR_WeaponRoot":"右手","ArmL_WeaponRoot":"左手","RightArm":"右臂","LeftArm":"左臂","RightFoot":"右脚","LeftFoot":"左脚","Head":"头部","Body":"躯干","Pelvis":"腰部"}
   if data.has("mount"):row.mounts=[str(data.mount)]
   elif data.get("swingAnchor")=="foot":row.mounts=[bones.get(data.get("effectBone",""),"腿部")]
   else:
    for layer in session.weapon_visuals.get(row.id,{}).get("layers",[]):
     var bone=str(layer.get("bone",""));var mount=str(bones.get(bone,bone))
     if not mount.is_empty() and not mount in row.mounts:row.mounts.append(mount)
   if row.mounts.is_empty():row.mounts=["未标注"]
 return row
func matches(row):
 var query=search.text.strip_edges().to_lower()
 if not query.is_empty() and not query in (str(row.name)+" "+str(row.id)).to_lower():return false
 if value("wip")=="yes" and not row.wip:return false
 if value("wip")=="no" and row.wip:return false
 for key in ["type","role","era","level"]:
  if not value(key).is_empty() and str(row.get(key,""))!=value(key):return false
 if not value("mount").is_empty() and not value("mount") in row.mounts:return false
 if picker_kind=="unit":
  if not Factions.matches(row.tags,value("faction")):return false
  var terrain=value("terrain")
  if terrain in ["ground","both"] and float(row.terrain.get("ground",0))<90:return false
  if terrain in ["space","both"] and float(row.terrain.get("space",0))<90:return false
 return true
func refresh(reset_page:bool=true):
 if not is_node_ready():return
 restore_version+=1
 if reset_page:page=0
 filtered=rows.filter(matches)
 var sort=value("sort")
 filtered.sort_custom(func(a,b):
  if sort.begins_with("cost") and a.cost!=b.cost:return a.cost>b.cost if sort=="cost_desc" else a.cost<b.cost
  if a.name==b.name:return a.id<b.id
  return str(a.name)>str(b.name) if sort=="name_desc" else str(a.name)<str(b.name))
 for child in grid.get_children():grid.remove_child(child);child.queue_free()
 if not filtered.any(func(row):return row.id==selected_id):selected_id=""
 get_ok_button().disabled=selected_id.is_empty()
 count.text="%d / %d · 单击卡片后确认选择"%[filtered.size(),rows.size()]
 var pages=maxi(1,ceili(float(filtered.size())/PAGE_SIZE));page=clampi(page,0,pages-1)
 previous_button.disabled=page==0;next_button.disabled=page>=pages-1;page_label.text="%d / %d 页"%[page+1,pages]
 for row in filtered.slice(page*PAGE_SIZE,(page+1)*PAGE_SIZE):make_card(row)
 if not selected_id.is_empty():select_card(selected_id)
 if filtered.is_empty():caption(grid,"没有符合条件的结果",16)
 scroll.scroll_vertical=0
func caption(parent,text,font_size=14):
 var label=Label.new();label.text=text;label.add_theme_font_size_override("font_size",font_size);label.size_flags_horizontal=Control.SIZE_EXPAND_FILL;label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS;label.mouse_filter=Control.MOUSE_FILTER_IGNORE;label.tooltip_text=text;parent.add_child(label);return label
func box(parent,horizontal=false):
 var node=HBoxContainer.new() if horizontal else VBoxContainer.new();node.size_flags_horizontal=Control.SIZE_EXPAND_FILL;node.add_theme_constant_override("separation",4);node.mouse_filter=Control.MOUSE_FILTER_IGNORE;parent.add_child(node);return node
func make_card(row):
 var card=PanelContainer.new();card.size_flags_horizontal=Control.SIZE_EXPAND_FILL;card.custom_minimum_size=Vector2(0,112);card.mouse_filter=Control.MOUSE_FILTER_STOP;card.focus_mode=Control.FOCUS_ALL;card.set_meta("id",row.id)
 var style=Widgets.style("12303d","527687");style.set_content_margin_all(8);card.add_theme_stylebox_override("panel",style);grid.add_child(card)
 var line=box(card,true)
 var icon=TextureRect.new();icon.texture=Atlas.texture(str(row.icon)) if not str(row.icon).is_empty() else null;icon.custom_minimum_size=Vector2(82,82);icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE;icon.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED;icon.mouse_filter=Control.MOUSE_FILTER_IGNORE;line.add_child(icon)
 if picker_kind=="unit":preload("res://scripts/ui/unit_portrait_frame.gd").apply(icon)
 var info=box(line);var heading=box(info,true)
 if picker_kind=="unit":
  var badge=preload("res://scripts/ui/role_badge.gd").new();badge.role=row.role;badge.custom_minimum_size=Vector2(20,20);badge.mouse_filter=Control.MOUSE_FILTER_IGNORE;heading.add_child(badge)
 caption(heading,row.name,16);caption(info,row.id,12).modulate=Color("91b4c5")
 if picker_kind=="unit":
  var factions=[]
  for tag in row.tags:factions.append(Factions.title(str(tag)))
  caption(info," / ".join(factions)+" · "+" / ".join(row.labels),12)
  var terrain=box(info,true)
  for key in ["ground","space"]:
   var text=("地面" if key=="ground" else "宇宙")+" %d%%"%int(row.terrain.get(key,0));var tag=caption(terrain,text,13)
   tag.modulate=Color("86dedc") if float(row.terrain.get(key,0))>=90 else Color("5f7580")
 elif picker_kind=="weapon":
  caption(info,"等级 · "+row.level,13);caption(info,"安装部位 · "+" / ".join(row.mounts),13)
 else:
  caption(info,"等级 · "+row.level+"    "+str(TYPES.get(row.type,row.type)),13);caption(info,row.operation,13)
 if picker_kind=="skill":
  info.size_flags_stretch_ratio=0.8
  var description=caption(line,row.description if not row.description.is_empty() else "暂无描述",14);description.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;description.size_flags_stretch_ratio=1.3;description.custom_minimum_size=Vector2(280,82);description.size_flags_vertical=Control.SIZE_EXPAND_FILL
 var side=box(line);side.size_flags_horizontal=Control.SIZE_FILL;side.custom_minimum_size.x=80
 if picker_kind=="unit":caption(side,"COST %d"%int(row.cost),15).modulate=Color("ffe09a")
 caption(side,"WIP" if row.wip else "非 WIP",13).modulate=Color("ffc16c") if row.wip else Color("8dc8b3")
 card.gui_input.connect(func(event):
  if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:select_card(row.id);card.grab_focus()
  elif event.is_action_pressed("ui_accept"):select_card(row.id))
 card.focus_entered.connect(func():select_card(row.id))
func select_card(id):
 selected_id=id;get_ok_button().disabled=false
 for card in grid.get_children():
  if not card is PanelContainer:continue
  var style=Widgets.style("195064" if card.get_meta("id")==id else "12303d","61e3e3" if card.get_meta("id")==id else "527687");style.set_content_margin_all(8);card.add_theme_stylebox_override("panel",style)
