extends RefCounted
const TYPES={"machine":"机枪弹","machine_he":"机枪（高爆弹）","beam_rifle":"光束步枪弹","beam_rifle_he":"光束步枪（爆炸弹）","beam_gun":"光束枪弹","beam_gun_he":"光束枪（爆炸弹）","rocket":"火箭弹","missile":"导弹","shell":"榴弹（肩部加农）","cannon":"加农炮弹","grenade":"手榴弹","sniper":"狙击弹","beam_sniper":"光束狙击弹","beam_rocket":"光束火箭筒弹","other":"其他专用弹"}
static func kind(w:Dictionary)->String:
 if w.has("bulletKind"):return str(w.bulletKind)
 var category=str(w.get("category",""));var beam=w.get("type","")=="beam"
 var name=str(w.get("name",""))+" "+str(w.get("id",""))
 if category=="sniper":return "beam_sniper" if beam else "sniper"
 if "Bazooka" in name and beam or "光束火箭" in name:return "beam_rocket"
 if category=="grenade":return "grenade"
 if category=="missile":return "missile"
 if category=="bazooka":return "beam_rocket" if beam else "rocket"
 if category=="beam_rifle":return "beam_rifle_he" if blast(w)>0 else "beam_rifle"
 if category in ["beam_gun","beam_shotgun"]:return "beam_gun_he" if blast(w)>0 else "beam_gun"
 if category=="he_machine_gun":return "machine_he"
 if category=="machine_gun":return "machine"
 if category=="cannon":
  if beam:return "beam_rocket"
  return "cannon" if "180" in name else "shell"
 return "other"
static func blast(w:Dictionary)->float:
 return float(w.get("explosionRadius",maxf(float(w.get("nativePayload",{}).get("ProjectileBlastRange",0)),float(w.get("nativePayload",{}).get("ProjectileExplosionRange",0)))*2.6))
static func explosive(w:Dictionary)->bool:
 var type=kind(w)
 return type in ["machine_he","beam_rifle_he","beam_gun_he","rocket","missile","shell","cannon","grenade","beam_rocket"] or type=="other" and blast(w)>0
static func payload(w:Dictionary)->Dictionary:
 var result={}
 for key in ["type","damage","damagePerShot","damageComponents","damageProfile","nativePayload","explosionDamage","explosionDamageComponents","explosionDp","explosionRadius","explosionInnerRadius","explosionEdgeMultiplier","penetrationCount","penetrationFalloff","hitEffect","hitEffects","explosionEffect","hitSound","explosionSound"]:
  if w.has(key):result[key]=w[key].duplicate(true) if w[key] is Dictionary or w[key] is Array else w[key]
 result.projectile=w.get("projectile",{}).duplicate(true)
 result.projectile.erase("spreadAngle");result.projectile.erase("scopedSpreadAngle")
 for flag in ["explodeAtTarget","noCollision"]:
  result.projectile[flag]=bool(w.get("projectile",{}).get(flag,false))
 result.projectile.groundTarget=bool(w.get("projectile",{}).get("groundTarget",false))
 # Shoulder-cannon shells detonate at the aimed point without contact hits.
 # Hand grenades retain their separate arc/fuse behavior.
 if kind(w)=="shell":
  result.projectile.explodeAtTarget=true
  result.projectile.noCollision=true
  result.projectile.groundTarget=false
 result.projectile.trackingSeconds=float(w.get("projectile",{}).get("trackingSeconds",0))
 result.projectile.homingTurnRate=float(w.get("projectile",{}).get("homingTurnRate",0))
 result.tuning={"speed":float(w.get("tuning",{}).get("speed",1500)),"lifetime":float(w.get("tuning",{}).get("lifetime",2))}
 result.parameters={"kind":str(w.get("parameters",{}).get("kind",""))}
 result.bulletKind=kind(w);result.bulletSource=str(w.get("id",""));result.explicitLifetime=true
 result.explosionRadius=float(w.get("explosionRadius",float(w.get("nativePayload",{}).get("ProjectileBlastRange",0))*2.6))
 if not explosive(w):result.explosionRadius=0.0
 result.explosionDamageComponents=w.get("explosionDamageComponents",w.get("damageProfile",{}).get("area",{}).get("components",{})).duplicate(true)
 for group in ["damageComponents","explosionDamageComponents"]:
  if not result.has(group):result[group]={}
  for key in preload("res://scripts/core/developer_weapon_rules.gd").DAMAGE:
   if not result[group].has(key):result[group][key]=0.0
 return result
static func apply(session,id,source,full):
 var data=payload(source)
 if full:
  for key in data:session.change_weapon(id,["fullCharge",key],data[key])
  session.change_weapon(id,["fullCharge","dpDamage"],float(source.get("damageProfile",{}).get("direct",{}).get("dp",source.get("nativePayload",{}).get("DpDamage",0))))
 else:
  for key in data:session.change_bullet(id,id+"_projectile",[key],data[key])
