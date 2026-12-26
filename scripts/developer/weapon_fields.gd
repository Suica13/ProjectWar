extends RefCounted
const Beam = preload("res://scripts/components/beam_batch.gd")
const COLORS = {"":"跟随原配色","Pink":"粉色","Yellow":"黄色","Blue":"蓝色","Green":"绿色","Red":"红色"}
const Launcher=preload("res://scripts/core/launcher_rules.gd")
const Rules=preload("res://scripts/core/developer_weapon_rules.gd")
static func grid(ui,parent,title):
 ui.label(parent,title,18);var node=GridContainer.new();node.columns=2;node.size_flags_horizontal=Control.SIZE_EXPAND_FILL;node.add_theme_constant_override("h_separation",10);node.add_theme_constant_override("v_separation",8);parent.add_child(node);return node
static func toggle(ui,parent,id,title,path,fallback=false):
 var node=CheckBox.new();node.text=title;node.button_pressed=bool(ui.session.get_value(ui.session.weapon(id),path,fallback));node.size_flags_horizontal=Control.SIZE_EXPAND_FILL;parent.add_child(node);node.toggled.connect(func(v):
  if path[0]=="projectile":ui.session.change_bullet(id,str(ui.session.weapon(id).get("projectile_id",id+"_projectile")),path,v)
  else:ui.session.change_weapon(id,path,v))
static func bullet_value(s,id,path,value):
 s.change_bullet(id,str(s.weapon(id).get("projectile_id",id+"_projectile")),path,value)
static func component(ui,id,key,value,area):
 var s=ui.session;var group="explosionDamageComponents" if area else "damageComponents"
 if area and not s.weapon(id).has(group):bullet_value(s,id,[group],s.weapon(id).get("damageProfile",{}).get("area",{}).get("components",{}).duplicate(true))
 bullet_value(s,id,[group,key],value)
 var parts=s.weapon(id).get(group,{});var total=0.0
 for amount in parts.values():total+=float(amount)
 bullet_value(s,id,["explosionDamage" if area else "damage"],total)
 bullet_value(s,id,["damageProfile","area" if area else "direct","components",key],value)
 if not area:bullet_value(s,id,["damagePerShot"],total)
static func animation(ui,parent,title,current,changed):
 ui.label(parent,title,13);var option=OptionButton.new();option.fit_to_longest_item=false;option.clip_text=true;option.size_flags_horizontal=Control.SIZE_EXPAND_FILL;parent.add_child(option)
 var names=[]
 for key in ui.session.documents[ui.session.current_unit].get("animations",{}):
  var name=Rules.canonical(str(key))
  if not name in names:names.append(name)
 names.sort();names.push_front("")
 for name in names:option.add_item("无动作" if name.is_empty() else name)
 option.select(maxi(0,names.find(Rules.canonical(current))))
 var play=ui.button(parent,"播放",func():pass);play.custom_minimum_size.x=0
 play.disabled=names[option.selected].is_empty()
 play.pressed.connect(func():ui.toggle_animation_preview(play,names[option.selected]))
 option.item_selected.connect(func(i):ui.stop_animation_preview();changed.call(names[i]);play.disabled=names[i].is_empty())
static func selector(ui,parent,title,labels,values,current,changed):
 var column=ui.box(parent);ui.label(column,title,13)
 var option=OptionButton.new();option.fit_to_longest_item=false;option.size_flags_horizontal=Control.SIZE_EXPAND_FILL;column.add_child(option)
 for text in labels:option.add_item(text)
 option.select(maxi(0,values.find(current)));option.item_selected.connect(func(index):changed.call(values[index]))
 return option
