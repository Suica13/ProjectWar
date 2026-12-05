extends VBoxContainer
var actor
var screen
func _process(_delta: float):
 if not is_instance_valid(actor): hide(); return
 var abilities = actor.abilities
 visible = actor.hp > 0 and actor.entry_remaining <= 0 and not screen.deploying and screen.intro_remaining <= 0 and (not abilities.active.is_empty() or abilities.charge > 0)
 if not visible: return
 var active: bool = not abilities.active.is_empty()
 var spec: Dictionary = abilities.active if active else abilities.by_id.get(abilities.charging_id,{})
 $Name.text = str(spec.get("name","SYSTEM")) + ("  %ds" % ceili(abilities.remaining) if active else "  START")
 $Progress.value = clampf(abilities.remaining/maxf(0.01,float(spec.get("duration",60))) if active else abilities.charge,0,1)*100
 $Progress.modulate = Color("e87979") if active else Color("9bdcff")
