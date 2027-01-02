extends Node
signal loaded
signal changed
const Store=preload("res://scripts/core/authored_catalog.gd")
const Armory=preload("res://scripts/core/shared_armory.gd")
const Launcher=preload("res://scripts/core/launcher_rules.gd")
const Loadouts=preload("res://scripts/core/loadout_builder.gd")
const FormDraft=preload("res://scripts/developer/form_draft.gd")
const CATEGORIES={"machine_gun":"机枪","he_machine_gun":"榴弹机枪","beam_gun":"光束枪 / 喷枪","beam_rifle":"光束步枪","beam_shotgun":"光束霰弹枪","shell_shotgun":"实弹霰弹枪","sniper":"狙击武器","bazooka":"火箭筒","cannon":"加农炮","mortar":"迫击炮","missile":"导弹","grenade":"手榴弹","bomb":"炸弹","melee":"格斗武器","mobility":"特殊武装","shell":"其他实弹","nuke":"核武器","other":"其他"}
const UNIT_TYPES={"all":"全部单位","mech":"机动战士 / MA","tank":"坦克 / 履带车辆","fixed_tank":"固定武装车辆","aircraft":"飞机","ship":"舰船","hover":"气垫单位","other":"其他单位"}
var documents:Dictionary={}
var dirty_units:Dictionary={}
var weapon_templates:Dictionary={}
var weapon_users:Dictionary={}
var weapon_changes:Dictionary={}
var shield_changes:Dictionary={}
const SHIELD_FOLDER="res://data/library/shields/"
var bullet_changes:Dictionary={}
var skill_templates:Dictionary={}
var unit_types:Dictionary={}
var picker_units:Dictionary={}
var weapon_visuals:Dictionary={}
var current_unit:="RGM_79"
var kit_index:=0
var active_form:=""
var form_edit:Dictionary={}
var system_draft:FormDraft
var selected_weapon:=""
var status:Label
var ready_catalog=false
var slot_selected={}
var slot_default=""
var slot_context={}
func _ready():
 status=Label.new();add_child(status)
 call_deferred("index_catalog")
func render_unit():changed.emit()
func refresh_units():
 for id in documents:picker_units[id]=unit_picker_metadata(documents[id])
func unit_picker_metadata(data:Dictionary)->Dictionary:
 var v=preload("res://scripts/core/default_kit.gd").select(data);var u=v.unit
 var original=preload("res://scripts/ui/unit_statistics.gd").menu_data().units.get(str(data.id),{})
 return {"wip":bool(u.get("wip",false)),"role":u.get("combatRole",original.get("role","general")),"labels":u.get("tags",[])+u.get("unitTags",[]),"adaptability":u.stats.get("adaptability",{}),"cost":int(u.stats.cost)+int(v.cost)}
func picker_metadata(id:String)->Dictionary:
 return unit_picker_metadata(documents[id]) if documents.has(id) else picker_units.get(id,{})
func refresh_weapons():pass
func shield_preset(id:String)->Dictionary:
 if shield_changes.has(id):return shield_changes[id].duplicate(true)
 return Store.read(SHIELD_FOLDER+id+".json")
func change_shield(id:String,field:String,value):
 if not Store.valid_id(id) or field not in ["hp","art","boostSpeedPenalty","turnSpeedPenalty"]:return
 if not shield_changes.has(id):
  var preset=shield_preset(id)
  if preset.is_empty():preset=variant().loadout.shields[id].duplicate(true)
  shield_changes[id]=preset
 shield_changes[id][field]=value
 for doc in documents.values():
  for v in doc.variants:_sync_shields(v)
 if not form_edit.is_empty():_sync_shields(form_edit)
 status.text="未保存 · 所有装备此盾牌的套件将同步更新 "+id

func _sync_shields(v:Dictionary):
 if shield_changes.is_empty():return
 var items=v.get("loadout",{}).get("shields",{}).values()
 items.append(v.get("unit",{}).get("shield",{}))
 for item in items:
  var preset=shield_changes.get(item.get("id",""),{})
  for field in ["hp","art","boostSpeedPenalty","turnSpeedPenalty"]:
   if preset.has(field):item[field]=preset[field]
 if v.has("transformed"):_sync_shields(v.transformed)
 for skill in v.get("unit",{}).get("abilities",[]):
  if skill.get("form") is Dictionary:_sync_shields(skill.form)