static func build(ui,id):
 var s=ui.session;var w=s.weapon(id);var row=ui.box(ui.right,true)
 ui.asset(row,str(w.get("icon","")),func(path):s.change_weapon(id,["icon"],path),2)
 ui.text_field(ui.right,"武器名称",str(w.get("name",id)),func(value):s.change_weapon(id,["name"],value));ui.label(ui.right,id,12)
 var outer=ui.scroll(ui.right);var body=panel(ui,outer,"发射器");var fields
 var melee=not w.get("combos",[]).is_empty()
 var charged=float(w.get("chargeSeconds",0))>0
 fields=grid(ui,body,"格斗通用设置" if melee else "发射器参数")
 if not melee:
  selector(ui,fields,"武器类型",["普通","狙击","锁定制导","迫击炮"],["normal","sniper","guided","mortar"],Launcher.kind(w),func(value):
   s.change_weapon(id,["weaponClass"],value)
   if value=="guided":s.change_weapon(id,["lockSeconds"],maxf(0.1,float(w.get("lockSeconds",1))))
   if value=="mortar":s.change_weapon(id,["locksActions"],true)
   ui.render())
  selector(ui,fields,"发射方式",["单发","自动","点射","爆发","蓄力"],["semi","auto","burst","salvo","charge"],Launcher.mode(w),func(value):
   s.change_weapon(id,["fireModeConfigured"],true)
   s.change_weapon(id,["fireMode"],value)
   s.change_weapon(id,["chargeSeconds"],maxf(0.1,float(w.get("chargeSeconds",1))) if value=="charge" else 0)
   if value in ["burst","salvo"]:
    var key="volley" if w.has("volley") else "burst"
    s.change_weapon(id,[key],{"count":maxi(3,int(w.get(key,{}).get("count",3))),"interval":float(w.get(key,{}).get("interval",0.1))})
   ui.render())
 ui.weapon_number(fields,id,"攻击间隔 / 秒",["tuning","interval"],1,0.001)
 for f in [["射程",["tuning","range"],1000],["切换时间 / 秒",["tuning","switchTime"],0.5]]:ui.weapon_number(fields,id,f[0],f[1],f[2])
 if not melee:
  if not charged:
   var motion=ui.box(fields);animation(ui,motion,"通用攻击动作",(str(w.clip) if w.get("clip")!=null else ""),func(value):s.change_weapon(id,["clip"],value))
  var reload_motion=ui.box(fields);animation(ui,reload_motion,"换弹动作",str(w.get("reloadClip","")),func(value):s.change_weapon(id,["reloadClip"],value))
  if Launcher.kind(w)=="guided":ui.weapon_number(fields,id,"完整锁定时间 / 秒（越小越快）",["lockSeconds"],1)
  if Launcher.kind(w)=="sniper":ui.weapon_number(fields,id,"狙击视野偏移倍率",["scopeViewMultiplier"],0.8)
  if Launcher.kind(w)=="mortar":
   for f in [["选点范围","range",1800],["最小射程","minRange",Launcher.DEFAULT_MORTAR_MIN],["炮击散布半径","radius",225],["落弹延迟 / 秒","delay",1],["炮击动作时长 / 秒","channel",3]]:ui.weapon_number(fields,id,f[0],["mortar",f[1]],f[2])
   toggle(ui,fields,id,"炮击期间锁定行动",["locksActions"],true)
  var bullet=str(w.get("projectile_id",id+"_projectile"))
  for f in [["散布角度","spreadAngle"],["开镜散布角度","scopedSpreadAngle"]]:
   if f[1]=="scopedSpreadAngle" and Launcher.kind(w)!="sniper":continue
   ui.number(fields,f[0],float(w.get("projectile",{}).get(f[1],0)),func(value):s.change_bullet(id,bullet,["projectile",f[1]],value))
  if charged:
   ui.weapon_number(fields,id,"满蓄力时间 / 秒",["chargeSeconds"],1)
   for full in [false,true]:
    var stage_motion=ui.box(fields)
    animation(ui,stage_motion,"满蓄力攻击动作" if full else "未满蓄力攻击动作",str(Rules.charged_weapon(w).get("clip","") if full else w.get("clip","")),func(value):s.change_weapon(id,["fullCharge","clip"] if full else ["clip"],value))
   ui.weapon_number(fields,id,"满蓄力散布角度",["fullCharge","projectile","spreadAngle"],float(Rules.charged_weapon(w).projectile.get("spreadAngle",0)))
 if not w.get("combos",[]).is_empty():
  fields=grid(ui,body,"格斗动作")
  ui.weapon_number(fields,id,"推进格斗加速 %",["boostLungeSpeedPercent"],50);ui.weapon_number(fields,id,"推进格斗消耗",["boostLungeHeat"],10)
  for index in range(w.combos.size()):stage(ui,body,id,index)
  if w.has("clashFinish"):stage(ui,body,id,-1)
  presentation(ui,body,id,w,true,false)
  ui.button(body,"＋ 添加格斗段",func():var stages=s.weapon(id).combos.duplicate(true);stages.append(stages[-1].duplicate(true));s.change_weapon(id,["combos"],stages);ui.render())
 else:
  fields=grid(ui,body,"发射器 · 弹药与点射")
  var reserve=preload("res://scripts/components/weapon_controller.gd").beam_reserve_limit(w)
  var capacity=preload("res://scripts/components/weapon_controller.gd").magazine_capacity(w)
  ui.weapon_number(fields,id,"备用弹药",["reserveAmmo"],reserve if reserve>0 else capacity*(3 if w.has("mortar") else 5),1)
  if not w.has("heat") and reserve<=0:
   ui.number(fields,"弹匣容量",capacity,func(value):s.change_weapon(id,["ammoCapacity"],int(value));s.change_weapon(id,["tuning","magazine"],int(value)),true,1)
   ui.weapon_number(fields,id,"装填时间 / 秒",["tuning","reload"],1)
  else:
   for f in [["单发热量 %","perShot",30],["散热 / 秒","recovery",10],["过热散热 / 秒","overheatRecovery",10]]:ui.weapon_number(fields,id,f[0],["heat",f[1]],f[2])
  if charged and w.has("heat"):ui.weapon_number(fields,id,"满蓄力热量 %",["fullCharge","heat","perShot"],float(Rules.charged_weapon(w).heat.get("perShot",30)))
  var burst="mortar" if w.has("mortar") else ("volley" if w.has("volley") else "burst")
  if Launcher.mode(w) in ["burst","salvo"] or Launcher.kind(w)=="mortar":
   ui.number(fields,"每轮发数",float(w.get(burst,{}).get("count",1)),func(value):var spec=s.weapon(id).get(burst,{}).duplicate(true);spec.count=maxi(1,int(value));spec.erase("schedule");s.change_weapon(id,[burst],spec),true,1)
   ui.number(fields,"轮内间隔 / 秒",float(w.get(burst,{}).get("interval",0.1)),func(value):var spec=s.weapon(id).get(burst,{}).duplicate(true);spec.interval=value;spec.erase("schedule");s.change_weapon(id,[burst],spec),true,0.001)
  presentation(ui,body,id,w,false,false)
  body=panel(ui,outer,"子弹")
  fields=grid(ui,body,"子弹参数")
  if not charged:bullet_picker(ui,fields,id,false)
  if charged:
   charge_stage(ui,body,id,false);charge_stage(ui,body,id,true)
  else:
   fields=grid(ui,body,"子弹 · 直接命中伤害")
   for key in Rules.DAMAGE:ui.number(fields,Rules.DAMAGE[key],float(w.get("damageComponents",{}).get(key,0)),func(value):component(ui,id,key,value,false))
   ui.number(fields,"DP 伤害",float(w.get("damageProfile",{}).get("direct",{}).get("dp",w.get("nativePayload",{}).get("DpDamage",0))),func(value):bullet_value(s,id,["nativePayload","DpDamage"],value);bullet_value(s,id,["damageProfile","direct","dp"],value))
  fields=grid(ui,body,"子弹 · 弹道与穿透")
  ui.weapon_number(fields,id,"穿透命中次数",["penetrationCount"],1,1);ui.weapon_number(fields,id,"每次穿透伤害倍率",["penetrationFalloff"],1)
  if not charged:
   var bullet=str(w.get("projectile_id",id+"_projectile"))
   for f in [["速度",["tuning","speed"],1500],["寿命 / 秒",["tuning","lifetime"],1],["跟随时间 / 秒",["projectile","trackingSeconds"],0],["转向速度 / 弧度每秒",["projectile","homingTurnRate"],0]]:
    var path:Array=f[1];ui.number(fields,f[0],s.effective_lifetime(w) if path==["tuning","lifetime"] else float(s.get_value(w,path,f[2])),func(value):s.change_bullet(id,bullet,path,value))
   visual_options(ui,body,id,w,false)
  if not charged:
   explosion(ui,body,id,w,false)
   presentation(ui,body,id,w,true,false)
 ui.text_field(body,"描述",str(w.get("description","")),func(value):s.change_weapon(id,["description"],value),true)
