extends Control
const TaskCatalog = preload("res://scripts/core/task_catalog.gd")
const Modes = preload("res://scripts/core/battle_modes.gd")
const W = preload("res://scripts/ui/menu_widgets.gd")
var tasks: Array = []
var save_path := TaskCatalog.PATH
var selected := -1
var dirty := false
var faction_filter := "all"
var list: VBoxContainer
var detail: VBoxContainer
var notice: Label
const PLAYER_TYPES = ["any","unit","cost_min","cost_max","role"]
const PLAYER_NAMES = ["任意单位","指定单位","COST以上","COST以下","指定属性"]
const TARGET_TYPES = ["any","unit","cost","cost_min","building"]
const TARGET_NAMES = ["任意目标","指定单位","指定COST","COST以上","指定建筑"]
const REWARD_TYPES = ["credits","materials","unit_stock","unit_unlock","technology_flag","hangar_capacity","part","technology_points"]
const REWARD_NAMES = ["资金","物资","指定单位库存","单位解锁购买","科技额外条件","格纳库容量","指定零件","阵营科技点"]
func _ready() -> void:
 get_tree().auto_accept_quit = false
 tasks = TaskCatalog.all().duplicate(true)
 for i in tasks.size():tasks[i]=Modes.task_filters(tasks[i])
 var bg := ColorRect.new(); bg.color = Color("081e27"); bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT); add_child(bg)
 var root := VBoxContainer.new(); root.set_anchors_and_offsets_preset(PRESET_FULL_RECT); root.offset_left=12;root.offset_top=12;root.offset_right=-12;root.offset_bottom=-12; add_child(root)
 var bar := HBoxContainer.new(); root.add_child(bar)
 var title := _label("任务编辑器",22); title.size_flags_horizontal=SIZE_EXPAND_FILL;bar.add_child(title)
 var filter:=OptionButton.new();filter.name="FactionFilter";filter.custom_minimum_size.x=165;bar.add_child(filter)
 for name in ["全部阵营","地球联邦军","吉翁公国军","阿纳海姆电子公司"]:filter.add_item(name)
 filter.item_selected.connect(func(i):faction_filter=["all","EFSF","ZEON","AEUG"][i];_render())
 _button(bar,"新增任务",_add)
 _button(bar,"删除任务",_delete)
 _button(bar,"保存",_save)
 _button(bar,"返回单位编辑",_back)
 notice = _label("data/tasks.json",12);root.add_child(notice)
 var body := HBoxContainer.new();body.size_flags_vertical=SIZE_EXPAND_FILL;root.add_child(body)
 var left := PanelContainer.new();left.custom_minimum_size.x=245;left.add_theme_stylebox_override("panel",W.style("102c37","456878"));body.add_child(left)
 var left_scroll := ScrollContainer.new();left_scroll.size_flags_vertical=SIZE_EXPAND_FILL;left.add_child(left_scroll)
 list=VBoxContainer.new();list.size_flags_horizontal=SIZE_EXPAND_FILL;left_scroll.add_child(list)
 var right := PanelContainer.new();right.size_flags_horizontal=SIZE_EXPAND_FILL;right.add_theme_stylebox_override("panel",W.style("102c37","456878"));body.add_child(right)
 var scroll := ScrollContainer.new();scroll.size_flags_horizontal=SIZE_EXPAND_FILL;right.add_child(scroll)
 detail=VBoxContainer.new();detail.size_flags_horizontal=SIZE_EXPAND_FILL;detail.add_theme_constant_override("separation",8);scroll.add_child(detail)
 if not tasks.is_empty():selected=0
 _render()
func _exit_tree() -> void:
 get_tree().auto_accept_quit = true
func _notification(what: int) -> void:
 if what != NOTIFICATION_WM_CLOSE_REQUEST: return
 if not dirty: get_tree().quit();return
 var dialog:=ConfirmationDialog.new();dialog.title="未保存的任务";dialog.dialog_text="存在未保存修改，放弃并退出？";add_child(dialog)
 dialog.confirmed.connect(func():get_tree().quit())
 dialog.canceled.connect(dialog.queue_free);dialog.popup_centered()
func _label(value:String, font_size:int=14)->Label:
 var label:=Label.new();label.text=value;label.add_theme_font_size_override("font_size",font_size);label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;return label
