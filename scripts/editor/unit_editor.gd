extends Control
const Store=preload("res://scripts/core/authored_catalog.gd")
const Panels=preload("res://scripts/editor/property_panel.gd")
var document:Dictionary={}
var variant_index:=0
var history:Array=[]
var future:Array=[]
var dirty:=false
var shared_path:=""
var category:=0
var page_root:Array=[]
var filter:LineEdit
var units:ItemList
var library:ItemList
var panel
var preview
var status:Label
var kits:OptionButton
var clips:OptionButton
var forms:OptionButton
var weapons:OptionButton
var timeline:HSlider
var bone:OptionButton
var channel:OptionButton
var key_value:SpinBox
var asset_picker:FileDialog
var save_dialog:ConfirmationDialog
var name_input:LineEdit
var pending_action:=""
var pending_asset:Array=[]
var current_id:=""
var refresh_pending:=false
var tab_names=["单位属性","骨架节点","贴图 / 显隐","材质 / 图标","武器库","盾牌库","技能","槽位 / 绑定","动画","形态 / 爆甲","音效 / 演出","配置元数据"]
func _ready():
 filter=$Layout/Body/Library/Filter;units=$Layout/Body/Library/Units;library=$Layout/Body/Library/Shared
 status=$Layout/Status;kits=$Layout/Toolbar/Kits;clips=$Layout/Body/Stage/Playback/Clips;weapons=$Layout/Body/Stage/Playback/Weapons
 forms=$Layout/Body/Stage/Forms;timeline=$Layout/Body/Stage/Timeline
 bone=$Layout/Body/Stage/Keys/Bone;channel=$Layout/Body/Stage/Keys/Channel;key_value=$Layout/Body/Stage/Keys/Value
 preview=$Layout/Body/Stage/Preview
 preview.bone_selected.connect(func(name):
  for i in range(bone.item_count):
   if bone.get_item_text(i)==name:bone.select(i);break)
 preview.bone_moved.connect(func(name,offset):
  if not shared_path.is_empty():return
  record();var b:Dictionary=variant().unit.skeleton[name];b.x=float(b.get("x",0))+offset.x;b.y=float(b.get("y",0))+offset.y;changed();show_page())
 panel=Panels.new();$Layout/Body/Inspector.add_child(panel)
 var tabs=$Layout/Categories
 for title in tab_names:tabs.add_tab(title)
 tabs.tab_changed.connect(func(index):category=index;show_page())
 filter.text_changed.connect(func(_text):refresh_lists());units.item_selected.connect(select_unit);library.item_activated.connect(select_shared)
 kits.item_selected.connect(func(index):variant_index=index;refill();show_page();refresh_preview())
 forms.item_selected.connect(func(_index):refresh_preview())
 clips.item_selected.connect(func(_index):preview.clip=clips.get_item_text(clips.selected);preview.time=0;timeline.max_value=maxf(0.01,float(document.get("animations",{}).get(preview.clip,{}).get("duration",1))))
 weapons.item_selected.connect(func(index):preview.visual.weapon_slot=index;preview.pose())
 timeline.value_changed.connect(func(value):preview.time=value;preview.pose())
 $Layout/Body/Stage/Playback/Play.toggled.connect(func(value):preview.playing=value)
 $Layout/Body/Stage/Playback/Bones.toggled.connect(func(value):preview.show_bones=value)
 bone.item_selected.connect(func(_index):preview.selected_bone=bone.get_item_text(bone.selected))
 for property in ["x","y","dir","height"]:channel.add_item(property)
 $Layout/Body/Stage/Keys/Insert.pressed.connect(insert_key)
 $Layout/Body/Stage/Keys/Remove.pressed.connect(remove_key)
 panel.before_change.connect(record)
 panel.changed.connect(changed)
 panel.asset_requested.connect(choose_asset)
 panel.selection_changed.connect(func(path):
  if category==1 and not path.is_empty():preview.selected_bone=str(path[0]))
 $Layout/Toolbar/Save.pressed.connect(save_document)
 $Layout/Toolbar/New.pressed.connect(func():ask_name("blank","创建空白单位 ID"))
 $Layout/Toolbar/Clone.pressed.connect(func():ask_name("clone","另存为新单位 ID"))
 $Layout/Toolbar/Undo.pressed.connect(undo)
 $Layout/Toolbar/Redo.pressed.connect(redo)
 $Layout/Toolbar/Validate.pressed.connect(validate_document)
 $Layout/Toolbar/Reload.pressed.connect(func():if not current_id.is_empty():confirm_discard(func():load_unit(current_id)))
 $Layout/LibraryTools/Publish.pressed.connect(func():ask_name("publish","通用资源 ID（选中武器 / 盾牌 / 技能对象）"))
 $Layout/LibraryTools/Link.pressed.connect(link_shared)
 $Layout/LibraryTools/Detach.pressed.connect(detach_shared)
 $Layout/LibraryTools/AddWeapon.pressed.connect(add_weapon)
 $Layout/LibraryTools/AddSkill.pressed.connect(add_skill)
 $Layout/LibraryTools/AddShield.pressed.connect(add_shield)
 $Layout/LibraryTools/AddKit.pressed.connect(func():ask_name("kit","新增装备配置 ID"))
 $Layout/Body/Stage/States/Attack.toggled.connect(func(value):preview.attacking=value)
 $Layout/Body/Stage/States/Shield.toggled.connect(func(value):preview.visual.shield_visible=value)
 $Layout/Body/Stage/States/Moving.toggled.connect(func(value):preview.visual.moving=value)
 $Layout/Body/Stage/States/Boost.toggled.connect(func(value):preview.visual.boosting=value)
 $Layout/LibraryTools/AddBone.pressed.connect(func():ask_name("bone","新骨架节点名"))
 $Layout/LibraryTools/AddLayer.pressed.connect(func():ask_name("layer","新贴图层名称"))
 $Layout/LibraryTools/AddArmor.pressed.connect(add_armor)
 $Layout/LibraryTools/AddForm.pressed.connect(add_form)
 $Layout/LibraryTools/AddAnimation.pressed.connect(func():ask_name("animation","新动画 ID"))
 asset_picker=FileDialog.new();asset_picker.access=FileDialog.ACCESS_FILESYSTEM;asset_picker.file_mode=FileDialog.FILE_MODE_OPEN_FILE;asset_picker.filters=PackedStringArray(["*.png,*.webp,*.jpg;贴图","*.ogg,*.wav;音效"]);asset_picker.size=Vector2i(1000,700);add_child(asset_picker);asset_picker.file_selected.connect(import_asset)
 save_dialog=ConfirmationDialog.new();name_input=LineEdit.new();name_input.custom_minimum_size=Vector2(460,44);save_dialog.add_child(name_input);add_child(save_dialog);save_dialog.confirmed.connect(named_action)
 get_tree().auto_accept_quit=false;refresh_lists();load_unit("RGM_79")