static func panel(ui,parent,title):
 var frame=PanelContainer.new();frame.size_flags_horizontal=Control.SIZE_EXPAND_FILL
 var style=StyleBoxFlat.new();style.bg_color=Color("102c39");style.border_color=Color("3d778b");style.set_border_width_all(2);style.set_content_margin_all(10)
 frame.add_theme_stylebox_override("panel",style);parent.add_child(frame)
 var content=ui.box(frame);ui.label(content,title,22);return content
static func resource_choice(ui,parent,title,current,values,changed):
 var column=ui.box(parent);ui.label(column,title,13)
 var option=OptionButton.new();option.fit_to_longest_item=false;option.clip_text=true;column.add_child(option)
 var keys=values.duplicate();keys.sort()
 if not current.is_empty() and not current in keys:keys.append(current)
 keys.push_front("")
 for key in keys:option.add_item("无 / 不播放" if key.is_empty() else str(key).get_file())
 option.select(maxi(0,keys.find(current)));option.item_selected.connect(func(i):changed.call(keys[i]))
static func sound_files(path,out):
 for name in DirAccess.get_files_at(path):
  if name.get_extension() in ["ogg","wav","mp3"]:out.append(path+"/"+name)
 for dir in DirAccess.get_directories_at(path):sound_files(path+"/"+dir,out)
