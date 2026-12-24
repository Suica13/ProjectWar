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
 check(Aim.charge_color(0.49,false)==Color("ff605a"),"charge below half is red")
 check(Aim.charge_color(0.5,false)==Color("ffda50"),"half charge turns yellow")
 check(Aim.charge_color(0.99,false)==Color("ffda50"),"99 percent stays yellow")
 check(Aim.charge_color(0.9999,false)==Color("ffda50"),"do not signal completion early")
 check(Aim.charge_color(1.0,false)==Color("67f59f"),"full charge turns green")
 print("AI BOOST CHARGE failures=",failures);quit(failures)
