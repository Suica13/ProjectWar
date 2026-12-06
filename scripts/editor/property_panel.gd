extends VBoxContainer
signal before_change
signal changed
signal asset_requested(path:Array)
signal selection_changed(path:Array)
var value
var selected_path:Array=[]
var hidden_keys:Array=[]
var tree:Tree
var field_name:LineEdit
var field_type:OptionButton
var editor:HBoxContainer
var hint:Label
const LABELS={"name":"名称","description":"描述","icon":"图标","tags":"阵营 / 年代标签","unitTags":"单位标签","stats":"属性","hp":"耐久","cost":"COST","defenses":"抗性","percent":"百分比","flat":"固定减伤","abilities":"技能","skeleton":"骨架节点","layers":"贴图层","materials":"材质","texture":"贴图键","bone":"骨架节点","order":"绘制顺序","offset":"偏移","visibleWhen":"显隐条件","hidden":"始终隐藏","tuning":"武器参数","interval":"发射间隔","range":"射程","speed":"速度","damage":"伤害","damageComponents":"伤害构成","magazine":"弹匣容量","reload":"装填时间","main_slots":"主武器槽","secondary_slots":"副武器槽","main_options":"主槽候选规则","secondary_options":"副槽候选规则","default_main":"默认主武器","default_secondary":"默认副武器","boundEquipment":"绑定装备条件","duration":"时长","curves":"动画轨道","form":"系统形态覆盖","transformed":"变形后配置","shield":"盾牌","mobility":"机动","boostCapacity":"推进器容量","duel":"战斗参数","attackBonuses":"攻击加成","$ref":"通用资源引用","overrides":"本单位覆盖","requiredParts":"部件依赖","animationOverrides":"动画覆盖"}
func _ready():
 size_flags_horizontal=Control.SIZE_EXPAND_FILL;size_flags_vertical=Control.SIZE_EXPAND_FILL
 var tools=HBoxContainer.new();add_child(tools)
 field_name=LineEdit.new();field_name.placeholder_text="新增字段名 / 数组留空";field_name.size_flags_horizontal=Control.SIZE_EXPAND_FILL;tools.add_child(field_name)
 field_type=OptionButton.new();tools.add_child(field_type)
 for name in ["文本","数值","布尔","对象","数组"]:field_type.add_item(name)
 button(tools,"添加",add_value);button(tools,"复制",duplicate_selected);button(tools,"删除",remove_selected)
 tree=Tree.new();tree.columns=2;tree.hide_root=false;tree.size_flags_vertical=Control.SIZE_EXPAND_FILL;tree.set_column_title(0,"字段 / 节点");tree.set_column_title(1,"当前值");tree.column_titles_visible=true;add_child(tree)
 tree.item_selected.connect(select_item)
 tree.item_collapsed.connect(expand_item)
 hint=Label.new();hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;add_child(hint)
 editor=HBoxContainer.new();add_child(editor)
func button(parent:Node,text:String,callback:Callable):
 var b=Button.new();b.text=text;b.pressed.connect(callback);parent.add_child(b);return b
func bind(data):
 value=data;selected_path=[];rebuild()
func at(path:Array):
 var result=value
 for key in path:
  if result is Dictionary and not result.has(key):return null
  if result is Array and (int(key)<0 or int(key)>=result.size()):return null
  result=result[key]
 return result
func replace(path:Array,new_value):
 before_change.emit()
 if path.is_empty():value=new_value
 else:at(path.slice(0,-1))[path[-1]]=new_value
 changed.emit();rebuild()
func rebuild():
 if tree==null:return
 var restore=selected_path.duplicate()
 tree.clear();var root=tree.create_item();root.set_text(0,"当前分页");root.set_metadata(0,[])
 append_children(root,value,[],0)
 var target=root
 for key in restore:
  target.collapsed=false;expand_item(target)
  var found:TreeItem=null
  for item in target.get_children():
   var path=item.get_metadata(0)
   if path is Array and not path.is_empty() and path[-1]==key:found=item;break
  if found==null:break
  target=found
 target.select(0);select_item()