func _notification(what):
 if what==NOTIFICATION_WM_CLOSE_REQUEST:confirm_discard(func():get_tree().quit())
func _process(_delta):
 if preview!=null and preview.playing:timeline.set_value_no_signal(fmod(preview.time,maxf(0.01,timeline.max_value)))
func _unhandled_key_input(event):
 if not event is InputEventKey or not event.pressed or event.echo:return
 if event.ctrl_pressed and event.keycode==KEY_S:save_document();accept_event()
 elif event.ctrl_pressed and event.keycode==KEY_Z:undo();accept_event()
 elif event.ctrl_pressed and event.keycode==KEY_Y:redo();accept_event()
func confirm_discard(action:Callable):
 if not dirty:action.call();return
 var dialog=ConfirmationDialog.new();dialog.dialog_text="有未保存修改，确定放弃吗？";add_child(dialog)
 dialog.confirmed.connect(func():dialog.queue_free();action.call());dialog.canceled.connect(dialog.queue_free);dialog.popup_centered()
func refresh_lists():
 units.clear();library.clear()
 for entry in Catalog.entries:
  if not filter.text.is_empty() and not filter.text.to_lower() in (str(entry.id)+str(entry.name)).to_lower():continue
  units.add_item(str(entry.name)+"  ["+str(entry.id)+"]");units.set_item_metadata(units.item_count-1,entry.id)
 for type in ["weapons","shields","skills"]:
  for path in Store.files(Store.ROOT+"/library/"+type):
   library.add_item(type+" / "+path.get_file().get_basename());library.set_item_metadata(library.item_count-1,path)