func load_unit(id:String):
 if not Catalog.index.has(id):return
 current_unit=id;kit_index=0;clear_form()
 if not documents.has(id):
  documents[id]=Store.resolve(Store.read(Catalog.index[id].file))
  for v in documents[id].variants:_sync_shields(v)
  for field in ["purchasePrice","purchaseMaterials"]:
   if not documents[id].has(field) and Catalog.index[id].has(field):documents[id][field]=Catalog.index[id][field]
 var default_id=str(documents[id].get("defaultKit",documents[id].variants[0].id))
 for i in range(documents[id].variants.size()):
  if str(documents[id].variants[i].id)==default_id:kit_index=i;break
 preload("res://scripts/core/developer_weapon_rules.gd").prepare(documents[id])
 ensure_loadout(variant());changed.emit()
func pending()->bool:return not shield_changes.is_empty() or not dirty_units.is_empty() or not weapon_changes.is_empty() or not bullet_changes.is_empty()
func reset():
 documents.clear();dirty_units.clear();weapon_changes.clear();bullet_changes.clear();shield_changes.clear()
 load_unit(current_unit);status.text="已取消全部未保存改动"
func preview_model(config:Dictionary={})->Dictionary:
 var v=Armory.apply(variant().duplicate(true))
 v.weapons=v.weapons.map(func(w):return Store.merge(w,weapon_changes.get(str(w.id),{})))
 var result=preload("res://scripts/core/loadout_builder.gd").build(v,config)
 preload("res://scripts/core/weapon_balance.gd").apply(result)
 result.weapons=result.weapons.map(func(w):return preload("res://scripts/core/launcher_rules.gd").normalize(Store.merge(Armory.weapon(w),weapon_changes.get(str(w.id),{}))))
 for i in range(result.weapons.size()):
  var bullet=str(result.weapons[i].get("projectile_id",""))
  if bullet_changes.has(bullet):result.weapons[i]=preload("res://scripts/core/launcher_rules.gd").normalize(Store.merge(result.weapons[i],bullet_changes[bullet]))
 var doc=documents[current_unit]
 result.animations=v.get("animations",doc.get("animations",{}))
 result.audio=Catalog.audio.duplicate(true);result.audio.merge(doc.get("audio",{}),true)
 result.presentation=Catalog.presentation.duplicate(true);result.presentation.merge(doc.get("presentation",{}),true)
 preload("res://scripts/core/weapon_visual_rules.gd").apply_animations(result)
 return result
func unit_kind(entry:Dictionary)->String:
 if unit_types.has(str(entry.id)):return unit_types[str(entry.id)]
 var vehicle=str(entry.get("vehicle","mech"))
 if vehicle in ["aircraft","ship","tank","hover"]:return vehicle
 return "mech" if vehicle in ["mech","","legged"] else "other"
# Unassigned melee weapons can have zero, one or two hand mounts.
func _index_melee_template(id:String):
 var folder="res://data/library/weapons/"+id
 weapon_templates[id]=Store.read(folder+"/weapon.json")
 if not weapon_users.has(id):weapon_users[id]=[]
 var assets={"layers":[],"textures":{}}
 for path in Store.files(folder+"/visuals"):
  var spec=Store.read(path)
  assets.layers.append(spec.layer)
  assets.textures[spec.layer.texture]=spec.texturePath
 weapon_visuals[id]=assets

