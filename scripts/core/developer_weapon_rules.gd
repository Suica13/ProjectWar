extends RefCounted
const DAMAGE={"shell":"实弹伤害","beam":"光束伤害","shellAP":"实弹穿甲伤害","beamAP":"光束穿甲伤害","melee":"格斗伤害","meleeAP":"格斗穿甲伤害","meleeShell":"格斗实弹伤害","meleeBeam":"格斗光束伤害"}
static var grades:Dictionary={}
static func canonical(name:String)->String:return name.split("__Armory_")[0]
static func prepare(document:Dictionary):
 # Old authored saves may still contain AI-only imported variants.
 if document.has("variants"):
  document.variants=document.variants.filter(func(v):return not str(v.id).begins_with("__preset_ai"))
  for v in document.variants:
   if v.has("loadout"):
    v.loadout.erase("ai_default_main");v.loadout.erase("ai_default_secondary")
 var animations:Dictionary=document.get("animations",{})
 for key in animations.keys():
  var common=canonical(str(key))
  if common!=key and not animations.has(common):animations[common]=animations[key].duplicate(true)
 if grades.is_empty():grades=JSON.parse_string(FileAccess.get_file_as_string("res://data/tackle_grades.json"))
 for variant in document.get("variants",[]):
  if variant.has("transformed") and variant.transformed.has("unit"):
   var alternate:Dictionary=variant.transformed.duplicate()
   alternate.id=variant.id
   prepare({"variants":[alternate],"animations":alternate.get("animations",animations)})
  var unit:Dictionary=variant.unit
  if not unit.has("abilities"):unit.abilities=[]
  # Old local editor saves can still carry the pre-form EXAM multipliers.
  for spec in unit.abilities:
   if spec.get("id","")=="EXAM":
    spec.erase("speedMultiplier")
    spec.erase("attackBonus")
  var default_grade:=0 if not unit.get("vehicleController",{}).is_empty() else 1
  var tackle_grade:=int(unit.get("tackleGrade",grades.get(str(unit.id),default_grade)))
  if tackle_grade>0 and not unit.get("tackleSkillConfigured",false) and not unit.abilities.any(func(a):return a.id=="tackle"):
   unit.abilities.append({"id":"tackle","type":"passive","name":"冲撞","key":"E","level":clampi(tackle_grade,1,2),"icon":"res://assets/ui/abilities/AssaultArmor.png","description":"按 E 冲撞，消耗125点推进器。命中格斗中的敌人触发反击。"})
  unit.tackleSkillConfigured=true
  for w in variant.get("weapons",[]):
   if w.get("clip") is String:w.clip=canonical(w.clip)
   for stage in w.get("combos",[]):stage.clip=canonical(str(stage.get("clip","Common_Melee_A")))
   if not w.has("clashFinish") and not w.get("combos",[]).is_empty():
    w.clashFinish=w.combos[-1].duplicate(true)
    w.clashFinish.clip="Common_Melee_F" if animations.has("Common_Melee_F") else "Common_Push_A"
    for stage in w.combos:
     if "Melee_F" in str(stage.get("clip","")):w.clashFinish=stage.duplicate(true);break
   if w.has("clashFinish"):w.clashFinish.clip=canonical(str(w.clashFinish.get("clip","Common_Melee_F")))
static func stage_components(stage:Dictionary,weapon:Dictionary)->Dictionary:
 return stage.get("damageComponents",weapon.get("damageComponents",{}))
static func attenuate(weapon:Dictionary,ordinal:int)->Dictionary:
 if ordinal<=0:return weapon
 var result=weapon.duplicate(true);var factor=pow(clampf(float(weapon.get("penetrationFalloff",1)),0,1),ordinal)
 for key in ["damageComponents","explosionDamageComponents"]:
  for kind in result.get(key,{}):result[key][kind]*=factor
 for key in ["damage","damagePerShot","explosionDamage","explosionDp"]:
  if result.has(key):result[key]*=factor
 for profile in result.get("damageProfile",{}).values():
  if profile.has("dp"):profile.dp*=factor
  for kind in profile.get("components",{}):profile.components[kind]*=factor
 if result.has("nativePayload"):result.nativePayload.DpDamage=float(result.nativePayload.get("DpDamage",0))*factor
 return result
