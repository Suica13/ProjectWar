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
 check(gm.unit.mobility.moveSpeed==70 and gm.unit.mobility.boostSpeed==185 and gm.unit.mobility.boostRotateSpeed==200, "authored MS matches imported speed rules")
 var variant=Resources.resolve(JSON.parse_string(FileAccess.get_file_as_string("res://data/units/RGM_79.json"))).variants[0]
 var builder=load("res://scripts/core/loadout_builder.gd")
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
