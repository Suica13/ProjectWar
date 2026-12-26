extends SceneTree
const Resources = preload("res://scripts/core/unit_resources.gd")
func _initialize(): call_deferred("run")
func run():
 var count := 0
 for name in DirAccess.get_files_at("res://data/units"):
  if not name.ends_with(".json"): continue
  var raw = JSON.parse_string(FileAccess.get_file_as_string("res://data/units/" + name))
  var loaded = Resources.resolve(raw)
  # Pack resolved variants individually to exercise editor serialization without
  # rewriting every external resource in the full catalog.
  for variant in loaded.variants:
   var named = variant.duplicate(true)
   Resources.convert_loadout(named, true)
   if named.has("loadout"):
    for entry in named.loadout.get("library", {}).values():
     if entry.has("index"): push_error(name + " retains index"); quit(1); return
   Resources.convert_loadout(named, false)
   if named != variant: push_error(name + " slot mismatch"); quit(1); return
  if JSON.parse_string(Resources.format_json(raw)) != raw: push_error(name + " formatting mismatch"); quit(1); return
  count += 1
 var sample = {"variants": [{"id": "base", "unit": {}, "main_slots":[1,2], "weapons": [{"id": "rifle"}, {"id": "rifle"}, {"id": "saber"}], "loadout": {"library": {"Rifle": {"index": 1}}, "default_main": [1, 2], "main_options": [[0, 1], [2]]}}]}
 var packed = Resources.pack(sample)
 if packed.variants[0].loadout.has("default_main") or packed.variants[0].loadout.has("main_options") or packed.variants[0].loadout.library.Rifle.weapon != "rifle#2": push_error("duplicate names"); quit(1); return
 var restored = Resources.resolve(packed)
 # pack adds originalMod as provenance.
 restored.erase("originalMod")
 sample.variants[0].loadout.erase("default_main")
 sample.variants[0].loadout.erase("main_options")
 if restored != sample: push_error("pack roundtrip"); quit(1); return
 if not Resources.format_json(packed).contains('[1, 2]'): push_error("compact list"); quit(1); return
 if Resources.save_error != OK: push_error("save error"); quit(1); return
 print("NAMED LOADOUT PASS: ", count, " units; duplicate IDs, editor pack roundtrip, compact lists")
 quit()
