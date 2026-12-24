extends SceneTree

func _initialize(): call_deferred("run")
func run():
	var trails = load("res://scripts/components/blade_trails.gd")
	var checks := 0
	for style in [[0, 0.2], [0, 0.34], [5, 0.16]]:
		var strip = trails.Strip.new(Color.WHITE, style[1], style[0])
		var width: int = strip.stride
		for count in [2, 11, 7, 24, 3, 2]:
			strip.samples.resize(count)
			strip.points.resize(count * width)
			var uvs := PackedVector2Array()
			for row in count:
				for j in width:
					uvs.append(Vector2(strip.physical, float(j) / (width-1)))
			for base in [0, 1, 2, 3, 4, 29, 124, 750, 230, 8844, 3, 3]:
				var indices := PackedInt32Array()
				for row in count-1:
					for j in width-1:
						var n: int = base + row*width + j
						indices.append_array(PackedInt32Array([n,n+1,n+1+width,n,n+1+width,n+width]))
				strip.prepare(base)
				checks += 1
				if strip.indices != indices or strip.uvs != uvs:
					push_error("Ribbon differs at base %d, width %d, count %d" % [base, width, count])
					quit(1)
					return
	print("RIBBON PARITY ", checks, " checks, 0 failures")
	quit()