func index_catalog():
 Armory.reload();weapon_templates.clear();weapon_users.clear();skill_templates.clear();weapon_visuals.clear();var count=0
 for entry in Catalog.entries:
  var data=Store.resolve(Store.read(entry.file))
  preload("res://scripts/core/developer_weapon_rules.gd").prepare(data)
  picker_units[str(entry.id)]=unit_picker_metadata(data)
  var base:Dictionary=data.variants[0].unit
  var kind=str(entry.get("vehicle","mech"))
  if base.get("abilities",[]).any(func(a):return a.id=="hover_movement"):kind="hover"
  if base.get("presentation",{}).get("movement","")=="tank" or str(base.id).begins_with("RX_75") or str(base.id) in ["RMV_1","RTX_440","Type61"]:kind="tank"
  if preload("res://scripts/core/vehicle_rig_adapter.gd").fixed_gun(base):kind="fixed_tank"
  unit_types[str(entry.id)]=kind
  var catalog_variants:Array=data.get("variants",[]).duplicate()
  for base_kit in data.get("variants",[]):
   if base_kit.has("transformed"):catalog_variants.append(Loadouts.alternate_variant(base_kit))
   for ability in base_kit.unit.get("abilities",[]):
    if ability.get("form",{}).has("weapons"):
     catalog_variants.append(preload("res://scripts/core/unit_form.gd").apply(base_kit,ability.form))
  for v in catalog_variants:
   for w in v.get("weapons",[]):
    var id=str(w.get("id",""))
    if id.is_empty():continue
    if not weapon_templates.has(id):
     weapon_templates[id]=w.duplicate(true);weapon_users[id]=[]
     var equipment=[id]
     for key in v.get("loadout",{}).get("library",{}):
      if int(v.loadout.library[key].index)==v.weapons.find(w):equipment.append(key)
     var layers=[]
     for layer in v.get("loadout",{}).get("layers",v.unit.get("layers",[])):
      if layer.get("equipmentOwners",[]).any(func(owner):return owner in equipment):layers.append(layer.duplicate(true))
     var animations={}
     var clips=[str(w.get("clip",""))]
     for combo in w.get("combos",[]):clips.append(str(combo.get("clip","")))
     for clip in clips:
      if v.get("animations",data.get("animations",{})).has(clip):animations[clip]=v.get("animations",data.animations)[clip]
     weapon_visuals[id]={"layers":layers,"textures":v.unit.materials.get("textures",{}).duplicate(true),"animations":animations}
    if not str(entry.id) in weapon_users[id]:weapon_users[id].append(str(entry.id))
   for skill in v.unit.get("abilities",[]):
    if not skill_templates.has(str(skill.id)):skill_templates[str(skill.id)]=skill.duplicate(true)
  count+=1
  if count%8==0:status.text="正在整理目录：%d / %d" % [count,Catalog.entries.size()];await get_tree().process_frame
 for id in Armory.weapons:
  if not weapon_templates.has(id) and Armory.weapons[id].has("id"):
   weapon_templates[id]=Armory.weapons[id].duplicate(true);weapon_users[id]=[];weapon_visuals[id]=Armory.weapons[id].get("editorVisuals",{})
 for id in preload("res://scripts/core/unit_weapon_mounts.gd").GENERIC_CANNONS+preload("res://scripts/core/unit_weapon_mounts.gd").GENERIC_DOUBLE_CANNONS:
  weapon_templates[id]=Store.resolve(Store.read("res://data/library/weapons/"+id+"/weapon.json"))
  weapon_visuals[id]={};weapon_users[id]=weapon_users.get(id,[])
 _index_melee_template(preload("res://scripts/developer/dual_saber_presets.gd").BLUE)
 for id in preload("res://scripts/core/melee_library.gd").MOTION_WEAPONS.values():
  _index_melee_template(id)
 ready_catalog=true;load_unit(current_unit);loaded.emit()
 status.text="目录就绪 · %d 个单位 / %d 种通用武器" % [Catalog.entries.size(),weapon_templates.size()]
func base_variant()->Dictionary:return documents[current_unit].variants[kit_index]
func variant()->Dictionary:return base_variant() if active_form.is_empty() else form_edit
func attribute_targets()->Array:return documents[current_unit].variants if active_form.is_empty() else [variant()]
func form_choices()->Dictionary:
 var result={"":"通常形态"}
 var base=base_variant()
 if base.has("transformed"):result["transformed"]="变形 / 展开后"
 for skill in base.unit.get("abilities",[]):
  if skill.get("type")!="transform" and skill.get("form") is Dictionary:
   result[str(skill.id)]=str(skill.get("name",skill.id))+" · 启动后"
 return result