func _button(parent:Node,caption:String,action:Callable)->Button:
 var result:=Button.new();result.text=caption;parent.add_child(result);result.pressed.connect(action);return result
func _field(parent:Node,caption:String,value:String,action:Callable)->LineEdit:
 var row:=HBoxContainer.new();parent.add_child(row)
 var label:=_label(caption,12);label.custom_minimum_size.x=132;row.add_child(label)
 var edit:=LineEdit.new();edit.text=value;edit.size_flags_horizontal=SIZE_EXPAND_FILL;row.add_child(edit)
 edit.text_changed.connect(func(v):action.call(v);_mark())
 return edit
func _multiline(parent:Node,caption:String,value:String,action:Callable)->TextEdit:
 parent.add_child(_label(caption,12))
 var edit:=TextEdit.new();edit.name="TaskDescription";edit.text=value;edit.custom_minimum_size.y=112;edit.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY;edit.size_flags_horizontal=SIZE_EXPAND_FILL;parent.add_child(edit)
 edit.text_changed.connect(func():action.call(edit.text);_mark())
 return edit
func _number(parent:Node,caption:String,value:int,action:Callable)->void:
 var row:=HBoxContainer.new();parent.add_child(row);var label:=_label(caption,12);label.custom_minimum_size.x=132;row.add_child(label)
 var spin:=SpinBox.new();spin.min_value=0;spin.max_value=10000000;spin.step=1;spin.value=value;spin.size_flags_horizontal=SIZE_EXPAND_FILL;row.add_child(spin)
 spin.value_changed.connect(func(v):action.call(int(v));_mark())
func _choice(parent:Node,caption:String,options:Array,names:Array,value:String,action:Callable)->void:
 var row:=HBoxContainer.new();parent.add_child(row);var label:=_label(caption,12);label.custom_minimum_size.x=132;row.add_child(label)
 var choose:=OptionButton.new();choose.size_flags_horizontal=SIZE_EXPAND_FILL;row.add_child(choose)
 for name in names:choose.add_item(str(name))
 choose.select(maxi(0,options.find(value)))
 choose.item_selected.connect(func(i):action.call(options[i]);_mark();_render())
func _panel(parent:Node,title:String)->VBoxContainer:
 var box:=PanelContainer.new();box.add_theme_stylebox_override("panel",W.style("143747","527786"));parent.add_child(box)
 var column:=VBoxContainer.new();column.add_theme_constant_override("separation",5);box.add_child(column);column.add_child(_label(title,17));return column
func _mark()->void:
 dirty=true;notice.text="未保存 · data/tasks.json"