func select_unit(index):
 var id=str(units.get_item_metadata(index));confirm_discard(func():load_unit(id))
func load_unit(id:String):
 current_id=id;shared_path="";document=Store.read(Catalog.index[id].file).duplicate(true);variant_index=0;history.clear();future.clear();dirty=false
 refill();show_page();refresh_preview();status.text="已加载 "+id+" · 保存为独立覆盖数据，原始导入文件保留"
func select_shared(index):
 var path=str(library.get_item_metadata(index));confirm_discard(func():
  shared_path=path;document=Store.read(path);history.clear();future.clear();dirty=false;show_page();status.text="编辑通用资源："+path)
func variant()->Dictionary:return document.variants[variant_index]
func refill():
 kits.clear();clips.clear();bone.clear();forms.clear();forms.add_item("基础形态")
 if not document.has("variants"):return
 for v in document.variants:kits.add_item(str(v.get("name",v.id)))
 kits.select(variant_index)
 for name in document.get("animations",{}):clips.add_item(name)
 for name in variant().unit.skeleton:bone.add_item(name)
 if variant().has("transformed"):forms.add_item("变形形态")
 for ability in Store.resolve(variant().unit.get("abilities",[])):
  if ability.get("form",{}) is Dictionary and not ability.get("form",{}).is_empty():forms.add_item("系统 / "+str(ability.get("name",ability.get("id"))));forms.set_item_metadata(forms.item_count-1,ability)
func show_page():
 for node in ["AddWeapon","AddSkill","AddShield","AddBone","AddLayer","AddArmor","AddForm","AddAnimation","AddKit","Publish","Link","Detach"]:$Layout/LibraryTools.get_node(node).disabled=not shared_path.is_empty()
 $Layout/Body/Stage/Keys/Insert.disabled=not shared_path.is_empty();$Layout/Body/Stage/Keys/Remove.disabled=not shared_path.is_empty()
 panel.hidden_keys=["materials","skeleton","sourceSkeleton","layers","animations","weapons","weaponKits","abilities","skills","abilityOptions","deferredWeapons"] if category==0 and shared_path.is_empty() else []
 if not shared_path.is_empty():page_root=[];panel.bind(document);return
 var v=variant();var base:Array=["variants",variant_index]
 match category:
  0:page_root=base+["unit"]
  1:page_root=base+["unit","skeleton"]
  2:page_root=base+["loadout","layers"] if v.has("loadout") else base+["unit","layers"]
  3:page_root=base+["unit","materials"]
  4:page_root=base+["weapons"]
  5:
   if v.has("loadout"):page_root=base+["loadout","shields"]
   else:page_root=base+["unit","shield"]
  6:page_root=base+["unit","abilities"]
  7:
   if not v.has("loadout"):page_root=base
   else:page_root=base+["loadout"]
  8:page_root=["animations"]
  9:page_root=base+["transformed"] if v.has("transformed") else base+["unit","abilities"]
  10:
   page_root=[];panel.hidden_keys=document.keys().filter(func(key):return not key in ["audio","presentation","runtimeAnimations"])
  11:
   page_root=base;panel.hidden_keys=["unit","weapons","loadout","transformed"]
 panel.bind(document_at(page_root))
func document_at(path:Array):
 var value=document
 for key in path:value=value[key]
 return value
func record():
 history.append(document.duplicate(true));if history.size()>24:history.pop_front()
 future.clear()
func changed():
 dirty=true
 if shared_path.is_empty() and category==2 and variant().has("loadout"):variant().unit.layers=variant().loadout.layers.duplicate(true)
 status.text="未保存 · "+current_id if shared_path.is_empty() else "未保存通用资源 · "+shared_path
 if not refresh_pending:refresh_pending=true;call_deferred("refresh_preview")
func undo():
 if history.is_empty():return
 future.append(document.duplicate(true));document=history.pop_back();dirty=true;refill();show_page();refresh_preview()
