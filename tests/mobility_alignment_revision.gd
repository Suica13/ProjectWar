extends SceneTree
const Units = preload("res://scripts/core/mobility_units.gd")
const Stats = preload("res://scripts/ui/unit_statistics.gd")
const Resources = preload("res://scripts/core/unit_resources.gd")
var failures := 0
func _initialize(): call_deferred("run")
func check(ok, title):
 print("PASS: " if ok else "FAIL: ", title)
 if not ok: failures += 1
func run():
 var session = root.get_node("Session")
 session.reset_formation(); session.create_room(); session.room.team_size=1; session.room.enemies=1
 var world = load("res://scripts/battle_world.gd").new(); root.add_child(world); world.set_physics_process(false)
 var actor=world.player; actor.configure(session.default_config("RX_78_2"))
 var unit=actor.model.unit
 check(unit.mobility.moveSpeed==70 and unit.mobility.boostSpeed==200 and unit.mobility.moveRotateSpeed==225 and unit.mobility.boostRotateSpeed==225, "RX-78-2 MS panel speeds 70 / 200 with both turns 225")
 check(not unit.mobility.has("worldScale") and not unit.mobility.has("boostStartForceSpeed"), "unit omits duplicated conversion and unused startup speed")
 check(is_equal_approx(Units.speed(unit,"move"),168) and is_equal_approx(Units.speed(unit,"boost"),480), "world conversion applies the adjusted panel values once")
 check(is_equal_approx(actor.motor.speeds[0],168), "motor uses shared speed conversion")
 check(is_equal_approx(Stats.movement(unit)[0],70), "UI displays adjusted panel speed")
 var edited=unit.duplicate(true); edited.mobility.moveSpeed=65
 var model=actor.model.duplicate(true); model.unit=edited; actor.motor.configure(model)
 check(is_equal_approx(actor.motor.speeds[0],156) and is_equal_approx(Stats.movement(edited)[0],65), "edited panel speed reaches motor without double conversion")
 var gm=session.model(session.default_config("RGM_79"))
 var authored=Resources.resolve(JSON.parse_string(FileAccess.get_file_as_string("res://data/authored/units/RGM_79.json"))).variants[0].unit.mobility
 check(gm.unit.mobility.moveSpeed==authored.moveSpeed and gm.unit.mobility.boostSpeed==authored.boostSpeed and gm.unit.mobility.boostRotateSpeed==authored.boostRotateSpeed, "authored GM overrides imported defaults without another speed adjustment")
 var variant=Resources.resolve(JSON.parse_string(FileAccess.get_file_as_string("res://data/units/RGM_79.json"))).variants[0]
 check(variant.unit.mobility.moveSpeed==70 and variant.unit.mobility.boostSpeed==185 and variant.unit.mobility.boostRotateSpeed==200, "imported GM speed rules")
 var builder=load("res://scripts/core/loadout_builder.gd")
 # Kit identity controls weight even when both loadouts carry a secondary cannon.
 for pair in [["RGM_79","machine_gun","bazooka"],["RX_79_G","beam_rifle","cannon"],["MS_09R","machine_gun","bazooka"],["RFF_06","kit_0","kit_1"],["RX_77_2","kit_4","kit_2"]]:
  var doc=Resources.resolve(JSON.parse_string(FileAccess.get_file_as_string("res://data/units/"+pair[0]+".json")))
  for kit in doc.variants:
   if kit.id!=pair[1] and kit.id!=pair[2]:continue
   var heavy:bool=kit.id==pair[2]
   check(kit.get("boostSpeedDelta",0)==(-15 if heavy else 0) and kit.get("turnSpeedDelta",0)==(-30 if heavy else 0),pair[0]+" "+kit.id+" kit modifiers")
   if not heavy:continue
   var equipped=builder.build(kit,{})
   var actual=Stats.movement(equipped.unit)
   var neutral=kit.duplicate()
   neutral.boostSpeedDelta=0;neutral.turnSpeedDelta=0
   var original=Stats.movement(builder.build(neutral,{}).unit)
   check(is_equal_approx(actual[0],original[0]) and is_equal_approx(actual[1],original[1]-15) and is_equal_approx(actual[2],original[2]-30) and is_equal_approx(actual[3],original[3]-30),pair[0]+" unchanged walk, boost -15 and both turns -30 with the same shield")
 var baseline=builder.build(variant,{}).unit
 var blade=variant.weapons[int(variant.main_slots[0])]
 check(blade.type=="melee" and not blade.has("boostSpeedPenalty") and not blade.has("turnSpeedPenalty"), "melee penalty fields removed")
 blade.boostSpeedPenalty=-50;blade.turnSpeedPenalty=-20
 var restored=builder.build(variant,{}).unit
 check(baseline.equipmentBoostSpeedPenalty==restored.equipmentBoostSpeedPenalty and baseline.equipmentTurnSpeedPenalty==restored.equipmentTurnSpeedPenalty, "legacy melee penalties ignored")
 var gun=variant.weapons[int(variant.main_slots[1])]
 gun.boostSpeedPenalty=float(gun.get("boostSpeedPenalty",0))-10
 gun.turnSpeedPenalty=-50
 var unchanged=builder.build(variant,{}).unit
 check(unchanged.equipmentBoostSpeedPenalty==baseline.equipmentBoostSpeedPenalty and unchanged.equipmentTurnSpeedPenalty==baseline.equipmentTurnSpeedPenalty, "legacy ranged penalties ignored")
 variant.boostSpeedDelta=-12;variant.turnSpeedDelta=15
 var adjusted=builder.build(variant,{}).unit
 check(adjusted.equipmentBoostSpeedPenalty==baseline.equipmentBoostSpeedPenalty-12 and adjusted.equipmentTurnSpeedPenalty==baseline.equipmentTurnSpeedPenalty+15,"signed kit modifiers stack once with shield")
 check(gun.id=="EF_BeamSprayGun","GM default kit equips beam spray gun")
 var weapon_a={"id":"override_test","damage":100,"requiredParts":[],"muzzle":{"layer":"gun"}}
 var weapon_b=weapon_a.duplicate(true); weapon_b.requiredParts=["rightArm"]; weapon_b.muzzle.layer="Armory_gun"
 var packed=Resources.pack({"weapons":[weapon_a,weapon_b]})
 check(packed.weapons[0]["$resource"]==packed.weapons[1]["$resource"] and packed.weapons[1].has("overrides"), "one shared weapon file with unit-specific overrides")
 check(Resources.resolve(packed).weapons==JSON.parse_string(JSON.stringify([weapon_a,weapon_b])), "weapon mount and part dependency preserved")
 world.queue_free(); await process_frame
 print("ALIGNMENT failures=",failures); quit(failures)