static func presentation(ui,parent,id,w,bullet,full):
 var fields=grid(ui,parent,"命中与爆炸音效" if bullet else "发射器 · 音效")
 var write=func(key,value):
  if bullet and not full:bullet_value(ui.session,id,[key],value)
  else:ui.session.change_weapon(id,["fullCharge",key] if full else [key],value)
 var sounds=[];sound_files("res://assets/sounds",sounds);sound_files("res://assets/effects",sounds)
 var sound_fields=[["命中音效","hitSound"]] if bullet else [["开火声音","sound"],["换弹音效","reloadSound"],["换弹完成音效","reloadEndSound"]]
 if bullet and preload("res://scripts/developer/projectile_catalog.gd").explosive(w):sound_fields.append(["爆炸音效","explosionSound"])
 for f in sound_fields:
  var value=w.get(f[1],"");var path=str(value.get("file","")) if value is Dictionary else str(value)
  resource_choice(ui,fields,f[0],path,sounds,func(selected):write.call(f[1],selected))
static func explosion(ui,parent,id,w,full):
 if not preload("res://scripts/developer/projectile_catalog.gd").explosive(w):return
 var fields=grid(ui,parent,"爆炸参数")
 var write=func(path,value):
  if full:ui.session.change_weapon(id,["fullCharge"]+path,value)
  else:bullet_value(ui.session,id,path,value)
 for f in [["爆炸外半径","explosionRadius",preload("res://scripts/developer/projectile_catalog.gd").blast(w)],["全额伤害半径","explosionInnerRadius",0],["边缘伤害倍率","explosionEdgeMultiplier",0.2]]:
  ui.number(fields,f[0],float(w.get(f[1],f[2])),func(value):write.call([f[1]],value))
 for f in [["鼠标落点引爆","explodeAtTarget"],["无碰撞弹丸","noCollision"]]:
  var check=CheckBox.new();check.text=f[0];check.button_pressed=bool(w.get("projectile",{}).get(f[1],false));fields.add_child(check)
  check.toggled.connect(func(value):
   if full:write.call(["projectile",f[1]],value)
   else:ui.session.change_bullet(id,str(w.get("projectile_id",id+"_projectile")),["projectile",f[1]],value))
 var area=w.get("explosionDamageComponents",w.get("damageProfile",{}).get("area",{}).get("components",{}))
 for key in Rules.DAMAGE:ui.number(fields,"范围 "+Rules.DAMAGE[key],float(area.get(key,0)),func(value):
  if full:write.call(["explosionDamageComponents",key],value)
  else:component(ui,id,key,value,true))
 ui.number(fields,"范围 DP 伤害",float(w.get("explosionDp",0)),func(value):write.call(["explosionDp"],value))
