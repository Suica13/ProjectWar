extends SceneTree
var AI
var Aim
var failures := 0
func check(ok: bool, title: String):
 print("PASS: " if ok else "FAIL: ", title)
 if not ok: failures += 1
func _initialize(): call_deferred("run")
func run():
 AI=load("res://scripts/components/battle_ai.gd")
 Aim=load("res://scripts/ui/battle_aim.gd")
 var state := {}
 check(AI.update_boost(state,0,true,false,true),"boost starts when ready")
 check(AI.update_boost(state,0.1,false,false,true),"transient demand loss does not flicker boost")
 check(not AI.update_boost(state,0.2,true,true,true),"safety stop immediately interrupts boost")
 check(not AI.update_boost(state,0.3,true,false,true),"restart blocked inside double-tap interval")
 check(AI.update_boost(state,0.81,true,false,true),"boost resumes after restart delay")
 var previous := false
 var last_start := -10.0
 var safe := true
 for i in range(600):
  var now := 2.0+i/60.0
  var current: bool = AI.update_boost(state,now,i%2==0,false,true)
  if current and not previous:
   if now-last_start <= 0.3: safe=false
   last_start=now
  previous=current
 check(safe,"oscillating AI demand cannot create double-tap evasion")
 check_drive()
 check(Aim.charge_color(0.49,false)==Color("ff605a"),"charge below half is red")
 check(Aim.charge_color(0.5,false)==Color("ffda50"),"half charge turns yellow")
 check(Aim.charge_color(0.99,false)==Color("ffda50"),"99 percent stays yellow")
 check(Aim.charge_color(0.9999,false)==Color("ffda50"),"do not signal completion early")
 check(Aim.charge_color(1.0,false)==Color("67f59f"),"full charge turns green")
 print("AI BOOST CHARGE failures=",failures);quit(failures)

func check_drive() -> void:
 var memory: Dictionary = {}
 var active := false
 var hold_until := 0.0
 var resume_at := 0.0
 var mismatch := -1
 for i in 600:
  var now := i / 60.0
  var wants := i % 109 < 18 or i % 109 >= 53
  var stop := i % 97 == 64
  var ready := i % 113 < 80
  if active:
   if stop or (not wants and now >= hold_until):
    active = false
    resume_at = now + 0.6
  elif ready and wants and not stop and now >= resume_at:
   active = true
   hold_until = now + 0.45
  var result: bool = AI.update_boost(memory,now,wants,stop,ready)
  if result != active or memory.get("boost_hold_until",0.0) != hold_until or memory.get("boost_restart_at",0.0) != resume_at:
   mismatch = i
   break
 check(mismatch == -1,"boost release, heat and restart timings match 600 ordered decisions, mismatch frame %d" % mismatch)
 var unit = preload("res://scripts/core/battle_backend.gd").required("WarUnitState")
 var drive = preload("res://scripts/core/battle_backend.gd").required("WarAiDrive")
 unit.maximum_hp = 10000.0
 for p in 3:
  unit.hp = [1800.0,3000.0,4200.0][p]
  check(not drive.retreat(unit,p,false,false),"retreat threshold exclusive %d" % p)
  unit.hp -= 1.0
  check(drive.retreat(unit,p,false,false),"low HP retreat %d" % p)
  unit.hp = 8500.0 if p == 2 else 9500.0
  check(not drive.retreat(unit,p,true,false),"return threshold inclusive %d" % p)
  check(drive.retreat(unit,p,false,true),"empty ranged inventory forces retreat %d" % p)
  unit.hp -= 1.0
  check(drive.retreat(unit,p,true,false) and not drive.retreat(unit,p,false,false),"retain prior decision in recovery band %d" % p)