func _render()->void:
 for child in list.get_children():child.queue_free();list.remove_child(child)
 for child in detail.get_children():child.queue_free();detail.remove_child(child)
 var visible: Array = []
 for i in range(tasks.size()):
  if faction_filter=="all" or str(tasks[i].get("faction","EFSF"))==faction_filter:visible.append(i)
 if selected not in visible:selected=visible[0] if not visible.is_empty() else -1
 for i in visible:
  var task:Dictionary=tasks[i];var index:int=i
  var button:=_button(list,str(task.get("title","?"))+" · "+str(task.get("faction","")),func():selected=index;_render())
  button.custom_minimum_size.y=50
  button.add_theme_stylebox_override("normal",W.style("0b5067" if i==selected else "1b3b48","6fb8cd" if i==selected else "456878"))
 if selected<0 or selected>=tasks.size():
  detail.add_child(_label("新增任务后在此编辑",16));return
 var task:Dictionary=tasks[selected]
 var base:=_panel(detail,"任务资料")
 _field(base,"ID",str(task.get("id","")),func(v):task.id=v)
 _field(base,"任务标题",str(task.get("title","")),func(v):task.title=v)
 _choice(base,"联络人",["EFSF","ZEON","AEUG"],["地球联邦军","吉翁公国军","阿纳海姆电子公司"],str(task.get("faction","EFSF")),func(v):task.faction=v)
 _multiline(base,"任务描述",str(task.get("description","")),func(v):task.description=v)
 _choice(base,"所需信赖等级",["1","2","3"],["Lv.1","Lv.2","Lv.3"],str(task.get("trust_level",1)),func(v):task.trust_level=int(v))
 var prerequisites:=_panel(detail,"前置任务 · 全部完成后可接取")
 for candidate in tasks:
  if candidate==task:continue
  var id:=str(candidate.get("id",""))
  var check:=CheckBox.new();check.text=str(candidate.get("title",id))+" · "+id;check.set_meta("prerequisite_id",id);check.button_pressed=id in task.get("requires",[]);prerequisites.add_child(check)
  check.toggled.connect(func(on):
   var required:Array=task.get("requires",[])
   if on and id not in required:required.append(id)
   elif not on:required.erase(id)
   task.requires=required;_mark())
 var accept_rewards:=_panel(detail,"接取任务奖励")
 for reward in task.get("accept_rewards",[]):_reward(accept_rewards,reward,task,"accept_rewards")
 _button(accept_rewards,"+ 添加接取奖励",func():
  if not task.has("accept_rewards"):task.accept_rewards=[]
  task.accept_rewards.append({"kind":"credits","amount":100});_mark();_render())
 var filters:=_panel(detail,"模式任务条件 · 可多选，全不选为任意")
 for level in Modes.FILTERS.size():
  var ids:=Modes.options(level)
  _multi(filters,Modes.FILTERS[level],ids,ids.map(func(id):return Modes.LABELS[id]),task)
 _multi(filters,"matchups",Modes.MATCHUPS,Modes.MATCHUPS.map(func(id):return Modes.LABELS[id]),task)
 _multi(filters,"factions",["EFSF","ZEON","AEUG"],["地球联邦军","吉翁公国军","阿纳海姆电子公司"],task)
 var eras: Array = []
 for entry in Catalog.entries:
  for tag in entry.get("tags",[]):
   if (str(tag).begins_with("0079") or str(tag).begins_with("UC")) and str(tag) not in eras: eras.append(str(tag))
 eras.sort()
 _multi(filters,"eras",eras,eras,task)
 var goals:=_panel(detail,"任务目标")
 for item in task.get("objectives",[]):
  _objective(goals,item,task)
 _button(goals,"+ 添加目标",func():task.objectives.append({"kind":"kill","player_unit":"any","weapon":"any","metric":"kills","target":"any","amount":1});_mark();_render())
 var rewards:=_panel(detail,"任务奖励")
 for reward in task.get("rewards",[]):
  _reward(rewards,reward,task)
 _button(rewards,"+ 添加奖励",func():task.rewards.append({"kind":"credits","amount":100});_mark();_render())
func _multi(parent:Node,key:String,values:Array,names:Array,task:Dictionary)->void:
 var box:=VBoxContainer.new();parent.add_child(box)
 box.add_child(_label({"modes":"主要模式","secondary_modes":"次要模式","submodes":"子模式","matchups":"阵营对阵","factions":"出击阵营","eras":"年代"}[key]+"  (全不选=任意)",12))
 var row:=HFlowContainer.new();box.add_child(row)
 for i in range(values.size()):
  var value:=str(values[i]);var check:=CheckBox.new();check.text=str(names[i]);check.button_pressed=value in task.get(key,[]);row.add_child(check)
  check.toggled.connect(func(on):
   var selected_values: Array=task.get(key,[])
   if on and value not in selected_values:selected_values.append(value)
   elif not on:selected_values.erase(value)
   task[key]=selected_values;_mark())
func _unit_field(parent:Node,caption:String,value:String,action:Callable)->void:
 var edit:=_field(parent,caption,value,action)
 _button(edit.get_parent(),"选择",func():_unit_picker(func(id):edit.text=id;action.call(id);_mark()))