static func stage(ui,parent,id,index):
 var w=ui.session.weapon(id);var spec=w.clashFinish if index<0 else w.combos[index]
 var fields=grid(ui,parent,"F 段反击" if index<0 else "第 %d 段格斗"%(index+1))
 var change=func(key,value):
  if index<0:ui.session.change_weapon(id,["clashFinish",key],value)
  else:
   var combos=ui.session.weapon(id).combos.duplicate(true);combos[index][key]=value;ui.session.change_weapon(id,["combos"],combos)
 var motion=ui.box(fields);animation(ui,motion,"通用动作",str(spec.get("clip","Common_Melee_F" if index<0 else "Common_Melee_A")),func(value):change.call("clip",value))
 for f in [["animationDuration","动作时长",1.2],["hitStart","判定开始",0.2],["hitEnd","判定结束",0.4],["playbackRate","播放速度",1],["dpDamage","DP 伤害",w.get("nativePayload",{}).get("DpDamage",0)]]:
  ui.number(fields,f[1],float(spec.get(f[0],f[2])),func(value):change.call(f[0],value))
 for key in Rules.DAMAGE:
  ui.number(fields,Rules.DAMAGE[key],float(Rules.stage_components(spec,w).get(key,0)),func(value):
   var latest=ui.session.weapon(id);var stage_data=latest.clashFinish if index<0 else latest.combos[index]
   var parts=Rules.stage_components(stage_data,latest).duplicate(true);parts[key]=value;change.call("damageComponents",parts))
 if index>=0 and w.combos.size()>1:ui.button(parent,"删除第 %d 段"%(index+1),func():var combos=ui.session.weapon(id).combos.duplicate(true);combos.remove_at(index);ui.session.change_weapon(id,["combos"],combos);ui.render())
static func bullet_picker(ui,parent,id,full):
 var catalog=preload("res://scripts/developer/projectile_catalog.gd")
 var w=ui.session.weapon(id);var spec=Rules.charged_weapon(w) if full else w
 var chosen=str(spec.get("bulletKind",catalog.kind(w)))
 var column=ui.box(parent);ui.label(column,"子弹分类",13)
 var types=OptionButton.new();types.fit_to_longest_item=false;column.add_child(types)
 var keys=catalog.TYPES.keys()
 for key in keys:types.add_item(catalog.TYPES[key])
 types.select(maxi(0,keys.find(chosen)))
 types.item_selected.connect(func(index):
  var category=keys[index];var changed=spec.duplicate(true);changed.bulletKind=category
  var set_value=func(key,value):
   if full:ui.session.change_weapon(id,["fullCharge",key],value)
   else:ui.session.change_bullet(id,str(w.get("projectile_id",id+"_projectile")),[key],value)
  set_value.call("bulletKind",category)
  set_value.call("explosionRadius",maxf(100,catalog.blast(spec)) if catalog.explosive(changed) else 0)
  if catalog.explosive(changed) and spec.get("explosionDamageComponents",{}).is_empty():set_value.call("explosionDamageComponents",spec.get("damageComponents",{}).duplicate(true))
  if category=="shell":
   var shot=spec.get("projectile",{}).duplicate(true);shot.explodeAtTarget=true;shot.noCollision=true;shot.groundTarget=false
   set_value.call("projectile",shot)
  ui.render())