func append_children(parent:TreeItem,item,path:Array,depth:int):
 if depth>15:return
 var keys=item.keys() if item is Dictionary else range(item.size()) if item is Array else []
 for key in keys:
  if path.is_empty() and key in hidden_keys:continue
  var child=tree.create_item(parent);var child_path=path+[key];var val=item[key]
  child.set_metadata(0,child_path)
  var title=str(key)
  if val is Dictionary and (val.has("name") or val.has("id")):title+=" · "+str(val.get("name",val.get("id")))
  child.set_text(0,str(LABELS.get(str(key),title)))
  child.set_tooltip_text(0,str(key))
  child.set_text(1,("对象 · %d 项" % val.size()) if val is Dictionary else ("列表 · %d 项" % val.size()) if val is Array else str(val))
  if val is Dictionary or val is Array:
   child.collapsed=true
   if not val.is_empty():
    var stub=tree.create_item(child);stub.set_metadata(0,null);stub.set_text(0,"展开加载…")
func select_item():
 if tree.get_selected()==null:return
 if tree.get_selected().get_metadata(0)==null:return
 selected_path=tree.get_selected().get_metadata(0)
 for child in editor.get_children():child.queue_free()
 var data=at(selected_path)
 hint.text=" / ".join(selected_path.map(func(key):return str(key)))+"  · 对象可展开编辑；数组索引从 0 开始"
 if data is bool:
  var toggle=CheckButton.new();toggle.text="启用";toggle.button_pressed=data;editor.add_child(toggle);toggle.toggled.connect(func(v):replace(selected_path,v))
 elif data is int or data is float:
  var number=SpinBox.new();number.min_value=-100000000;number.max_value=100000000;number.step=0.01;number.allow_greater=true;number.allow_lesser=true;number.value=float(data);number.size_flags_horizontal=Control.SIZE_EXPAND_FILL;editor.add_child(number)
  button(editor,"应用数值",func():replace(selected_path,number.value))
 elif data is String or data==null:
  var text=TextEdit.new();text.custom_minimum_size.y=80;text.size_flags_horizontal=Control.SIZE_EXPAND_FILL;text.text=str(data) if data!=null else "";editor.add_child(text)
  button(editor,"应用文本",func():replace(selected_path,text.text))
  button(editor,"选择资源…",func():asset_requested.emit(selected_path))
 selection_changed.emit(selected_path)
func add_value():
 var target=at(selected_path)
 if not (target is Dictionary or target is Array):target=at(selected_path.slice(0,-1))
 if not (target is Dictionary or target is Array):return
 var key=field_name.text.strip_edges()
 if target is Dictionary and (key.is_empty() or target.has(key)):hint.text="填写不重复的字段名";return
 var initial=["",0.0,false,{},[]][field_type.selected]
 before_change.emit()
 if target is Dictionary:target[key]=initial
 else:target.append(initial)
 changed.emit();rebuild()
func duplicate_selected():
 if selected_path.is_empty():return
 var parent=at(selected_path.slice(0,-1));var current=at(selected_path)
 before_change.emit()
 var copy=preload("res://scripts/core/authored_catalog.gd").duplicate_value(current)
 if parent is Array:parent.insert(int(selected_path[-1])+1,copy)
 else:
  var key=str(selected_path[-1])+"_copy"
  while parent.has(key):key+="_copy"
  parent[key]=copy
 changed.emit();rebuild()
func remove_selected():
 if selected_path.is_empty():return
 before_change.emit();var parent=at(selected_path.slice(0,-1))
 if parent is Array:parent.remove_at(int(selected_path[-1]))
 else:parent.erase(selected_path[-1])
 selected_path=[];changed.emit();rebuild()

func expand_item(item:TreeItem):
 if item.collapsed:return
 var child=item.get_first_child()
 if child!=null and child.get_metadata(0)==null:
  child.free();var path:Array=item.get_metadata(0);append_children(item,at(path),path,0)
