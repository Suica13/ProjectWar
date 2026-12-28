extends SceneTree
const Aim = preload("res://scripts/ui/battle_aim.gd")
var checks := 0
var failures := 0

class Screen extends Control:
 var world
 var spectating := false
 var lock_target
 var reticle = Aim.Reticle.new()
 func aim_screen_position(): return Vector2(123,456)

func _initialize(): call_deferred("run")
func check(ok: bool, name: String):
 checks += 1
 if not ok:
  failures += 1
  push_error(name)

# This fixture edits weapons in place to preserve the other lane's state.
# Runtime loadouts compile the duration in SlotPlan at equip time.
func set_charge_duration(actor,slot:int,seconds:float):
 actor.weapon_data(slot).chargeSeconds = seconds
 actor.arsenal.plans[slot].charge = seconds

func run():
 var session = root.get_node("Session")
 session.reset_formation()
 session.create_room()
 session.select_map("TRAINING")
 session.room.team_size = 1
 session.room.enemies = 1
 var screen := Screen.new()
 root.add_child(screen)
 screen.add_child(screen.reticle)
 var aim = screen.reticle
 screen.world = load("res://scripts/battle_world.gd").new()
 var world = screen.world
 root.add_child(world)
 world.set_physics_process(false)
 var a = world.player
 a.configure(session.default_config("RGM_79"))
 a.model = a.model.duplicate(true)
 var main: Dictionary = a.weapon_data(1).duplicate(true)
 main.merge({"type":"shell","chargeSeconds":0,"lockSeconds":0,"heat":null},true)
 var sub := main.duplicate(true)
 a.model.weapons = [main,sub]
 a.model.main_slots = [0]
 a.model.secondary_slots = [1]
 a.weapon_ids = [main.id,sub.id]
 a.slot = 0
 a.secondary_slot = 1
 a.arsenal.reset()
 var right = aim.rings[0]
 var left = aim.rings[1]
 var primary = aim.meters[0]
 var secondary = aim.meters[1]
 Aim.refresh(screen)
 check(aim.visible and not left.visible and not right.visible,"no meters for zero durations")
 check(primary.rounds.size()==mini(a.capacity(0),8) and primary.lit==primary.rounds.size(),"full magazine")
 for size in [1,2,4,8,9,30,150]:
  for ammo in size+1:
   var pips:=Aim.WeaponMeter.lit_count(ammo,size)
   check((pips==ammo if size<=8 else (pips>0)==(ammo>0)) and pips<=8,"small magazines are exact, last round stays visible")
 check(primary.tint == Aim.READY_COLOR and secondary.tint == primary.tint,"same color for both magazines")
 var reserve = a.arsenal.reserves[0]
 a.ammo[0]=0
 a.arsenal.reserves[0]=1
 Aim.refresh(screen)
 check(primary.tint==Aim.RELOAD_COLOR and primary.readiness==0,"no empty warning before auto reload")
 a.arsenal.reserves[0]=0
 Aim.refresh(screen)
 check(primary.state==Aim.WeaponMeter.State.EMPTY and primary.lit==0 and primary.tint==Aim.HOT,"empty magazine and reserve")
 a.ammo[0]=1
 Aim.refresh(screen)
 check(primary.lit==1 and primary.tint==Aim.READY_COLOR,"last usable round stays green")
 a.arsenal.reserves[0]=reserve
 a.ammo[0]=a.capacity(0)
 check(aim.position == screen.aim_screen_position(),"cursor registration")
 main.type = "beam"
 set_charge_duration(a,0,2.0)
 main.heat = {"perShot":40}
 a.arsenal.charge_slot = 0
 a.arsenal.charge = 1.5
 a.arsenal.heats[0] = 66
 Aim.refresh(screen)
 check(right.visible and right.charging and not left.visible,"single charge")
 check(right.progress == 0.75 and is_equal_approx(primary.heat,0.66),"independent charge and heat")
 check(primary.tint == Aim.READY_COLOR,"green until actually overheated")
 sub.lockSeconds = 1.0
 a.arsenal.lock_progress[1] = 0.25
 Aim.refresh(screen)
 check(right.side == 1 and left.side == -1 and left.visible and right.visible,"lanes correspond to weapon cards")
 check(left.visible and not left.charging and left.progress == 0.25 and right.progress == 0.75,"independent sub lock")
 a.arsenal.charge = 2.5
 a.arsenal.lock_progress[1] = 1
 Aim.refresh(screen)
 check(right.complete and left.complete and aim.full and aim.color == Aim.READY_COLOR,"both complete with green center")
 a.arsenal.charge_slot = -1
 set_charge_duration(a,0,0)
 sub.lockSeconds = 0
 set_charge_duration(a,1,1)
 a.arsenal.secondary_charge = 0.4
 a.arsenal.secondary_charge_slot = 1
 Aim.refresh(screen)
 check(not right.visible and left.visible and is_equal_approx(left.progress,0.4),"secondary only")
 main.lockSeconds = 2.0
 a.arsenal.lock_progress[0] = 0.6
 Aim.refresh(screen)
 check(right.visible and not right.charging and left.visible and left.charging,"main lock with sub charge")
 a.arsenal.locked[0] = true
 Aim.refresh(screen)
 check(not right.visible and not right.charging and left.charging,"overheat hides only its own lock")
 check(primary.state == Aim.WeaponMeter.State.HOT_LOCK and is_equal_approx(primary.readiness,0.34),"overheat state")
 sub.lockSeconds = 2.0
 set_charge_duration(a,1,0)
 Aim.refresh(screen)
 a.arsenal.locked[0] = false
 Aim.refresh(screen)
 check(left.visible and right.visible and not left.charging and not right.charging,"two missiles")
 check(not aim.full and aim.color == Color.WHITE,"incomplete main lock clears charge completion")
 a.arsenal.lock_progress[0] = 1
 a.arsenal.lock_progress[1] = 0.49
 Aim.refresh(screen)
 check(aim.full and aim.color == Aim.READY_COLOR and right.complete and not left.complete,"main missile completion independent of sub")
 a.arsenal.locked[0] = true
 Aim.refresh(screen)
 check(not right.visible and not aim.full and aim.color == Color.WHITE,"overheat clears completed missile cue")
 a.arsenal.locked[0] = false
 set_charge_duration(a,0,1.0)
 set_charge_duration(a,1,1.0)
 main.lockSeconds = 0.0
 sub.lockSeconds = 0.0
 Aim.refresh(screen)
 check(left.visible and left.charging and not right.visible and right.progress==0,"two charges without stale progress")
 a.arsenal.locked[0] = false
 set_charge_duration(a,0,0.0)
 set_charge_duration(a,1,0.0)
 a.arsenal.weapon_ready[1] = a.arsenal.plans[1].cooldown * 0.75
 Aim.refresh(screen)
 check(secondary.visible and primary.paired and secondary.paired,"two resources even without charge meters")
 check(primary.readiness == 1 and is_equal_approx(secondary.readiness,0.25),"secondary cooldown only")
 var half_bar := Aim.WeaponMeter.BAR_WIDTH / 2
 check(primary.bar_pixels == half_bar and secondary.bar_pixels == half_bar / 4,"independent half widths")
 a.arsenal.weapon_ready[0] = a.arsenal.plans[0].cooldown * 0.5
 Aim.refresh(screen)
 check(primary.bar_pixels == half_bar / 2 and secondary.bar_pixels == half_bar / 4,"simultaneous cooldowns")
 a.arsenal.weapon_ready[0] = 0.0
 check(secondary.heat < 0 and primary.heat > 0,"ballistic side has no heat arc")
 check(primary.paired and secondary.rounds.size()>0,"mixed weapon arc and pips")
 a.arsenal.weapon_ready[1] = 0.0
 a.arsenal.reloads[1] = a.arsenal.plans[1].reload_time * 0.4
 Aim.refresh(screen)
 check(secondary.state == Aim.WeaponMeter.State.RELOAD and is_equal_approx(secondary.readiness,0.6),"sub reload uses its own duration")
 check(secondary.tint == Aim.RELOAD_COLOR and primary.tint == Aim.READY_COLOR,"only reloading side turns yellow")
 a.arsenal.reloads[1] = 0.0
 sub.heat = {"perShot":20,"fullCharge":70}
 sub.type = "beam"
 set_charge_duration(a,1,1.0)
 a.arsenal.secondary_charge = 1.0
 a.arsenal.secondary_charge_slot = 1
 a.arsenal.heats[1] = 38
 Aim.refresh(screen)
 check(primary.paired and secondary.paired and secondary.rounds.is_empty(),"split inner ring for two heat sources")
 check(secondary.tint == Aim.READY_COLOR and is_equal_approx(secondary.heat,0.38),"full charge does not imply reload")
 check(is_equal_approx(primary.heat,0.66) and primary.tint == Aim.READY_COLOR,"separate heat values")
 a.arsenal.locked[1] = true
 a.arsenal.heats[1] = 87
 Aim.refresh(screen)
 check(secondary.state == Aim.WeaponMeter.State.HOT_LOCK and is_equal_approx(secondary.readiness,0.13),"secondary recovers from overheat")
 check(secondary.tint == Aim.HOT and primary.tint == Aim.READY_COLOR,"only overheated side turns red")
 check(primary.state == Aim.WeaponMeter.State.READY,"sub overheat does not block main")
 main.heat = null
 main.type = "shell"
 Aim.refresh(screen)
 check(primary.heat < 0 and secondary.heat > 0,"sub-only heat no primary arc")
 check(primary.rounds.size()>0 and secondary.paired,"sub heat alongside main magazine")
 main.heat = {"perShot":20}
 Aim.refresh(screen)
 check(primary.rounds.is_empty() and secondary.state == Aim.WeaponMeter.State.HOT_LOCK,"re-split without changing sub heat")
 main.heat = null
 a.arsenal.locked[1] = false
 sub.heat = null
 sub.type = "shell"
 set_charge_duration(a,1,0.0)
 a.ammo[1] = 0
 a.arsenal.reserves[1] = 0
 Aim.refresh(screen)
 check(secondary.state == Aim.WeaponMeter.State.EMPTY and secondary.readiness == 0,"empty secondary cannot look ready")
 sub.requiresIntactShield = true
 a.shield_hp = 0
 Aim.refresh(screen)
 check(secondary.state == Aim.WeaponMeter.State.BLOCKED and primary.state == Aim.WeaponMeter.State.READY,"part damage only blocks dependent slot")
 check(secondary.bar_pixels == 0 and primary.bar_pixels == half_bar,"broken weapon loses only its half")
 var plan = a.arsenal.plans[0]
 var cooldown = plan.cooldown
 var repeat = plan.primary_repeat
 plan.cooldown = 0.075
 plan.primary_repeat = true
 a.order_fire = true
 a.arsenal.weapon_ready[0] = 0.035
 Aim.refresh(screen)
 check(primary.bar_pixels == half_bar,"held rapid fire stays steady")
 a.arsenal.switch_remaining = float(main.get("tuning",{}).get("switchTime",0.2))*0.5
 a.arsenal.weapon_ready[0] = a.arsenal.switch_remaining
 Aim.refresh(screen)
 check(primary.bar_pixels == half_bar / 2,"switch delay uses equip time even when holding rapid fire")
 a.arsenal.switch_remaining = 0
 a.arsenal.weapon_ready[0] = 0
 a.order_fire = false
 plan.cooldown = cooldown
 plan.primary_repeat = repeat
 a.arsenal.combo = 0
 a.arsenal.combo_slot = 0
 Aim.refresh(screen)
 check(primary.state == Aim.WeaponMeter.State.BUSY and primary.bar_pixels == 0,"no ready cue during a swing")
 a.arsenal.combo = -1
 set_charge_duration(a,0,1.0)
 main.heat = {"perShot":25}
 a.secondary_slot = -1
 Aim.refresh(screen)
 check(not left.visible and not right.visible,"idle charge has no outer arc")
 check(not secondary.visible and not primary.paired,"switch restores single track")
 check(primary.bar_pixels == Aim.WeaponMeter.BAR_WIDTH,"single ready weapon spans the full strip")
 a.arsenal.weapon_ready[0] = a.arsenal.plans[0].cooldown * 0.5
 Aim.refresh(screen)
 check(primary.bar_pixels == half_bar,"single cooldown uses whole width")
 a.arsenal.weapon_ready[0] = 0
 a.secondary_slot = 0
 Aim.refresh(screen)
 check(not secondary.visible and not primary.paired,"do not duplicate a shared slot")
 aim.confirm_hit()
 aim._process(0.08)
 check(aim.hit.visible and aim.hit.modulate.a < 1.0,"hit fades")
 aim.confirm_hit()
 check(aim.hit.modulate.a == 1.0,"consecutive hit resets effect")
 aim._process(0.17)
 check(not aim.hit.visible and not aim.is_processing(),"effect goes idle")
 screen.spectating = true
 Aim.refresh(screen)
 check(not aim.visible,"spectator")
 screen.queue_free()
 world.queue_free()
 await process_frame
 print("RETICLE ",checks," checks, ",failures," failures")
 quit(1 if failures else 0)