static func falloff(weapon:Dictionary,distance:float,inner:float,outer:float)->float:
 if weapon.has("explosionEdgeMultiplier"):
  return lerpf(1,clampf(float(weapon.explosionEdgeMultiplier),0,1),clampf((distance-inner)/maxf(0.001,outer-inner),0,1))
 return 1.0 if distance<=inner else float(weapon.get("nativePayload",{}).get("ProjectileBlastDamageModifier",0.2))

static func validate(weapon:Dictionary)->String:
 for key in ["damageComponents","explosionDamageComponents"]:
  for amount in weapon.get(key,{}).values():
   if float(amount)<0:return "伤害不能为负数"
 for key in ["reserveAmmo","ammoCapacity","explosionRadius","explosionInnerRadius"]:
  if float(weapon.get(key,0))<0:return key+" 不能为负数"
 if int(weapon.get("penetrationCount",1))<1:return "穿透命中次数至少为 1"
 for key in ["penetrationFalloff","explosionEdgeMultiplier"]:
  if float(weapon.get(key,1))<0 or float(weapon.get(key,1))>1:return "衰减倍率应在 0 到 1 之间"
 for key in ["burst","volley","mortar"]:
  if weapon.has(key) and (int(weapon[key].get("count",1))<1 or float(weapon[key].get("interval",0))<0):return "点射数量至少为 1，间隔不能为负数"
 return ""


static func charged_weapon(weapon:Dictionary)->Dictionary:
 var shot=weapon.duplicate(true)
 # A tap-fired short stream is also reconstructed here by the remote peer.
 if weapon.get("irradiation",{}).get("short",false) and float(weapon.get("chargeSeconds",0))<=0:return shot
 var parameters:Dictionary=weapon.get("parameters",{})
 var full:Dictionary=weapon.get("fullCharge",{})
 shot.damage=float(full.get("damage",parameters.get("damage2",float(weapon.get("damage",0))*1.5)))
 shot.damageComponents=full.get("damageComponents",{"beam" if weapon.get("type","")=="beam" else "shell":shot.damage}).duplicate(true)
 if not shot.has("tuning"):shot.tuning={}
 shot.tuning.speed=float(full.get("speed",parameters.get("speed2",shot.tuning.get("speed",1500))))
 shot.tuning.lifetime=float(full.get("lifetime",shot.tuning.get("lifetime",2)))
 if not shot.has("projectile"):shot.projectile={}
 shot.projectile.spreadAngle=float(full.get("spread",shot.projectile.get("spreadAngle",0)))
 for group in ["tuning","projectile","heat"]:
  if full.get(group) is Dictionary:
   if not shot.has(group):shot[group]={}
   shot[group].merge(full[group].duplicate(true),true)
 if shot.get("heat") is Dictionary and not full.get("heat",{}).has("perShot"):
  shot.heat.perShot=float(shot.heat.get("fullCharge",parameters.get("heat2",shot.heat.get("perShot",30))))
 if full.has("dpDamage"):
  if not shot.has("damageProfile"):shot.damageProfile={}
  if not shot.damageProfile.has("direct"):shot.damageProfile.direct={}
  shot.damageProfile.direct.dp=full.dpDamage
 if full.has("visualFx"):
  shot.visualFx=weapon.get("visualFx",{}).duplicate()
  shot.visualFx.merge(full.visualFx,true)
 if full.has("beamColor"):shot.beamColor=full.beamColor
 if full.has("clip"):shot.clip=full.clip
 if full.has("explicitLifetime"):shot.explicitLifetime=full.explicitLifetime
 for key in ["type","bulletKind","bulletSource","parameters","nativePayload","explosionRadius","explosionInnerRadius","explosionEdgeMultiplier","explosionDamage","explosionDamageComponents","explosionDp","penetrationCount","penetrationFalloff","hitEffect","hitEffects","explosionEffect","hitSound","explosionSound"]:
  if full.has(key):shot[key]=full[key].duplicate(true) if full[key] is Dictionary or full[key] is Array else full[key]
 shot.charged=true
 return shot
