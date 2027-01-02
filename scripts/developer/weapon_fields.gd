extends RefCounted
const Motions=preload("res://scripts/core/melee_library.gd")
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
static func animation(ui,parent,title,current,changed,melee:=false):
 ui.label(parent,title,13);var option=OptionButton.new();option.fit_to_longest_item=false;option.clip_text=true;option.size_flags_horizontal=Control.SIZE_EXPAND_FILL;parent.add_child(option)
 var names=Motions.clips.keys() if melee else []
 for key in ui.session.variant().get("animations",ui.session.documents[ui.session.current_unit].get("animations",{})):
  var name=Rules.canonical(str(key))
  if not name in names:names.append(name)
 if melee:names.erase("Common_FastMove")
 names.sort();names.push_front("")
 for name in names:
  var template=ui.session.weapon_templates.get(Motions.motion_weapon(name),{}) if melee else {}
  option.add_item("无动作" if name.is_empty() else str(template.get("name",name)))
  option.set_item_tooltip(option.item_count-1,name)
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
# Delivery belongs to the launcher. The payload survives a change of launcher,
# so a wire-guided rocket and a shoulder cannon can use the same field settings.
static func modules(ui,body,id,w,melee):
 var fields=grid(ui,body,"特殊发射与命中")
 var spec=w.get("delivery",{})
 var mode=spec.get("kind","")
 var choices=["","shock"] if melee else ["","wire","bits","pod","mine","chain","flash","scan","sonar","ammo_pack"]
 var labels=["普通","环形冲击"] if melee else ["普通","有线制导","浮游炮","导弹货柜","连续布雷","后方爆导索","范围闪光","区域侦测","水下声呐","弹药包"]
 selector(ui,fields,"特殊发射",labels,choices,mode,func(value):
  if value==mode:return
  ui.session.change_weapon(id,["delivery"],{"kind":value})
  if value=="bits":ui.session.change_weapon(id,["lockSeconds"],maxf(0.1,float(w.get("lockSeconds",1))))
  ui.render())
 ui.weapon_number(fields,id,"直接命中眩晕 / 秒",["statusStun"],0,0.1)
 ui.weapon_number(fields,id,"直接命中燃烧 / 秒",["statusBurn"],0,0.1)
 if mode=="shock":ui.weapon_number(fields,id,"冲击力度",["delivery","force"],350,1)
 if melee:return
 if mode=="ammo_pack":
  ui.weapon_number(fields,id,"拾取半径",["delivery","radius"],48,1)
  ui.weapon_number(fields,id,"存续 / 秒",["delivery","duration"],60,0.1)
  return
 if mode=="wire":ui.weapon_number(fields,id,"制导角速度 / 弧度每秒",["delivery","turnRate"],2.8,0.1)
 if mode in ["bits","pod","chain","mine"]:
  ui.weapon_number(fields,id,"子体数量",["delivery","count"],2 if mode in ["bits","pod"] else 4,1)
 if mode in ["bits","pod"]:
  ui.weapon_number(fields,id,"展开时间 / 秒",["delivery","travel"],0.8,0.05)
  ui.weapon_number(fields,id,"展开距离",["delivery","radius"],220,1)
  ui.weapon_number(fields,id,"合计发数",["delivery","shots"],8,1)
  ui.weapon_number(fields,id,"子弹间隔 / 秒",["delivery","interval"],0.13,0.005)
  ui.weapon_number(fields,id,"子体显示倍率",["delivery","scale"],1,0.05)
  if mode=="bits":
   toggle(ui,fields,id,"有线浮游炮",["delivery","wired"])
   var textures=spec.get("textures",[])
   var slot=ui.box(fields)
   ui.label(slot,"浮游炮贴图",13)
   ui.asset(slot,str(textures[0]) if not textures.is_empty() else "",func(path):ui.session.change_weapon(id,["delivery","textures"],[path]),2)
  else:
   toggle(ui,fields,id,"反向撒射",["delivery","reverse"])
   ui.weapon_number(fields,id,"展开散布角度",["delivery","spread"],35,1)
   for entry in [["closedTexture","货柜收起"],["openTexture","货柜展开"]]:
    var cell=ui.box(fields)
    ui.label(cell,entry[1],13)
    ui.asset(cell,str(w.get("projectile",{}).get("container",{}).get(entry[0],"")),func(path):ui.session.change_weapon(id,["projectile","container",entry[0]],path),2)
 if mode in ["mine","chain","flash","scan","sonar"]:
  ui.weapon_number(fields,id,"作用半径",["delivery","radius"],150,1)
  if mode not in ["flash","chain"]:ui.weapon_number(fields,id,"存续 / 秒",["delivery","duration"],3,0.1)
  if mode=="scan":toggle(ui,fields,id,"对准星位置侦测",["delivery","aimed"])
  if mode=="flash":ui.weapon_number(fields,id,"闪光眩晕 / 秒",["delivery","stunSeconds"],2,0.1)
  if mode in ["mine","chain"]:
   ui.weapon_number(fields,id,"布设间距",["delivery","spacing"],90,1)
   ui.weapon_number(fields,id,"引信延迟 / 秒",["delivery","arming"],1,0.1)
   ui.weapon_number(fields,id,"引爆伤害",["delivery","damage"],3500,50)
   if mode=="mine":ui.weapon_number(fields,id,"感应半径",["delivery","proximity"],70,1)
  return
 fields=grid(ui,body,"弹头 · 落点效果")
 var kind=w.get("warhead",{}).get("kind","")
 selector(ui,fields,"滞留类型",["无","燃烧区","滞留弹幕","电击网","光束扰乱膜"],["","fire","barrage","electric","diffusion"],kind,func(value):
  if value==kind:return
  ui.session.change_weapon(id,["warhead"],{"kind":value})
  ui.render())
 if kind=="":return
 ui.weapon_number(fields,id,"持续 / 秒",["warhead","duration"],3,0.1)
 ui.weapon_number(fields,id,"作用半径",["warhead","radius"],150,1)
 if kind!="diffusion":ui.weapon_number(fields,id,"判定间隔 / 秒",["warhead","interval"],0.5,0.05)
 if kind=="fire":ui.weapon_number(fields,id,"每次点燃 / 秒",["warhead","burnSeconds"],3,0.1)
 if kind in ["barrage","electric"]:ui.weapon_number(fields,id,"单次伤害",["warhead","damage"],350,50)
 if kind=="electric":ui.weapon_number(fields,id,"眩晕 / 秒",["warhead","stunSeconds"],0.55,0.05)
 if kind=="diffusion":ui.weapon_number(fields,id,"光束伤害倍率",["warhead","multiplier"],0.5,0.05)

