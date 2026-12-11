extends SceneTree
class FormationContext:
 extends RefCounted
 var formation_choices: Dictionary = {}
 var formation_costs: Dictionary = {}
 func terrain_eligible(_unit: Dictionary) -> bool: return true
var failures := 0
func _initialize(): call_deferred("run")
func check(ok: bool, label: String):
 if not ok: failures+=1;push_error(label)
func run():
 create_timer(90).timeout.connect(func():quit(99))
 var catalog=root.get_node("Catalog");var session=root.get_node("Session")
 session.create_room();session.room.faction=false;session.room.unit_cost_limit=0;session.room.formation_cost_limit=0
 var ai=FormationContext.new()
 var formation=load("res://scripts/ai/formation.gd")
 formation.make_formation(ai,0,1)
 var public_count:=0
 for entry in catalog.entries:
  check(not entry.has("ai_kits"),"single shared kit list")
  if entry.get("wip",false):continue
  public_count+=entry.kits.size()
  for variant in catalog.definition(entry.id).data.variants:
   check(not str(variant.id).begins_with("__preset_ai"),"no AI-only variant")
   check(entry.kits.any(func(k):return k.id==variant.id),"every runtime kit is public")
 check(ai.formation_choices[0].size()==public_count,"AI pool equals all public kits")
 for config in ai.formation_choices[0]:
  check(not config.has("ai_preset"),"no AI configuration override")
  var player=session.default_config(config.unit,config.kit)
  var a=session.model(config);var b=session.model(player)
  check(a.main_slots==b.main_slots and a.secondary_slots==b.secondary_slots and a.cost==b.cost and a.unit.layers==b.unit.layers,"AI/player equipment cost visuals identical")
 for serial in range(12):
  for config in formation.make_formation(ai,0,serial):
   check(config.is_empty() or catalog.index[config.unit].kits.any(func(k):return k.id==config.kit),"generated formation uses public kit")
 print("SHARED AI KITS public=",public_count," choices=",ai.formation_choices[0].size()," failures=",failures)
 quit(1 if failures else 0)