func redo():
 if future.is_empty():return
 history.append(document.duplicate(true));document=future.pop_back();dirty=true;refill();show_page();refresh_preview()
func refresh_preview():
 refresh_pending=false
 if not shared_path.is_empty() or document.is_empty():return
 var resolved:Dictionary=Store.resolve(document);var v:Dictionary=resolved.variants[variant_index]
 var transformed=forms.selected>0 and forms.get_item_text(forms.selected)=="变形形态"
 var errors=Store.validate(document)
 if not errors.is_empty():status.text="预览暂停："+str(errors[0]);return
 var model=preload("res://scripts/core/loadout_builder.gd").build(v,{"transformed":transformed})
 preload("res://scripts/core/weapon_balance.gd").apply(model)
 model.animations=resolved.animations;model.runtimeAnimations=resolved.runtimeAnimations;model.presentation=resolved.presentation;model.audio=resolved.audio
 if forms.selected>0 and forms.get_item_metadata(forms.selected) is Dictionary:model=preload("res://scripts/core/unit_form.gd").apply(model,forms.get_item_metadata(forms.selected).form)
 preview.set_model(model);weapons.clear()
 for w in model.weapons:weapons.add_item(str(w.get("name",w.get("id","武器"))))
 if clips.item_count>0:preview.clip=clips.get_item_text(clips.selected);timeline.max_value=maxf(0.01,float(resolved.animations[preview.clip].duration))
func validate_document():
 var errors:Array[String]=Store.validate(document) if shared_path.is_empty() else []
 if not shared_path.is_empty():
  Store.check_refs(document,errors,[])
  var resolved=Store.resolve(document)
  if shared_path.contains("/weapons/") and str(resolved.get("id","")).is_empty():errors.append("武器必须有 ID")
  if shared_path.contains("/skills/") and (str(resolved.get("id","")).is_empty() or str(resolved.get("type","")).is_empty()):errors.append("技能必须有 ID 和 type")
  if shared_path.contains("/shields/") and float(resolved.get("hp",0))<=0:errors.append("盾牌耐久必须大于零")
 status.text="校验通过" if errors.is_empty() else "校验失败："+"；".join(errors.slice(0,8))
 return errors.is_empty()
func save_document():
 if not validate_document():return
 var path=shared_path if not shared_path.is_empty() else Store.ROOT+"/units/"+str(document.id)+".json"
 var result=Store.save(path,document)
 if result!=OK:status.text="保存失败："+error_string(result);return
 dirty=false;Catalog.reload_authored();refresh_lists();status.text="已保存："+path+" · 已刷新游戏目录；旧文件备份为 .bak"
func ask_name(action:String,title:String):
 pending_action=action;save_dialog.title=title;name_input.text="";save_dialog.popup_centered(Vector2i(520,140));name_input.grab_focus()
