extends SceneTree
const Resources=preload("res://scripts/core/unit_resources.gd")
const Armory=preload("res://scripts/core/shared_armory.gd")
const PRESERVED=["id","name","level","localization","clip","muzzle","displayIndex","readyDisplayIndex","requiredParts","unitMount","editorVisuals","layerTextures"]
const PAIRS={
  "Common_ArmBR_Pink_Lv2": "Common_ArmBR_Pink",
  "Common_ArmBR_Pink_L_Lv2": "Common_ArmBR_Pink_L",
  "Common_Cannon_Lv2": "Common_Cannon",
  "Common_Cannon_Lv2_L": "Common_Cannon_L",
  "Common_Cannon_NoStop_Lv2": "Common_Cannon_NoStop",
  "Common_Cannon_NoStop_Lv2_L": "Common_Cannon_NoStop_L",
  "EF_100mmMG_Lv2": "EF_100mmMG",
  "EF_100mmMG_Lv2_Burst3": "EF_100mmMG_Burst3",
  "EF_180mmCannon_Lv2": "EF_180mmCannon",
  "EF_90mmMG_Lv2": "EF_90mmMG",
  "EF_90mmMG_Lv2_Burst3": "EF_90mmMG_Burst3",
  "EF_BeamDagger_Double_DG_Lv2": "EF_BeamDagger_Double_DG",
  "EF_GroundTypeBazooka_Lv2": "EF_GroundTypeBazooka",
  "EF_GroundTypeMissileLauncher_Lv2": "EF_GroundTypeMissileLauncher",
  "EF_HypeBazooka_Lv2": "EF_HypeBazooka",
  "ZN_120mmMG_Lv2_Burst3_Common_Shoot_A": "ZN_120mmMG_Burst3_Common_Shoot_A",
  "ZN_120mmMG_Lv2_Common_Shoot_A": "ZN_120mmMG_Common_Shoot_A"
}
func combat_data(value):
 if value is Array:return value.map(combat_data)
 if not value is Dictionary:return value
 var result={}
 for key in value:
  if not key in PRESERVED:result[key]=combat_data(value[key])
 return result
func _initialize():call_deferred("run")
func run():
 var failures=0
 for high in PAIRS:
  var low=PAIRS[high]
  var a=Armory.weapon(Resources.resolve({"$resource":"res://data/library/weapons/"+low+"/weapon.json"}))
  var b=Armory.weapon(Resources.resolve({"$resource":"res://data/library/weapons/"+high+"/weapon.json"}))
  if combat_data(a)!=combat_data(b):
   failures+=1;print("FAIL combat data: ",high)
  if b.id!=high or b.level!=2:
   failures+=1;print("FAIL identity: ",high)
 print("WEAPON LEVEL ALIGNMENT pairs=",PAIRS.size()," failures=",failures)
 quit(0 if failures==0 else 1)
