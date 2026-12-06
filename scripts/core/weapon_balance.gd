extends RefCounted
static func apply(model:Dictionary)->void:
 var weapons:Array=[]
 for original in model.weapons:
  var reduction:=10.0 if original.get("parameters",{}).get("kind","")=="head_vulcan" else 25.0 if original.get("category","") in ["machine_gun","he_machine_gun"] else 0.0
  var weapon:Dictionary=original.duplicate(true)
  if weapon.get("nativePayload",{}).has("DpDamage"):weapon.nativePayload.DpDamage=maxf(0,float(weapon.nativePayload.DpDamage)-reduction)
  for profile in weapon.get("damageProfile",{}).values():
   if profile is Dictionary and profile.has("dp"):profile.dp=maxf(0,float(profile.dp)-reduction)
  if weapon.has("explosionDp"):weapon.explosionDp=maxf(0,float(weapon.explosionDp)-reduction)
  var factor:=2.0 if weapon.has("mortar") else 0.75 if str(weapon.get("id","")).begins_with("ZN_MS_06K_BigGun") else 1.0
  if factor!=1.0:
   for field in ["damage","explosionDamage"]:
    if weapon.has(field):weapon[field]=float(weapon[field])*factor
   for key in weapon.get("damageComponents",{}):weapon.damageComponents[key]*=factor
   for profile in weapon.get("damageProfile",{}).values():
    for key in profile.get("components",{}):profile.components[key]*=factor
  if weapon.has("mortar"):weapon.mortar.range=float(weapon.mortar.range)+200.0
  if str(weapon.get("id","")).begins_with("ZN_MS_06K_BigGun"):weapon.tuning.interval=float(weapon.tuning.get("interval",1))+2.0
  if str(model.unit.id)=="RX_75R":
   for combo in weapon.get("combos",[]):
    combo.clip="Common_Push_A";combo.swingEffects=[]
  weapons.append(weapon)
 model.weapons=weapons