func named_action():
 var id=name_input.text.strip_edges()
 if not Store.valid_id(id):status.text="ID 只能使用英文、数字、下划线、短横线";return
 if pending_action in ["clone","blank"]:
  if Catalog.index.has(id) or FileAccess.file_exists(Store.ROOT+"/units/"+id+".json"):status.text="单位 ID 已存在";return
  if not shared_path.is_empty():status.text="请先选择一个单位";return
  record();document=document.duplicate(true);document.id=id;current_id=id;shared_path=""
  for v in document.variants:
   v.unit.id=id;v.unit.name=id;v.unit.wip=false;v.unit.balanceSource="authored"
  if pending_action=="blank":
   document.variants=[document.variants[variant_index]];variant_index=0;var v=variant();v.id="default";v.name="默认配置";v.erase("loadout");v.erase("transformed")
   v.unit.layers=[];v.unit.materials={"icon":"res://icon.svg","textures":{}};v.unit.abilities=[];v.skills=[];v.exhausts=[]
   v.weapons=[Store.resolve(v.weapons[0])];v.weapons[0].id=id+"_weapon";v.weapons[0].name="新武器";v.main_slots=[0];v.secondary_slots=[];ensure_loadout(v)
  changed();refill();show_page();refresh_preview()
 elif pending_action=="kit":
  if document.variants.any(func(v):return v.id==id):status.text="配置 ID 已存在";return
  record();var v=variant().duplicate(true);v.id=id;v.name=id;document.variants.append(v);variant_index=document.variants.size()-1;changed();refill();category=11;$Layout/Categories.current_tab=11;show_page()
 elif pending_action=="animation":
  if document.animations.has(id):status.text="动画 ID 已存在";return
  record();document.animations[id]={"duration":1.0,"curves":{}};changed();refill();category=8;$Layout/Categories.current_tab=8;show_page()
 elif pending_action=="bone":
  if variant().unit.skeleton.has(id):status.text="节点已存在";return
  record();variant().unit.skeleton[id]={"x":0.0,"y":0.0};changed();refill();category=1;$Layout/Categories.current_tab=1;show_page()
 elif pending_action=="layer":
  record();var layer={"name":id,"bone":variant().unit.skeleton.keys()[0],"texture":id,"order":0,"offset":{"x":0.0,"y":0.0},"scale":1.0,"alpha":1.0,"hidden":false,"visibleWhen":{}}
  variant().unit.materials.textures[id]="res://icon.svg";variant().unit.layers.append(layer)
  if variant().has("loadout"):variant().loadout.layers.append(layer.duplicate(true))
  changed();category=2;$Layout/Categories.current_tab=2;show_page()
 elif pending_action=="publish":publish_shared(id)
func asset_destination(source:String)->String:
 return Store.ROOT+"/assets/"+source.get_file().get_basename().validate_filename()+"_"+FileAccess.get_sha256(source).substr(0,10)+"."+source.get_extension().to_lower()
func choose_asset(path:Array):pending_asset=page_root+path;asset_picker.popup_centered()
func import_asset(source:String):
 var target=asset_destination(source);DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(target.get_base_dir()))
 var result=DirAccess.copy_absolute(source,ProjectSettings.globalize_path(target))
 if result!=OK:status.text="导入失败："+error_string(result);return
 record();document_at(pending_asset.slice(0,-1))[pending_asset[-1]]=target;changed();show_page()
func insert_key():
 if clips.item_count==0 or bone.item_count==0 or not shared_path.is_empty():return
 record();var name=clips.get_item_text(clips.selected);var clip:Dictionary=document.animations[name];var b=bone.get_item_text(bone.selected);var key=channel.get_item_text(channel.selected)
 if not clip.curves.has(b):clip.curves[b]={}
 var points:Array=clip.curves[b].get(key,[]);points=points.filter(func(p):return absf(float(p[0])-timeline.value)>0.0001);points.append([timeline.value,key_value.value]);points.sort_custom(func(a,c):return float(a[0])<float(c[0]));clip.curves[b][key]=points
 changed();if category==8:show_page()
func remove_key():
 if clips.item_count==0 or bone.item_count==0:return
 var clip:Dictionary=document.animations[clips.get_item_text(clips.selected)];var b=bone.get_item_text(bone.selected);var key=channel.get_item_text(channel.selected)
 if not clip.curves.get(b,{}).has(key):return
 record();clip.curves[b][key]=clip.curves[b][key].filter(func(p):return absf(float(p[0])-timeline.value)>0.0001);changed();if category==8:show_page()
func add_weapon():
 if not shared_path.is_empty():return
 record();var v=variant();var copy:Dictionary=Store.resolve(v.weapons[0]);copy.id=str(copy.id)+"_copy_"+str(v.weapons.size());copy.name="新武器";v.weapons.append(copy)
 if v.has("loadout"):
  v.loadout.library[copy.id]={"index":v.weapons.size()-1,"portable":true,"replaceable":true,"layers":[],"bindings":[]}
  for options in v.loadout.main_options:options.append(v.weapons.size()-1)
 changed();category=4;$Layout/Categories.current_tab=4;show_page();refresh_preview()
func add_skill():
 if not shared_path.is_empty():return
 record();variant().unit.abilities.append({"id":"custom_system_"+str(variant().unit.abilities.size()),"name":"新系统","description":"","icon":"res://icon.svg","type":"overdrive","duration":30.0,"cooldown":60.0,"chargeSeconds":1.0,"speedMultiplier":1.0,"form":{"unit":{},"textures":{},"layers":[]}});changed();refill();category=6;$Layout/Categories.current_tab=6;show_page()