static func build(ui,id):
 var s=ui.session;var w=s.weapon(id);var row=ui.box(ui.right,true)
 ui.asset(row,str(w.get("icon","")),func(path):s.change_weapon(id,["icon"],path),2)
 ui.text_field(ui.right,"武器名称",str(w.get("name",id)),func(value):s.change_weapon(id,["name"],value));ui.label(ui.right,id,12)
 var outer=ui.scroll(ui.right)
 if w.get("actionWeapon",false):
  var action_fields=grid(ui,outer,"特殊武装 · 直线位移")
  ui.weapon_number(action_fields,id,"推进器消耗",["boostCost"],50,1)
  ui.weapon_number(action_fields,id,"冷却 / 秒",["tuning","interval"],8,0.1)
  for pair in [["速度倍率","dashSpeed"],["持续 / 秒","animationDuration"]]:
   ui.number(action_fields,pair[0],float(w.combos[0][pair[1]]),func(value):
    var stages=s.weapon(id).combos.duplicate(true)
    stages[0][pair[1]]=maxf(0.01,value)
    s.change_weapon(id,["combos"],stages),true,0.01)
  return
 var body=panel(ui,outer,"发射器");var fields
 var melee=not w.get("combos",[]).is_empty()
 var charged=float(w.get("chargeSeconds",0))>0
 fields=grid(ui,body,"格斗通用设置" if melee else "发射器参数")
 if not melee:
  selector(ui,fields,"武器类型",["普通","狙击","锁定制导","迫击炮"],["normal","sniper","guided","mortar"],Launcher.kind(w),func(value):
   s.change_weapon(id,["weaponClass"],value)
   if value=="guided":s.change_weapon(id,["lockSeconds"],maxf(0.1,float(w.get("lockSeconds",1))))
   if value=="mortar":s.change_weapon(id,["locksActions"],true)
   ui.render())
  selector(ui,fields,"发射方式",["单发","自动","连续点射","单次点射","蓄力"],["semi","auto","burst","salvo","charge"],Launcher.mode(w),func(value):
   s.change_weapon(id,["fireModeConfigured"],true)
   s.change_weapon(id,["fireMode"],value)
   s.change_weapon(id,["chargeSeconds"],maxf(0.1,float(w.get("chargeSeconds",1))) if value=="charge" else 0)
   if value in ["burst","salvo"]:
    var key="volley" if w.has("volley") or s.weapon_templates.get(id,{}).has("volley") else "burst"
    s.change_weapon(id,[key],{"count":maxi(2,int(w.get(key,{}).get("count",3))),"interval":float(w.get(key,{}).get("interval",0.1))})
   ui.render())
 ui.weapon_number(fields,id,"攻击间隔 / 秒",["tuning","interval"],1,0.001)
 var speed_key="meleeSpeed" if melee else "shootingSpeed"
 var speed=ui.number(fields,"格斗速度系数" if melee else "射击速度系数",float(w.get(speed_key,1.0)),func(value):s.change_weapon(id,[speed_key],value),true,0.01)
 speed.min_value=0.1
 speed.max_value=5.0
 speed.suffix="×"
 speed.tooltip_text="1 为原速。同步调整前摇、挥击、判定、收招和冷却。蓄力时间不变。" if melee else "1 为原速。仅调整射击前摇和收招。射击间隔、弹速、蓄力和装填时间不变。"
 for f in [["射程",["tuning","range"],1000],["切换时间 / 秒",["tuning","switchTime"],0.5]]:ui.weapon_number(fields,id,f[0],f[1],f[2])
 if w.get("tuning",{}).has("returnTime"):
  ui.weapon_number(fields,id,"格斗收招 / 秒" if melee else "射击收姿过渡 / 秒",["tuning","returnTime"],0.25,0.01)
 modules(ui,body,id,w,melee)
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
  if w.has("meleeCharge"):
   ui.weapon_number(fields,id,"满蓄力时间 / 秒",["chargeSeconds"],2,0.01)
   ui.weapon_number(fields,id,"未满蓄伤害倍率",["meleeCharge","baseDamageMultiplier"],1,0.05)
   ui.weapon_number(fields,id,"满蓄伤害 / 未满蓄",["meleeCharge","damageMultiplier"],2,0.05)
   ui.weapon_number(fields,id,"未满蓄 DP 倍率",["meleeCharge","baseDpMultiplier"],1,0.05)
   ui.weapon_number(fields,id,"满蓄 DP 倍率",["meleeCharge","fullDpMultiplier"],1.4,0.05)
   ui.weapon_number(fields,id,"蓄力刀轨迹及判定倍率",["meleeCharge","sweepScale"],1.2,0.05)
   ui.weapon_number(fields,id,"满蓄突进距离倍率",["meleeCharge","lungeMultiplier"],1,0.05)
   ui.weapon_number(fields,id,"蓄力追加后摇 / 秒",["meleeCharge","extraRecovery"],0.25,0.01)
  ui.weapon_number(fields,id,"推进格斗加速 %",["boostLungeSpeedPercent"],112.5 if w.has("meleeCharge") else 75,0.5)
  ui.weapon_number(fields,id,"推进格斗消耗",["boostLungeHeat"],25)
  if Dual.supports(id):dual_presets(ui,body,w)
  for index in range(w.combos.size()):stage(ui,body,id,index)
  if w.has("clashFinish"):stage(ui,body,id,-1)
  presentation(ui,body,id,w,true,false)
  if not w.has("meleeCharge"):
   ui.button(body,"＋ 添加格斗段",func():var stages=s.weapon(id).combos.duplicate(true);stages.append(stages[-1].duplicate(true));s.change_weapon(id,["combos"],stages);ui.render())
 else:
  fields=grid(ui,body,"发射器 · 弹药与点射")
  var reserve=preload("res://scripts/components/weapon_controller.gd").beam_reserve_limit(w)
  var capacity=preload("res://scripts/components/weapon_controller.gd").magazine_capacity(w)
  ui.weapon_number(fields,id,"备用弹药",["reserveAmmo"],reserve if reserve>0 else capacity*(3 if w.has("mortar") else 5),1)
  if (not w.has("heat") and reserve<=0) or w.get("energyMode")=="hybrid":
   ui.number(fields,"弹匣容量",capacity,func(value):s.change_weapon(id,["ammoCapacity"],int(value));s.change_weapon(id,["tuning","magazine"],int(value)),true,1)
   ui.weapon_number(fields,id,"装填时间 / 秒",["tuning","reload"],1)
  if w.has("heat") or reserve>0:
   ui.weapon_number(fields,id,"单发热量 %",["heat","perShot"],30)
   for hot in [false,true]:
    var key="overheatRecovery" if hot else "recovery"
    ui.number(fields,"过热散热 / 秒" if hot else "散热 / 秒",Launcher.cooling_rate(w,hot),func(value):
     s.change_weapon(id,["heat",key],value/Launcher.COOLING_SCALE),true,0.001)
  if charged and w.has("heat"):ui.weapon_number(fields,id,"满蓄力热量 %",["fullCharge","heat","perShot"],float(Rules.charged_weapon(w).heat.get("perShot",30)))
  var burst="mortar" if w.has("mortar") else ("volley" if w.has("volley") else "burst")
  if Launcher.mode(w) in ["burst","salvo"] or Launcher.kind(w)=="mortar":
   # Store.merge retains omitted keys. Explicitly clear imported timings
   # when the author replaces them with an evenly spaced sequence.
   ui.number(fields,"每轮发数",float(w.get(burst,{}).get("count",1)),func(value):var spec=s.weapon(id).get(burst,{}).duplicate(true);spec.count=maxi(1,int(value));spec.schedule=[];s.change_weapon(id,[burst],spec),true,1)
   ui.number(fields,"轮内间隔 / 秒",float(w.get(burst,{}).get("interval",0.1)),func(value):var spec=s.weapon(id).get(burst,{}).duplicate(true);spec.interval=value;spec.schedule=[];s.change_weapon(id,[burst],spec),true,0.001)
  presentation(ui,body,id,w,false,false)
  body=panel(ui,outer,"子弹")
  fields=grid(ui,body,"子弹参数")
  if w.get("type")=="beam" and Launcher.kind(w) in ["normal","sniper"] and not w.has("turretTiming") and (not w.has("irradiation") or w.irradiation.get("short",false)):
   beam_template(ui,fields,id,w)
  elif w.has("irradiation"):
   fields=grid(ui,body,"持续照射 · 束宽同时影响命中范围")
   ui.number(fields,"光束宽度",w.irradiation.width,func(value):s.change_weapon(id,["irradiation","width"],maxf(1,value)),true,1)
   ui.number(fields,"束头速度 / 秒",w.tuning.speed,func(value):s.change_weapon(id,["tuning","speed"],maxf(1,value)),true,1)
   ui.number(fields,"发射预警 / 秒",w.irradiation.get("warningSeconds",0.5),func(value):s.change_weapon(id,["irradiation","warningSeconds"],maxf(0,value)),true,0.05)
   ui.number(fields,"扫射角度 / 秒",w.irradiation.turnRate,func(value):s.change_weapon(id,["irradiation","turnRate"],maxf(0,value)),true,0.5)
   ui.number(fields,"扫射加速时间 / 秒",w.irradiation.get("turnRampSeconds",0.0),func(value):s.change_weapon(id,["irradiation","turnRampSeconds"],maxf(0,value)),true,0.05)
  if not charged and not w.has("irradiation"):bullet_picker(ui,fields,id,false)
  if charged:
   charge_stage(ui,body,id,false);charge_stage(ui,body,id,true)
  else:
   fields=grid(ui,body,"子弹 · 直接命中伤害")
   for key in Rules.DAMAGE:ui.number(fields,Rules.DAMAGE[key],float(w.get("damageComponents",{}).get(key,0)),func(value):component(ui,id,key,value,false))
   ui.number(fields,"DP 伤害",float(w.get("damageProfile",{}).get("direct",{}).get("dp",w.get("nativePayload",{}).get("DpDamage",0))),func(value):bullet_value(s,id,["nativePayload","DpDamage"],value);bullet_value(s,id,["damageProfile","direct","dp"],value))
  if not w.has("irradiation"):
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
const Dual=preload("res://scripts/developer/dual_saber_presets.gd")
static func dual_presets(ui,body,weapon):
 var row=ui.box(body,true)
 var choice=OptionButton.new()
 choice.fit_to_longest_item=false
 choice.size_flags_horizontal=Control.SIZE_EXPAND_FILL
 for label in Dual.CHAINS:choice.add_item(label)
 row.add_child(choice)
 var apply=ui.button(row,"套用双刀连段",func():
  var sequence=Dual.CHAINS[choice.get_item_text(choice.selected)]
  var stages=Dual.stages(weapon,sequence)
  ui.session.change_weapon(weapon.id,["clip"],stages[0].clip)
  ui.session.change_weapon(weapon.id,["meleeEffects"],stages.map(func(item):return item.swingEffects))
  ui.session.change_weapon(weapon.id,["combos"],stages)
  ui.render())
 apply.tooltip_text="替换同 ID 武器的连段、各段伤害和判定时间。保存后生效。"

