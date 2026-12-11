"""Read ProjectDuel only; extract RGM_79 rig in pixel units (sprite PPU = 100)."""
from pathlib import Path
import re, json, sys
source = Path(sys.argv[1] if len(sys.argv)>1 else "F:/unity3D/UnityProject/ProjectDuel")
root = source / "Assets/Features/Battle/Prefabs/BattleObject"
framework = root / "UnitModelFramework/ModelFramework_Common/ModelFramework_Common.prefab"
unit = root / "Unit/Mech/RGM_79/Unit_RGM_79.prefab"
def blocks(path):
 return {m[2]:(int(m[1]),m[3]) for m in re.finditer(r"--- !u!(\d+) &(\d+)[^\n]*\n(.*?)(?=\n---|\Z)",path.read_text(encoding="utf-8"),re.S)}
def value(text,key):
 m=re.search(r"^  "+key+r": (.*)$",text,re.M)
 return m[1] if m else ""
def ref(text,key):
 return re.search(key+r": \{fileID: (\d+)",text)[1]
def vector(text,key):
 return {k:float(v) for k,v in re.findall(r"([xyzw]): ([-\d.eE+]+)",value(text,key))}
f=blocks(framework); u=blocks(unit)
guid=re.search(r"guid: (\w+)",Path(str(framework)+".meta").read_text(encoding="utf-8"))[1]
names={i:value(f[ref(t,"m_GameObject")][1],"m_Name") for i,(kind,t) in f.items() if kind==4}
aliases={"Crotch":"Pelvis","ArmL":"LeftArm","ArmR":"RightArm","ShoulderL":"LeftShoulder","ShoulderR":"RightShoulder","LegL":"LeftLeg","LegR":"RightLeg","FootL":"LeftFoot","FootR":"RightFoot"}
rig={}
for i,name in names.items():
 if name in ("Sprite","ModelFramework_Common"):continue
 t=f[i][1];pos=vector(t,"m_LocalPosition");rot=vector(t,"m_LocalEulerAnglesHint")
 for m in re.finditer(r"- target: \{fileID: "+i+r", guid: "+guid+r", type: 3\}\s+propertyPath: m_LocalPosition.([xy])\s+value: (.*?)\n",unit.read_text(encoding="utf-8")):
  pos[m[1]]=float(m[2])
 parent=names.get(ref(t,"m_Father"),"");parent="" if parent=="ModelFramework_Common" else aliases.get(parent,parent)
 rig[aliases.get(name,name)]={"parent":parent,"x":round(pos["x"]*100,3),"y":round(pos["y"]*100,3)}
 if rot["z"]:rig[aliases.get(name,name)]["endDirOffset"]=-rot["z"]
# Legacy animation endpoints are logical mounts, not additional visual limbs.
rig.update({"Eye":{"parent":"Head","x":0,"y":0},"LeftWeapon":{"parent":"ArmL_WeaponRoot","x":0,"y":0},"RightWeapon":{"parent":"ArmR_WeaponRoot","x":0,"y":0}})
output=Path("artifacts/duel-reference-rig.json");output.parent.mkdir(parents=True,exist_ok=True)
output.write_text(json.dumps(rig,indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
# Map sprite bindings through stripped transforms back to the source rig.
mounts={i:ref(t,"m_CorrespondingSourceObject") for i,(kind,t) in u.items() if kind==4 and "m_CorrespondingSourceObject: {fileID: 0}" not in t and guid in t}
bindings={}
for i,(kind,t) in u.items():
 if kind!=4 or "m_LocalPosition" not in t:continue
 name=value(u[ref(t,"m_GameObject")][1],"m_Name")
 if not name.startswith("RGM_79_"):continue
 parent_id=mounts.get(ref(t,"m_Father"),"")
 if not parent_id:continue
 pos=vector(t,"m_LocalPosition")
 while names.get(parent_id)=="Sprite":
  st=f[parent_id][1];offset=vector(st,"m_LocalPosition")
  for m in re.finditer(r"- target: \{fileID: "+parent_id+r", guid: "+guid+r", type: 3\}\s+propertyPath: m_LocalPosition.([xy])\s+value: (.*?)\n",unit.read_text(encoding="utf-8")):
   offset[m[1]]=float(m[2])
  pos["x"]+=offset["x"];pos["y"]+=offset["y"]
  parent_id=ref(st,"m_Father")
 parent=names[parent_id]
 renderer = next((rt for kind,rt in u.values() if kind==212 and ref(rt,"m_GameObject")==ref(t,"m_GameObject")), "")
 bindings[name+"|"+aliases.get(parent,parent)]={"offset":{"x":round(pos["x"]*100,3),"y":round(pos["y"]*100,3)}, "order": int(value(renderer,"m_SortingOrder"))/10}
Path("artifacts/duel-rgm79-bindings.json").write_text(json.dumps(bindings,indent=2)+"\n",encoding="utf-8")
print("Extracted",len(rig),"bones and",len(bindings),"sprite bindings")