func add_form():
 if not shared_path.is_empty():return
 record();var v=variant()
 if not v.has("transformed"):
  v.transformed={"unit":v.unit.duplicate(true),"weapons":v.weapons.duplicate(true),"main_slots":v.main_slots.duplicate(),"secondary_slots":v.secondary_slots.duplicate(),"skills":v.skills.duplicate(true),"exhausts":v.exhausts.duplicate(true)}
  if not v.unit.abilities.any(func(a):return a.get("type")=="transform"):v.unit.abilities.append({"id":"custom_transform","type":"transform","name":"变形","cooldown":0.5})
 v.transformed.unit.abilities=v.unit.abilities.duplicate(true)
 changed();refill();category=9;$Layout/Categories.current_tab=9;show_page()
func shared_kind()->String:return "weapons" if category==4 else "shields" if category==5 else "skills" if category==6 else ""
func publish_shared(id:String):
 var kind=shared_kind();var selected=panel.at(panel.selected_path)
 if kind.is_empty() or not selected is Dictionary or panel.selected_path.size()!=1:status.text="请在武器 / 盾牌 / 技能分页选择一个完整对象";return
 var path=Store.ROOT+"/library/"+kind+"/"+id+".json"
 if FileAccess.file_exists(path):status.text="通用资源 ID 已存在，请在左侧资源库编辑";return
 var result=Store.save(path,Store.resolve(selected))
 if result!=OK:status.text=error_string(result);return
 panel.replace(panel.selected_path,{"$ref":kind+"/"+id,"overrides":{}});refresh_lists()
func link_shared():
 if library.get_selected_items().is_empty():status.text="先在左侧选择通用资源，再选择要替换的对象";return
 var path=str(library.get_item_metadata(library.get_selected_items()[0]));var kind=shared_kind()
 if kind.is_empty() or not path.contains("/"+kind+"/") or panel.selected_path.size()!=1:status.text="请选择同类型的完整对象";return
 panel.replace(panel.selected_path,{"$ref":kind+"/"+path.get_file().get_basename(),"overrides":{}})
func detach_shared():
 var selected=panel.at(panel.selected_path)
 if selected is Dictionary and selected.has("$ref"):panel.replace(panel.selected_path,Store.resolve(selected))

func add_shield():
 if not shared_path.is_empty():return
 var v=variant()
 ensure_loadout(v)
 record();var id="custom_shield_"+str(v.loadout.shields.size())
 v.loadout.shields[id]={"id":id,"name":"新盾牌","hp":5000.0,"art":"res://icon.svg","costIncrement":0.0,"bindings":[],"defenses":{"shell":{"percent":0,"flat":0},"beam":{"percent":0,"flat":0},"melee":{"percent":0,"flat":0}},"layer":{"name":"EquippedShield","bone":"LeftArm" if v.unit.skeleton.has("LeftArm") else v.unit.skeleton.keys()[0],"texture":"Shield_"+id,"order":10,"offset":{"x":0,"y":0}}}
 changed();category=5;$Layout/Categories.current_tab=5;show_page()
func add_armor():
 if not shared_path.is_empty():return
 add_skill()
 var ability:Dictionary=variant().unit.abilities[-1];ability.name="爆甲 / 永久形态";ability.permanent=true;ability.duration=0.5
 changed();refill();show_page()

func ensure_loadout(v:Dictionary):
 if v.has("loadout"):return
 var entries={}
 for i in range(v.weapons.size()):entries[str(Store.resolve(v.weapons[i]).id)]={"index":i,"portable":true,"replaceable":true,"layers":[],"bindings":[]}
 v.loadout={"library":entries,"layers":v.unit.layers.duplicate(true),"groups":[],"shields":{},"default_shield":"","default_main":v.main_slots.duplicate(),"default_secondary":v.secondary_slots.duplicate(),"actions":[],"main_options":v.main_slots.map(func(i):return [i]),"secondary_options":v.secondary_slots.map(func(i):return [i])}