# Match the movement and hit window to the chosen pose. Keep weapon damage and FX.
static func set_motion(session,id,index,clip):
 var w=session.weapon(id)
 var spec=w.clashFinish.duplicate(true) if index<0 else w.combos[index].duplicate(true)
 spec.clip=clip
 var template=session.weapon_templates.get(Motions.motion_weapon(clip),{})
 if not template.is_empty() and not w.has("meleeCharge") and not spec.has("spinDegrees"):
  var source=template.combos[0]
  for key in ["sourceWindup","hitStart","hitEnd","hitboxStartFrame","hitboxEndFrame","animationDuration","playbackRate"]:
   spec[key]=source[key]
  if index>=0:
   for key in ["additionalMovementStart","additionalMovementEnd","additionalMovementBaseDistance","additionalMovementMaxDistance","additionalMovementDirection"]:
    if source.has(key):spec[key]=source[key]
   if index==0:
    session.change_weapon(id,["tuning","returnTime"],source.animationDuration-source.hitEnd)
    if w.combos.size()==1:
     session.change_weapon(id,["meleeMotion","directional"],template.get("meleeMotion",{}).get("directional",false))
     for key in ["lungeDistance","lungeDuration","halfAngleDegrees"]:
      if template.get("meleeMotion",{}).has(key):session.change_weapon(id,["meleeMotion",key],template.meleeMotion[key])
 if index<0:
  session.change_weapon(id,["clashFinish"],spec)
 else:
  var combos=w.combos.duplicate(true)
  combos[index]=spec
  session.change_weapon(id,["combos"],combos)
  if index==0:session.change_weapon(id,["clip"],clip)

