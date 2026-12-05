from pathlib import Path
p=Path('scripts/components/blade_trails.gd');s=p.read_text(encoding='utf-8');a=s.index('func _draw()');s=s[:a]+'''func _draw() -> void:
	for record in records.values():
		var samples: Array = record.samples
		for index in range(1, samples.size()):
			var previous: Dictionary = samples[index - 1]; var current: Dictionary = samples[index]
			var before := pow(maxf(0, 1 - (clock-float(previous.time))/0.28),2)*0.3
			var after := pow(maxf(0, 1 - (clock-float(current.time))/0.28),2)*0.3
			for band in range(12):
				var u := band/12.0; var v := (band+1)/12.0
				var points := PackedVector2Array([Vector2(previous.a).lerp(previous.b,u),Vector2(previous.a).lerp(previous.b,v),Vector2(current.a).lerp(current.b,v),Vector2(current.a).lerp(current.b,u)])
				if absf((points[1]-points[0]).cross(points[3]-points[0])) < 0.001: continue
				var tint: Color = record.color.lerp(Color.WHITE,0.3)
				var colors := PackedColorArray([Color(tint,before*sin(PI*u)),Color(tint,before*sin(PI*v)),Color(tint,after*sin(PI*v)),Color(tint,after*sin(PI*u))])
				draw_primitive(PackedVector2Array([points[0],points[1],points[2]]),PackedColorArray([colors[0],colors[1],colors[2]]),PackedVector2Array())
				draw_primitive(PackedVector2Array([points[0],points[2],points[3]]),PackedColorArray([colors[0],colors[2],colors[3]]),PackedVector2Array())
''';p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_world.gd');s=p.read_text(encoding='utf-8').replace('var blade_trails','var propulsion_fx\nvar blade_trails');s=s.replace('combat_fx = load(', 'propulsion_fx = load("res://scripts/components/propulsion_effects.gd").new(); propulsion_fx.world = self; add_child(propulsion_fx)\n\tcombat_fx = load(');s=s.replace('blade_trails.step(delta)','blade_trails.step(delta)\n\tpropulsion_fx.step(delta)');s=s.replace('"boostStart": "Boost_Start",','"boostStart": "Boost_Start", "landing": "Landing_1",');p.write_text(s,encoding='utf-8')