func _unit_picker(callback:Callable)->void:
 var dialog:=AcceptDialog.new();dialog.title="选择单位";add_child(dialog)
 var column:=VBoxContainer.new();dialog.add_child(column)
 var search:=LineEdit.new();search.placeholder_text="搜索名称 / ID";column.add_child(search)
 var wip:=CheckBox.new();wip.text="显示 WIP";column.add_child(wip)
 var units:=ItemList.new();units.custom_minimum_size=Vector2(500,370);column.add_child(units)
 var ids:Array=[]
 var refresh_list:=func():
  units.clear();ids.clear()
  for entry in Catalog.entries:
   if not wip.button_pressed and bool(entry.get("wip",false)):continue
   if not search.text.is_empty() and not (str(entry.name)+str(entry.id)).to_lower().contains(search.text.to_lower()):continue
   ids.append(str(entry.id));units.add_item(str(entry.name)+" · "+str(entry.id))
 search.text_changed.connect(func(_value):refresh_list.call())
 wip.toggled.connect(func(_value):refresh_list.call())
 units.item_activated.connect(func(index):callback.call(ids[index]);dialog.queue_free())
 dialog.confirmed.connect(func():if not units.get_selected_items().is_empty():callback.call(ids[units.get_selected_items()[0]]);dialog.queue_free())
 dialog.canceled.connect(dialog.queue_free)
 refresh_list.call();dialog.popup_centered()
func _selector_value(parent:Node,item:Dictionary,selector_key:String,value_key:String)->void:
 var selector:=str(item.get(selector_key,"any"))
 if selector=="unit":
  _unit_field(parent,"单位",str(item.get(value_key,"")),func(v):item[value_key]=v)
 elif selector=="role":
  var roles=preload("res://scripts/core/unit_roles.gd")
  _choice(parent,"单位属性",roles.IDS,roles.LABELS,str(item.get(value_key,"normal")),func(v):item[value_key]=v)
 elif selector in ["cost","cost_min","cost_max"]:
  _number(parent,"COST",int(item.get(value_key,0)),func(v):item[value_key]=str(v))
func _objective(parent:Node,item:Dictionary,task:Dictionary)->void:
 var box:=_panel(parent,"目标 "+str(task.objectives.find(item)+1))
 _choice(box,"类型",["kill","match","progression"],["击破","对局","养成"],str(item.get("kind","kill")),func(v):item.kind=v;item.metric={"kill":"kills","match":"capture","progression":"own"}[v])
 var kind:=str(item.get("kind","kill"))
 if kind!="progression":
  _choice(box,"驾驶单位",PLAYER_TYPES,PLAYER_NAMES,str(item.get("player_unit","any")),func(v):item.player_unit=v)
  _selector_value(box,item,"player_unit","player_value")
 if kind=="kill":
  _choice(box,"武器类型",["any","machine_gun","beam_rifle","bazooka","cannon","missile","melee","sniper","grenade","other"],["任意","机枪","光束步枪","火箭筒","加农炮","导弹","格斗","狙击","手雷","其他"],str(item.get("weapon","any")),func(v):item.weapon=v)
  _choice(box,"统计方式",["kills","kills_assists","damage"],["击破","击破或助攻","累计伤害"],str(item.get("metric","kills")),func(v):item.metric=v)
  _choice(box,"目标",TARGET_TYPES,TARGET_NAMES,str(item.get("target","any")),func(v):item.target=v)
  if str(item.get("target","any")) == "building":
   item.target_value="main_base"
   box.add_child(_label("主基地",12))
  else:_selector_value(box,item,"target","target_value")
 elif kind=="match":
  _choice(box,"对局条件",["capture","win","complete"],["占领中据点","胜利","完成对局"],str(item.get("metric","capture")),func(v):item.metric=v)
 else:
  _choice(box,"养成条件",["own","mastery"],["拥有数量","练度等级"],str(item.get("metric","own")),func(v):item.metric=v)
  _choice(box,"指定单位",PLAYER_TYPES,PLAYER_NAMES,str(item.get("target","any")),func(v):item.target=v)
  _selector_value(box,item,"target","target_value")
 _number(box,"练度等级" if kind=="progression" and str(item.get("metric","own"))=="mastery" else "数量" if kind=="progression" else "数量 / 伤害",int(item.get("amount",1)),func(v):item.amount=v)
 _button(box,"删除目标",func():task.objectives.erase(item);_mark();_render())
