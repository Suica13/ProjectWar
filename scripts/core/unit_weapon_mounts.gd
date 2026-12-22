extends RefCounted
## Weapons own their default muzzles. Body-mounted generic weapons without art
## use explicit unit mount overrides, alongside permanent unit-owned artwork.
const GENERIC_CANNONS=["Common_Cannon", "Common_Cannon_L", "Common_Cannon_Lv2", "Common_Cannon_Lv2_L", "Common_Cannon_NoStop", "Common_Cannon_NoStop_L", "Common_Cannon_NoStop_Lv2", "Common_Cannon_NoStop_Lv2_L"]
const GENERIC_DOUBLE_CANNONS=["Common_DoubleCannon", "Common_DoubleCannon_L", "Common_DoubleCannon_B2", "Common_DoubleCannon_B2_L"]
static func apply(model:Dictionary)->Dictionary:
 if not model.weapons.any(func(w):return w.has("unitMount")) and not model.unit.get("layers",[]).any(func(l):return l.get("bodyMounted",false)):return model
 model.unit=model.unit.duplicate(true);model.weapons=model.weapons.duplicate(true)
 for weapon in model.weapons:
  var key=str(weapon.get("unitMount",""))
  if key.is_empty():continue
  var binding:Dictionary=model.unit.get("weaponMounts",{}).get(key,{})
  weapon.disabled=binding.is_empty()
  if binding.is_empty():continue
  weapon.muzzle=binding.muzzle.duplicate(true)
  if binding.get("clipAtMuzzle",false) and weapon.has("projectile"):
   weapon.projectile.clipAtMuzzle=true
   weapon.projectile.forwardOffset=0.0
  weapon.clip=binding.get("clip",null)
 for layer in model.unit.get("layers",[]):
  if not layer.get("bodyMounted",false):continue
  var conditions:Dictionary=layer.get("visibleWhen",{})
  for key in ["heldWeapon","weaponDisplayIndex","kit"]:conditions.erase(key)
  layer.visibleWhen=conditions
 return model
