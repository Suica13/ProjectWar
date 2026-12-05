extends Label
var age:=0.0
func _process(delta:float) -> void:
	if not visible:age=0;return
	age+=delta;modulate.a=0.6+0.4*(0.5+0.5*sin(age*TAU/1.4))