static func visual_options(ui,parent,id,w,full):
 if w.has("flame") or w.get("projectile",{}).has("tether"):
  ui.label(parent,"使用武器专用特效",14)
  return
 var fields=grid(ui,parent,"射击特效")
 var fx:Dictionary=w.get("visualFx",{})
 var resolved=Beam.resolved_style(w)
 var energy=Beam.BEAM_STYLES.has(resolved) or resolved.is_empty() and w.get("type")=="beam"
 var choices:Dictionary=Beam.BEAM_STYLES.duplicate()
 choices.merge(Beam.SHELL_STYLES)
 choices.grenade="手榴弹"
 var defaults=w.duplicate()
 defaults.erase("visualFx")
 var original=choices.get(Beam.resolved_style(defaults),"专用")
 var shots={"":"默认 · "+str(original)}
 shots.merge(choices)
 var prefix:Array=["fullCharge"] if full else []
 var shot=selector(ui,fields,"射弹外观",shots.values(),shots.keys(),fx.get("shot",""),func(value):
  var config:Dictionary=ui.session.get_value(ui.session.weapon(id),prefix+["visualFx"],{}).duplicate()
  config.shot=value
  var next_beam=Beam.BEAM_STYLES.has(value) if value!="" else Beam.bolt_color(defaults).a>0
  if next_beam!=energy:
   config.fire="";config.impact=""
  ui.session.change_weapon(id,prefix+["visualFx"],config)
  ui.render())
 shot.name="ShotStyle"
 shot.tooltip_text="只修改射弹外观，保留伤害、射程和弹道"
 var flashes={"":"跟随射弹"}
 if energy:
  flashes.merge({"beam":"光束闪光","beam_rocket":"重型光束迸发"})
 else:
  flashes.small="小口径"
  flashes.merge(Beam.SHELL_STYLES)
 flashes.none="无"
 var hits={"":"跟随射弹"}
 if energy:hits.merge({"beam_gun":"光束灼击","beam_rifle":"步枪冲击","beam_rocket":"光束爆炸"})
 else:hits.merge(Beam.SHELL_STYLES)
 var fire=selector(ui,fields,"开火特效",flashes.values(),flashes.keys(),fx.get("fire",""),func(value):ui.session.change_weapon(id,prefix+["visualFx","fire"],value))
 fire.name="FlashStyle"
 var hit=selector(ui,fields,"命中特效",hits.values(),hits.keys(),fx.get("impact",""),func(value):ui.session.change_weapon(id,prefix+["visualFx","impact"],value))
 hit.name="ImpactStyle"
 if energy:
  var tint=selector(ui,fields,"光束颜色",COLORS.values(),COLORS.keys(),w.get("beamColor",""),func(value):ui.session.change_weapon(id,prefix+["beamColor"],value))
  tint.name="HeavyBeamColor" if resolved=="beam_rocket" else "BeamColor"
  for i in range(1,COLORS.size()):
   var swatch=GradientTexture2D.new()
   swatch.width=18;swatch.height=18;swatch.gradient=Gradient.new()
   var color:Color=Beam.COLORS[COLORS.keys()[i]]
   swatch.gradient.colors=PackedColorArray([color,color])
   tint.set_item_icon(i,swatch)