func clear_form():
 active_form="";form_edit={};system_draft=null
func select_form(key:String):
 clear_form()
 var base=base_variant()
 ensure_loadout(base)
 if key.is_empty() or not form_choices().has(key):return
 if key=="transformed":
  form_edit=Loadouts.alternate_variant(base).duplicate(true)
 else:
  for skill in base.unit.abilities:
   if str(skill.id)==key:
    system_draft=FormDraft.new()
    form_edit=system_draft.open(base,skill)
    break
 if form_edit.is_empty():return
 active_form=key
 ensure_loadout(form_edit)
func swap_slots(first:String,i:int,second:String,j:int)->bool:
 var keys={"default_main":"main_slots","default_secondary":"secondary_slots"}
 if not keys.has(first) or not keys.has(second) or (first==second and i==j):return false
 var a:Array=variant()[keys[first]]
 var b:Array=variant()[keys[second]]
 if i<0 or j<0 or i>=a.size() or j>=b.size():return false
 var held=a[i];a[i]=b[j];b[j]=held
 touch_unit()
 return true
func rename_kit(kit_name:String):
 var title:=kit_name.strip_edges()
 if title.is_empty() or title==str(base_variant().get("name","")):return
 base_variant().name=title
 variant().name=title
 touch_unit();changed.emit()
func add_kit(kit_name:String):
 if kit_name.strip_edges().is_empty():return
 var variants:Array=documents[current_unit].variants
 clear_form()
 var copy=base_variant().duplicate(true);var serial=0
 var ids=variants.map(func(v):return str(v.id))
 while "kit_"+str(serial) in ids:serial+=1
 copy.id="kit_"+str(serial);copy.name=kit_name.strip_edges()
 variants.append(copy);kit_index=variants.size()-1
 ensure_loadout(copy);touch_unit();changed.emit()
func default_kit_id()->String:
 return str(preload("res://scripts/core/default_kit.gd").select(documents[current_unit]).id)
func set_default_kit():
 documents[current_unit].defaultKit=str(base_variant().id)
 touch_unit();changed.emit()
func delete_kit():
 var variants:Array=documents[current_unit].variants
 if variants.size()<=1:status.text="至少保留一个套件";return
 clear_form()
 var deleted_default=str(base_variant().id)==default_kit_id()
 variants.remove_at(kit_index);kit_index=mini(kit_index,variants.size()-1)
 if deleted_default:documents[current_unit].defaultKit=str(variants[0].id)
 touch_unit();changed.emit()
func get_value(object:Dictionary,path:Array,fallback=null):
 var value=object
 for key in path:
  if not value is Dictionary or not value.has(key):return fallback
  value=value[key]
 return value
func put(object:Dictionary,path:Array,value):
 var target=object
 for key in path.slice(0,-1):
  if not target.get(key) is Dictionary:target[key]={}
  target=target[key]
 target[path[-1]]=value
func touch_unit():
 if active_form=="transformed":
  var alternate:Dictionary=base_variant().transformed
  for field in ["unit","weapons","main_slots","secondary_slots","animations","loadout","skills","boostSpeedDelta","turnSpeedDelta"]:
   if form_edit.has(field) and (alternate.has(field) or form_edit[field]!=base_variant().get(field)):alternate[field]=form_edit[field]
 elif system_draft!=null:system_draft.commit(form_edit)
 dirty_units[current_unit]=true;status.text="未保存 · "+str(variant().unit.name)
func weapon(id:String)->Dictionary:
 var model={"unit":{"id":""},"weapons":[weapon_templates.get(id,{"id":id,"name":id})]}
 preload("res://scripts/core/weapon_balance.gd").apply(model)
 var result=Store.merge(Armory.weapon(model.weapons[0]),weapon_changes.get(id,{}))
 var bullet=str(result.get("projectile_id",""))
 if bullet_changes.has(bullet):result=Store.merge(result,bullet_changes[bullet])
 return preload("res://scripts/core/launcher_rules.gd").normalize(result)
