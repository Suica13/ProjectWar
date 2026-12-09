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
 check(unit.mobility.moveSpeed==65 and unit.mobility.boostSpeed==155 and unit.mobility.moveRotateSpeed==200, "RX-78-2 matches native panel 65 / 155 / 200")
 check(not unit.mobility.has("worldScale") and not unit.mobility.has("boostStartForceSpeed"), "unit omits duplicated conversion and unused startup speed")
 check(is_equal_approx(Units.speed(unit,"move"),156) and is_equal_approx(Units.speed(unit,"boost"),372), "world conversion has no extra 25 / 50 speed bonus")
 check(is_equal_approx(actor.motor.speeds[0],156), "motor uses shared speed conversion")
 check(is_equal_approx(Stats.movement(unit)[0],65), "UI displays original panel speed")
 var edited=unit.duplicate(true); edited.mobility.moveSpeed=70
 var model=actor.model.duplicate(true); model.unit=edited; actor.motor.configure(model)
 check(is_equal_approx(actor.motor.speeds[0],168) and is_equal_approx(Stats.movement(edited)[0],70), "edited panel speed reaches motor without double conversion")
 var weapon_a={"id":"override_test","damage":100,"requiredParts":[],"muzzle":{"layer":"gun"}}
 var weapon_b=weapon_a.duplicate(true); weapon_b.requiredParts=["rightArm"]; weapon_b.muzzle.layer="Armory_gun"
 var packed=Resources.pack({"weapons":[weapon_a,weapon_b]})
 check(packed.weapons[0]["$resource"]==packed.weapons[1]["$resource"] and packed.weapons[1].has("overrides"), "one shared weapon file with unit-specific overrides")
 check(Resources.resolve(packed).weapons==JSON.parse_string(JSON.stringify([weapon_a,weapon_b])), "weapon mount and part dependency preserved")
 world.queue_free(); await process_frame
 print("ALIGNMENT failures=",failures); quit(failures)
