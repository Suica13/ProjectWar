extends Control
var actor
var screen
func _process(_delta: float):
 if not is_instance_valid(actor): hide(); return
 var abilities = actor.abilities
 visible = actor.hp > 0 and actor.entry_remaining <= 0 and not screen.deploying and screen.intro_remaining <= 0 and (abilities.active.is_empty() or abilities.charging_id == "ejection") and abilities.charge > 0
 if not visible: return
 var spec: Dictionary = abilities.by_id.get(abilities.charging_id,{})
 $Name.text = tr(str(spec.get("name","SYSTEM"))) + "  START"
 $Progress.value = clampf(abilities.charge,0,1)*100
 $Progress.modulate = Color("9bdcff")