func change_weapon(id:String,path:Array,value):
 if not weapon_changes.has(id):weapon_changes[id]={}
 put(weapon_changes[id],path,value);status.text="未保存 · 通用武器修改将应用于所有同 ID 武器："+str(weapon(id).get("name",id))
func change_damage(id:String,value:float):
 var source=weapon(id);var old=float(source.get("damage",source.get("damagePerShot",0)));var factor=value/maxf(1,old)
 change_weapon(id,["damage"],value);change_weapon(id,["damagePerShot"],value)
 for key in source.get("damageComponents",{}):change_weapon(id,["damageComponents",key],float(source.damageComponents[key])*factor)
 for profile in source.get("damageProfile",{}):
  for key in source.damageProfile[profile].get("components",{}):change_weapon(id,["damageProfile",profile,"components",key],float(source.damageProfile[profile].components[key])*factor)
 if source.has("combos"):
  var combos=source.combos.duplicate(true)
  for combo in combos:
   for key in ["beamDamage","shellDamage","cqbDamage"]:
    if combo.has(key):combo[key]*=factor
  change_weapon(id,["combos"],combos)
func change_dp(id:String,value:float):
 var w=weapon(id);change_weapon(id,["nativePayload","DpDamage"],value)
 for profile in w.get("damageProfile",{}):change_weapon(id,["damageProfile",profile,"dp"],value)
 if w.has("explosionDp"):change_weapon(id,["explosionDp"],value)
 if w.has("combos"):
  var combos=w.combos.duplicate(true)
  for combo in combos:combo.dpDamage=value
  change_weapon(id,["combos"],combos)
func change_bullet(weapon_id:String,bullet_id:String,path:Array,value):
 var w=weapon(weapon_id)
 if not bullet_changes.has(bullet_id):
  bullet_changes[bullet_id]=Armory.projectiles.get(bullet_id,{"projectile":w.get("projectile",{}).duplicate(true),"tuning":{"speed":w.get("tuning",{}).get("speed",1500),"lifetime":effective_lifetime(w)/Launcher.lifetime_scale(w)}}).duplicate(true)
 if path==["tuning","lifetime"]:value=float(value)/Launcher.lifetime_scale(w)
 put(bullet_changes[bullet_id],path,value);bullet_changes[bullet_id].explicitLifetime=true;change_weapon(weapon_id,["projectile_id"],bullet_id)
func ensure_loadout(v:Dictionary):
 if not v.has("loadout"):
  var library={}
  for i in range(v.weapons.size()):library[str(v.weapons[i].id)]={"index":i,"portable":true,"replaceable":true,"bindings":[]}
  v.loadout={"library":library,"layers":v.unit.layers.duplicate(true),"groups":[],"shields":{},"default_shield":"","actions":[]}
  # Only import the native shield once. An empty selection on an existing
  # loadout may be a deliberate removal by the editor.
  var shield:Dictionary=v.unit.get("shield",{}).duplicate(true)
  if shield.get("hp",0)>0:
   var id=str(shield.get("id",str(v.unit.id)+"_Shield"))
   for layer in v.loadout.layers:
    if not layer.get("visibleWhen",{}).get("shieldVisible",false) and layer.name!="Shield_PS":continue
    var texture=str(layer.texture)
    id=str(shield.get("id",texture.get_file().get_basename()))
    shield.texture=texture
    shield.art=shield.get("art",v.unit.materials.textures[texture])
    shield.layer=layer.duplicate(true)
    shield.hitbox=layer.get("shieldHitbox",{"width":14,"length":62})
    break
   shield.merge({"id":id,"name":id,"category":"shield","bindings":[]})
   if FileAccess.file_exists(SHIELD_FOLDER+id+".json"):
    var preset=shield_preset(id)
    preset.layer=shield.get("layer",preset.get("layer",{}))
    shield=preset
   v.loadout.shields[id]=shield
   v.loadout.default_shield=id
 for key in ["default_main","default_secondary","main_options","secondary_options"]:v.loadout.erase(key)