static func charge_stage(ui,parent,id,full):
 var s=ui.session;var w=s.weapon(id)
 var spec=Rules.charged_weapon(w) if full else w
 var fields=grid(ui,parent,"第二阶段 · 满蓄力" if full else "第一阶段 · 未满蓄力")
 bullet_picker(ui,fields,id,full)
 var write=func(path,value):
  var target=["fullCharge"]+path if full else path
  if not full and (path[0]=="projectile" or path[0]=="tuning" or path[0]=="explicitLifetime"):s.change_bullet(id,str(w.get("projectile_id",id+"_projectile")),path,value)
  else:s.change_weapon(id,target,value)
 for key in Rules.DAMAGE:
  ui.number(fields,Rules.DAMAGE[key],float(spec.get("damageComponents",{}).get(key,0)),func(value):
   if full:
    var parts=Rules.charged_weapon(s.weapon(id)).get("damageComponents",{}).duplicate(true);parts[key]=value
    s.change_weapon(id,["fullCharge","damageComponents"],parts)
    var total=0.0
    for amount in parts.values():total+=float(amount)
    s.change_weapon(id,["fullCharge","damage"],total)
   else:component(ui,id,key,value,false))
 ui.number(fields,"阶段 DP 伤害",float(spec.get("damageProfile",{}).get("direct",{}).get("dp",spec.get("nativePayload",{}).get("DpDamage",0))),func(value):
  if full:s.change_weapon(id,["fullCharge","dpDamage"],value)
  else:bullet_value(s,id,["damageProfile","direct","dp"],value);bullet_value(s,id,["nativePayload","DpDamage"],value))
 for f in [["子弹速度",["tuning","speed"],1500],["子弹寿命 / 秒",["tuning","lifetime"],2],["子弹跟随时间",["projectile","trackingSeconds"],0],["子弹转向速度",["projectile","homingTurnRate"],0]]:
  var path:Array=f[1]
  ui.number(fields,f[0],float(s.get_value(spec,path,f[2])),func(value):write.call(path,value);write.call(["explicitLifetime"],true))
 visual_options(ui,parent,id,spec,full)
 explosion(ui,parent,id,spec,full)
 presentation(ui,parent,id,spec,true,full)

static func shields(ui):
 var v=ui.session.variant();ui.label(ui.right,"套件盾牌",22);var list=ui.scroll(ui.right)
 for id in v.loadout.shields:
  var shield=v.loadout.shields[id]
  ui.button(list,str(shield.get("name",id)),func():ui.weapon_id=id;ui.render())
 ui.button(ui.right,"添加盾牌预制体",func():
  var dialog=AcceptDialog.new();dialog.title="选择盾牌";ui.add_child(dialog);var body=VBoxContainer.new();dialog.add_child(body);var pick=OptionButton.new();pick.custom_minimum_size.x=500;pick.fit_to_longest_item=false;body.add_child(pick);var templates={}
  for path in ui.session.Store.files("res://data/library/shields"):
   var preset=ui.session.Store.read(path)
   var preset_id=str(preset.get("id",""))
   if not preset_id.is_empty() and not v.loadout.shields.has(preset_id):templates[preset_id]=preset
  for key in templates:pick.add_item(str(templates[key].get("name",key)));pick.set_item_metadata(pick.item_count-1,key)
  dialog.confirmed.connect(func():
   if pick.selected>=0:var key=str(pick.get_item_metadata(pick.selected));v.loadout.shields[key]=templates[key].duplicate(true);ui.weapon_id=key;ui.session.touch_unit();ui.render())
  dialog.popup_centered(Vector2i(560,180)))
 if v.loadout.shields.is_empty():ui.label(ui.right,"尚无盾牌",18);return
 if not v.loadout.shields.has(ui.weapon_id):ui.weapon_id=str(v.loadout.shields.keys()[0])
 var id=ui.weapon_id;var shield=v.loadout.shields[id];ui.label(ui.right,str(shield.get("name",id)),20)
 ui.asset(ui.right,str(shield.get("art","")),func(path):shield.art=path;ui.session.touch_unit())
 var fields=grid(ui,ui.scroll(ui.right),"盾牌属性")
 for f in [["hp","耐久"],["boostSpeedPenalty","推进速度修正"],["turnSpeedPenalty","转向修正"]]:ui.number(fields,f[1],float(shield.get(f[0],0)),func(value):shield[f[0]]=value;ui.session.touch_unit())
 ui.button(ui.right,"设为默认盾牌",func():v.loadout.default_shield=id;ui.session.touch_unit();ui.render())
 ui.button(ui.right,"卸下盾牌",func():v.loadout.default_shield="";ui.session.touch_unit();ui.render())
