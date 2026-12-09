"""Rename authored resources; never touch Godot's generated .godot cache."""
import json, re, sys, hashlib
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
HASH = re.compile(r"[a-f0-9]{16,}")
labels = {}
def scan(value):
 if isinstance(value, dict):
  for key, item in value.items():
   if isinstance(item, str) and "shared/equipment/" in item and HASH.search(item):
    label = value.get("layer", {}).get("texture", "") if key == "texturePath" else key
    if re.search(r"\.(png|webp|ogg|wav)$", label) and not HASH.search(label):
     labels.setdefault(item.split("shared/equipment/")[-1], set()).add(Path(label).stem)
   scan(item)
 elif isinstance(value, list):
  for item in value: scan(item)
for file in (ROOT / "data").rglob("*.json"):
 scan(json.loads(file.read_text(encoding="utf-8-sig")))
# Original import can supply names for unused source textures too.
source = Path("F:/ProjectWar/public/assets/rgm79.json")
if source.exists(): scan(json.loads(source.read_text(encoding="utf-8-sig")))
renames = {}
reserved = {str(p.relative_to(ROOT)).replace("\\", "/").lower() for folder in ["assets", "data"] for p in (ROOT/folder).rglob("*") if p.is_file()}
for folder in ["assets", "data"]:
 for file in sorted((ROOT/folder).rglob("*")):
  if not file.is_file() or file.name.endswith(".import") or not HASH.search(file.stem): continue
  stem = re.sub(r"[-_]?[a-f0-9]{16,}", "", file.stem)
  if not stem:
   choices = labels.get(file.name, set())
   stem = sorted(choices, key=lambda x:(len(x),x))[0] if choices else "equipment_texture"
  stem = re.sub(r"[^a-zA-Z0-9_-]", "_", stem).strip("_") or "resource"
  target = file.with_name(stem + file.suffix); number = 2
  while str(target.relative_to(ROOT)).replace("\\", "/").lower() in reserved:
   target = file.with_name(stem + "_" + str(number) + file.suffix); number += 1
  old = file.relative_to(ROOT).as_posix(); new = target.relative_to(ROOT).as_posix()
  reserved.add(new.lower()); renames[old] = new
print(json.dumps({"files":len(renames),"assets":sum(k.startswith("assets/") for k in renames),"examples":list(renames.items())[:4]}))
if "--apply" not in sys.argv or not renames: sys.exit()
# Validate all resolved targets before any mutation, including Windows moves.
for old, new in renames.items():
 assert (ROOT/old).resolve().is_relative_to(ROOT) and (ROOT/new).resolve().is_relative_to(ROOT)
 assert not (ROOT/new).exists()
replacements = {old.removeprefix("assets/") if old.startswith("assets/") else old:new.removeprefix("assets/") if old.startswith("assets/") else new for old,new in renames.items()}
pattern = re.compile("|".join(re.escape(k) for k in sorted(replacements,key=len,reverse=True))) if replacements else None
def rewrite(text): return pattern.sub(lambda m:replacements[m.group()],text) if pattern else text
for old,new in renames.items():
 before = hashlib.sha256((ROOT/old).read_bytes()).digest()
 (ROOT/old).rename(ROOT/new)
 assert hashlib.sha256((ROOT/new).read_bytes()).digest() == before
 sidecar = ROOT/(old+".import")
 if sidecar.exists(): sidecar.rename(ROOT/(new+".import"))
for folder in ["data","assets","scripts","scenes","tests"]:
 for file in (ROOT/folder).rglob("*"):
  if not file.is_file() or file.suffix not in [".json",".gd",".tscn",".tres",".import",".mjs"]: continue
  text=file.read_text(encoding="utf-8"); updated=rewrite(text)
  if updated!=text: file.write_text(updated,encoding="utf-8")
alias_file=ROOT/"tools/asset-paths.json"
aliases=json.loads(alias_file.read_text()) if alias_file.exists() else {}
aliases.update({old.removeprefix("assets/"):new.removeprefix("assets/") for old,new in renames.items() if old.startswith("assets/")})
alias_file.write_text(json.dumps(aliases,indent=2)+"\n",encoding="utf-8")
report=ROOT/"artifacts/verification/readable-resource-renames.json"
report.parent.mkdir(parents=True,exist_ok=True);report.write_text(json.dumps(renames,indent=2)+"\n",encoding="utf-8")