func apply_slot():
 if slot_selected.size()!=1:status.text="未应用：每个套件槽位必须指定一把武器。";return
 var v=variant()
 var slots=v["main_slots" if slot_context.defaults=="default_main" else "secondary_slots"]
 if int(slot_context.index)<0 and slots.size()>=Store.WEAPON_SLOT_LIMIT:
  status.text="主武器和副武器各最多 5 个槽位";return
 ensure_loadout(v);var indices=[];var default_index=-1
 for id in slot_selected:
  var index=-1
  for i in range(v.weapons.size()):
   if str(v.weapons[i].id)==id:index=i;break
  if index<0:
   index=v.weapons.size();v.weapons.append(weapon_templates[id].duplicate(true));v.loadout.library[id]={"index":index,"portable":true,"replaceable":true,"bindings":[]}
   var assets=weapon_visuals.get(id,{})
   for original in assets.get("layers",[]):
    if v.loadout.layers.any(func(existing):return id in existing.get("equipmentOwners",[]) and existing.get("texture")==original.get("texture") and existing.get("bone")==original.get("bone")):continue
    var layer=original.duplicate(true);var texture=str(layer.get("texture",""));var mapped=id+"_"+texture
    layer.name=id+"_"+str(layer.name);layer.texture=mapped;layer.equipmentOwners=[id]
    if not v.unit.skeleton.has(layer.bone):layer.bone="RightWeapon" if v.unit.skeleton.has("RightWeapon") else "Body"
    v.unit.materials.textures[mapped]=assets.textures.get(texture,"");v.loadout.layers.append(layer);v.unit.layers.append(layer.duplicate(true))
   var clips:Dictionary=v.get("animations",documents[current_unit].animations)
   for clip in assets.get("animations",{}):
    if not clips.has(clip):clips[clip]=assets.animations[clip].duplicate(true)
  indices.append(index)
  if id==slot_default:default_index=index
 if default_index<0:default_index=indices[0]
 var index=int(slot_context.index)
 if index<0:slots.append(default_index)
 else:slots[index]=default_index
 touch_unit();render_unit()
func save_all():
 for id in dirty_units:
  for v in documents[id].variants:ensure_loadout(v)
  var errors=Store.validate(documents[id])
  if not errors.is_empty():status.text="未保存："+str(errors[0]);return
 for id in weapon_changes:
  var problem=preload("res://scripts/core/developer_weapon_rules.gd").validate(weapon(id))
  if not problem.is_empty():status.text="未保存："+problem;return
  if float(weapon(id).get("tuning",{}).get("interval",0.1))<=0:status.text="未保存：发射间隔必须大于零。";return
  if not Store.valid_id(id):status.text="武器 ID 无效："+id;return
 for id in bullet_changes:
  if not Store.valid_id(id):status.text="子弹 ID 无效："+id;return
 for id in shield_changes:
  var preset=shield_changes[id]
  if preset.get("id","")!=id or (not preset.has("art") and not preset.get("integrated",false)) or float(preset.get("hp",0))<=0:
   status.text="盾牌预制体缺少贴图或耐久无效："+id;return
  if Store.save(SHIELD_FOLDER+id+".json",preset)!=OK:status.text="盾牌保存失败："+id;return
 for id in dirty_units:
  if Store.save(Store.ROOT+"/units/"+id+".json",documents[id])!=OK:status.text="单位保存失败："+id;return
 for id in weapon_changes:
  if Store.save(Store.ROOT+"/global_weapons/"+id+".json",Store.merge(Armory.weapons.get(id,{}),weapon_changes[id]))!=OK:status.text="武器保存失败："+id;return
 for id in bullet_changes:
  if Store.save(Store.ROOT+"/projectiles/"+id+".json",bullet_changes[id])!=OK:status.text="子弹保存失败："+id;return
 dirty_units.clear();weapon_changes.clear();bullet_changes.clear();shield_changes.clear();Catalog.reload_authored();refresh_units();refresh_weapons();status.text="已保存。共享武器、盾牌与子弹已更新。"
func effective_lifetime(w:Dictionary)->float:
 return Launcher.flight_lifetime(w)
