extends RefCounted
static func apply(model:Dictionary)->void:
 var weapons:Array=[]
 for original in model.weapons:
  var reduction:=10.0 if original.get("parameters",{}).get("kind","")=="head_vulcan" else 25.0 if original.get("category","") in ["machine_gun","he_machine_gun"] else 0.0
  if reduction==0:weapons.append(original);continue
  var weapon:Dictionary=original.duplicate(true)
  if weapon.get("nativePayload",{}).has("DpDamage"):weapon.nativePayload.DpDamage=maxf(0,float(weapon.nativePayload.DpDamage)-reduction)
  for profile in weapon.get("damageProfile",{}).values():
   if profile is Dictionary and profile.has("dp"):profile.dp=maxf(0,float(profile.dp)-reduction)
  if weapon.has("explosionDp"):weapon.explosionDp=maxf(0,float(weapon.explosionDp)-reduction)
  weapons.append(weapon)
 model.weapons=weapons