static func stage(ui,parent,id,index):
 var w=ui.session.weapon(id);var spec=w.clashFinish if index<0 else w.combos[index]
 var fields=grid(ui,parent,"压制反击" if index<0 else "第 %d 段格斗"%(index+1))
 var change=func(key,value):
  if index<0:ui.session.change_weapon(id,["clashFinish",key],value)
  else:
   var combos=ui.session.weapon(id).combos.duplicate(true);combos[index][key]=value;ui.session.change_weapon(id,["combos"],combos)
 var motion=ui.box(fields);animation(ui,motion,"通用动作",str(spec.get("clip","Common_Melee_F" if index<0 else "Common_Melee_A")),func(value):set_motion(ui.session,id,index,value);ui.render(),true)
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
static func beam_template(ui,fields,id,w):
 var session=ui.session
 var active=w.get("irradiation",{}).get("short",false)
 var option=selector(ui,fields,"光束发射模板",["独立射弹","短照射"],[false,true],active,func(value):
  session.change_weapon(id,["shortBeam","enabled"],value)
  ui.render())
 option.name="BeamEmission"
 if not active:return
 var spec=w.irradiation
 selector(ui,fields,"光束颜色",COLORS.values(),COLORS.keys(),w.get("beamColor",""),func(value):session.change_weapon(id,["beamColor"],value))
 fields=grid(ui,fields.get_parent(),"短照射 · 每个炮口分段结算一次总伤害")
 for field in [["光束宽度","width",1.0,128.0,1.0],["照射时间 / 秒","duration",0.05,2.0,0.01],["判定次数","ticks",1,24,1],["发射预警 / 秒","warningSeconds",0.0,5.0,0.01]]:
  var key=field[1]
  var input=ui.number(fields,field[0],spec[key],func(value):session.change_weapon(id,["shortBeam",key],value),true,field[4])
  input.min_value=field[2]
  input.max_value=field[3]
 ui.number(fields,"束头速度 / 秒",w.tuning.speed,func(value):session.change_weapon(id,["tuning","speed"],value),true,1).min_value=1
 var count=w.get("muzzle",{}).get("mounts",[]).size()
 var fan=not spec.angles.is_empty()
 if count>1:
  selector(ui,fields,"发射炮位",["当前炮口","多炮口同时发射"],[false,true],fan,func(value):
   var angles=[]
   if value:
    for i in count:angles.append(wrapf(360.0*i/count,-180,180))
   session.change_weapon(id,["shortBeam","angles"],angles)
   ui.render())
 if not fan:
  ui.number(fields,"扫射角度 / 秒",spec.turnRate,func(value):session.change_weapon(id,["shortBeam","turnRate"],value),true,1).min_value=0
  return
 for i in count:
  var angle=ui.number(fields,"炮口 %02d 朝向 / °"%(i+1),spec.angles[i],func(value):
   var angles=session.weapon(id).irradiation.angles.duplicate()
   angles[i]=clampf(value,-180.0,180.0)
   session.change_weapon(id,["shortBeam","angles"],angles),true,1)
  angle.min_value=-180
  angle.max_value=180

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
 choices.rotary="多管加特林"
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
  if value in ["beam_magnum","beam_sniper"] or fx.get("shot") in ["beam_magnum","beam_sniper"] or next_beam!=energy:
   config.fire="";config.impact=""
  ui.session.change_weapon(id,prefix+["visualFx"],config)
  ui.render())
 shot.name="ShotStyle"
 shot.tooltip_text="只修改射弹外观，保留伤害、射程和弹道"
 var flashes={"":"跟随射弹"}
 if energy:
  flashes.merge({"beam":"光束闪光","beam_sniper":"狙击聚光","beam_rocket":"重型光束迸发","beam_magnum":"高能脉冲迸发"})
 else:
  flashes.small="小口径"
  flashes.merge(Beam.SHELL_STYLES)
  flashes.rotary="多管加特林"
 flashes.none="无"
 var hits={"":"跟随射弹"}
 if energy:hits.merge({"beam_gun":"光束灼击","beam_rifle":"步枪冲击","beam_sniper":"狙击穿击","beam_rocket":"光束爆炸","beam_magnum":"电弧崩散"})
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
 if w.has("irradiation") and not full:return
 var title="短照射 · 单炮总伤害" if w.get("irradiation",{}).get("short",false) else "照射 · 每段伤害"
 var fields=grid(ui,parent,title if w.has("irradiation") else ("第二阶段 · 满蓄力" if full else "第一阶段 · 未满蓄力"))
 if not w.has("irradiation"):bullet_picker(ui,fields,id,full)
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
 if w.has("irradiation"):return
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
   var preset=ui.session.shield_preset(path.get_file().get_basename())
   var preset_id=str(preset.get("id",""))
   if not preset_id.is_empty() and not v.loadout.shields.has(preset_id) and not preset.get("integrated",false):templates[preset_id]=preset
  for key in templates:pick.add_item(str(templates[key].get("name",key)));pick.set_item_metadata(pick.item_count-1,key)
  dialog.confirmed.connect(func():
   if pick.selected>=0:var key=str(pick.get_item_metadata(pick.selected));v.loadout.shields[key]=templates[key].duplicate(true);ui.weapon_id=key;ui.session.touch_unit();ui.render())
  dialog.popup_centered(Vector2i(560,180)))
 if v.loadout.shields.is_empty():ui.label(ui.right,"尚无盾牌",18);return
 if not v.loadout.shields.has(ui.weapon_id):ui.weapon_id=str(v.loadout.shields.keys()[0])
 var id=ui.weapon_id;var shield=v.loadout.shields[id];ui.label(ui.right,str(shield.get("name",id)),20)
 if not shield.get("integrated",false):ui.asset(ui.right,str(shield.get("art","")),func(path):ui.session.change_shield(id,"art",path))
 var fields=grid(ui,ui.scroll(ui.right),"共享盾牌属性 · 同 ID 套件同步")
 for f in [["hp","耐久"],["boostSpeedPenalty","推进速度修正"],["turnSpeedPenalty","转向修正"]]:ui.number(fields,f[1],float(shield.get(f[0],0)),func(value):ui.session.change_shield(id,f[0],value))
 ui.button(ui.right,"设为默认盾牌",func():v.loadout.default_shield=id;ui.session.touch_unit();ui.render())
 ui.button(ui.right,"卸下盾牌",func():v.loadout.default_shield="";ui.session.touch_unit();ui.render())