func _reward(parent:Node,reward:Dictionary,task:Dictionary,key:String="rewards")->void:
 var box:=_panel(parent,"奖励 "+str(task.get(key,[]).find(reward)+1))
 _choice(box,"奖励类型",REWARD_TYPES,REWARD_NAMES,str(reward.get("kind","credits")),func(v):reward.kind=v)
 if str(reward.get("kind","")) in ["unit_stock","unit_unlock","technology_flag","part"]:
  if str(reward.get("kind","")) in ["unit_stock","unit_unlock"]:_unit_field(box,"单位ID",str(reward.get("id","")),func(v):reward.id=v)
  else:_field(box,"科技/零件ID",str(reward.get("id","")),func(v):reward.id=v)
 if str(reward.get("kind",""))=="technology_points":
  _choice(box,"奖励阵营",["EFSF","ZEON","AEUG"],["联邦","吉翁","阿纳海姆电子公司"],str(reward.get("faction","EFSF")),func(v):reward.faction=v)
 _number(box,"数量",int(reward.get("amount",1)),func(v):reward.amount=v)
 _button(box,"删除奖励",func():task[key].erase(reward);_mark();_render())
func _back()->void:
 if not dirty:
  get_tree().change_scene_to_file("res://scenes/developer/developer.tscn")
  return
 var dialog:=ConfirmationDialog.new();dialog.title="未保存的任务";dialog.dialog_text="存在未保存修改，放弃并返回？";add_child(dialog)
 dialog.confirmed.connect(func():get_tree().change_scene_to_file("res://scenes/developer/developer.tscn"))
 dialog.canceled.connect(dialog.queue_free);dialog.popup_centered()
func _add()->void:
 var n:=1
 while tasks.any(func(t):return str(t.get("id",""))=="task_"+str(n)):n+=1
 tasks.append({"id":"task_"+str(n),"faction":faction_filter if faction_filter!="all" else "EFSF","title":"新任务","description":"","trust_level":1,"accept_rewards":[],"objectives":[],"rewards":[],"modes":[],"secondary_modes":[],"submodes":[],"matchups":[],"factions":[],"eras":[],"requires":[]})
 selected=tasks.size()-1;_mark();_render()
func _delete()->void:
 if selected<0:return
 tasks.remove_at(selected);selected=mini(selected,tasks.size()-1);_mark();_render()
func _task_error(task:Dictionary)->String:
 var id:=str(task.get("id",""))
 if not Modes.has_matching_path(task):return id+" 模式与阵营对阵条件无法同时满足"
 if task.get("objectives",[]).is_empty():
  return id+" 至少需要一个目标"
 for objective in task.objectives:
  if int(objective.get("amount",0)) <= 0:
   return id+" 目标数量必须大于0"
 for reward in task.get("rewards",[])+task.get("accept_rewards",[]):
  if int(reward.get("amount",0)) < 0:
   return id+" 奖励数量无效"
  if str(reward.get("kind","")) in ["unit_stock","unit_unlock"] and not Catalog.index.has(str(reward.get("id",""))):
   return id+" 奖励单位不存在"
 return ""

func _prerequisite_error(task:Dictionary,ids:Dictionary)->String:
 var pending:Array=task.get("requires",[]).duplicate()
 for prerequisite in pending:
  if not ids.has(str(prerequisite)) or str(prerequisite)==str(task.id):
   return "前置任务不存在或指向自身"
 if int(task.get("trust_level",1))<1 or int(task.get("trust_level",1))>3:
  return "信赖等级必须为 1 至 3"
 var seen:Dictionary={}
 while not pending.is_empty():
  var prerequisite_id:=str(pending.pop_back())
  if prerequisite_id==str(task.id):
   return "前置任务形成循环"
  if not ids.has(prerequisite_id):
   return "前置任务不存在或指向自身"
  if seen.has(prerequisite_id):continue
  seen[prerequisite_id]=true
  pending.append_array(ids[prerequisite_id].get("requires",[]))
 return ""

func _save()->void:
 var ids:Dictionary={}
 for task in tasks:
  var id:=str(task.get("id",""))
  if id.is_empty() or ids.has(id):
   notice.text="保存失败：ID不能为空或重复";return
  var problem:=_task_error(task)
  if not problem.is_empty():
   notice.text="保存失败："+problem;return
  ids[id]=task
 for task in tasks:
  var problem:=_prerequisite_error(task,ids)
  if not problem.is_empty():
   notice.text="保存失败："+problem;return
 var file:=FileAccess.open(save_path,FileAccess.WRITE)
 if file==null:notice.text="保存失败";return
 file.store_string(JSON.stringify(tasks,"\t"));file.close();TaskCatalog.reload();dirty=false;notice.text="已保存 · data/tasks.json"
