"""Apply the December kit tariffs to existing authored kits, preserving base COST."""
import copy
import json
import re
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]

def patch(base, changes):
    result = copy.deepcopy(base)
    for key, value in changes.items():
        if isinstance(value, dict) and value.get("$delete"):
            result.pop(key, None)
        elif isinstance(value, dict) and isinstance(result.get(key), dict):
            result[key] = patch(result[key], value)
        else:
            result[key] = copy.deepcopy(value)
    return result

def difference(base, target):
    result = {key: {"$delete": True} for key in base if key not in target}
    for key, value in target.items():
        if key not in base or base[key] != value:
            result[key] = difference(base[key], value) if isinstance(value, dict) and isinstance(base.get(key), dict) else value
    return result

def expand(doc):
    variants = []
    for value in doc["variants"]:
        if "$variant" in value:
            value = patch(variants[int(value["$variant"])], value.get("overrides", {})) | {"id": value["id"]}
        variants.append(copy.deepcopy(value))
    return variants

def weapon(value):
    if "$resource" not in value:
        return value
    return patch(json.loads((ROOT / value["$resource"].removeprefix("res://")).read_text(encoding="utf-8")), value.get("overrides", {}))

TARIFFS = {"beam": 50, "machine_gun": 0, "cannon": 50, "bazooka": 25, "missile": 25}
def classify(v, weapons):
    name = v.get("name", "")
    for words, kind in [("火箭筒", "bazooka"), ("导弹", "missile"), ("加农|顶炮", "cannon"), ("光束.*枪|蓄力步枪", "beam"), ("机枪|大枪", "machine_gun")]:
        if re.search(words, name):
            return kind
    # A generic kit is classified by its first relevant primary weapon, not its auxiliaries.
    for index in v.get("main_slots", []):
        w = weapons[index]
        category = w.get("category", "")
        if category == "sniper" and w.get("type") == "beam":
            return "beam"
        kind = {"beam_gun": "beam", "beam_rifle": "beam", "machine_gun": "machine_gun", "cannon": "cannon", "bazooka": "bazooka", "missile": "missile", "mortar": "cannon"}.get(category)
        if kind:
            return kind
    return None

def run():
    report = []
    backup = ROOT / "artifacts/kit-tariff-backup"
    backup.mkdir(parents=True, exist_ok=True)
    for path in sorted((ROOT / "data/units").glob("*.json")):
        original = path.read_text(encoding="utf-8")
        doc = json.loads(original)
        variants = expand(doc)
        for v in variants:
            weapons = [weapon(w) for w in v.get("weapons", [])]
            before = {"cost": v.get("cost"), "main_slots": v.get("main_slots", []).copy(), "secondary_slots": v.get("secondary_slots", []).copy()}
            af = [i for i,w in enumerate(weapons) if re.search(r"_AF(?:_|$)", w.get("id", "")) and w.get("type") == "melee"]
            for key in ["main_slots", "secondary_slots"]:
                for n, i in enumerate(v.get(key, [])):
                    w = weapons[i]
                    if w.get("type") != "melee" or i in af:
                        continue
                    family = re.split(r"_(?:A|F|BF|DBDF|AF)(?:_|$)", w.get("id", ""))[0]
                    match = next((j for j in af if weapons[j]["id"].split("_AF")[0] == family), None)
                    if match is not None:
                        v[key][n] = match
            kind = classify(v, weapons)
            if kind:
                v["cost"] = TARIFFS[kind]
            after = {key: v.get(key, []) for key in before}
            report.append({"unit": path.stem, "kit": v["id"], "name": v.get("name", ""), "kind": kind, "before": before, "after": after})
        packed = [variants[0]] + [{"$variant": 0, "id": v["id"], "overrides": difference(variants[0], v)} for v in variants[1:]]
        updated = dict(doc, variants=packed)
        if updated != doc:
            if not (backup / path.name).exists():
                (backup / path.name).write_text(original, encoding="utf-8")
            path.write_text(json.dumps(updated, ensure_ascii=False, indent=2)+"\n", encoding="utf-8", newline="\n")
    (ROOT / "artifacts/kit-tariff-report.json").write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print("Classified kits:", sum(r["kind"] is not None for r in report), "Changed:", sum(r["before"] != r["after"] for r in report))

if __name__ == "__main__":
    run()
