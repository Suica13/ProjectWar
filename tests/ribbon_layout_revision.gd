extends SceneTree

func _initialize(): call_deferred("run")
func run():
	var trails = load("res://scripts/components/blade_trails.gd")
	var checks := 0
	for style in [[0, 0.2, trails.Style.BEAM], [0, 0.21, trails.Style.HEAT], [0, 0.16, trails.Style.STRIKE], [5, 0.34, trails.Style.CHARGED], [10, 0.19, trails.Style.BEAM]]:
		var strip = trails.Strip.new(Color.WHITE, style[1], style[0], style[2])
		var width: int = strip.stride
		for count in [2, 11, 7, 24, 3, 2]:
			if not strip.samples.is_empty():
				strip.trim(maxi(1, strip.samples.size() - count + 1))
			strip.points.resize(count * width)
			while strip.samples.size() < count:
				var n: int = strip.samples.size()
				strip.samples.append(7199.95 + n / 60.0)
				strip.weights.append(float(n % 5) / 4.0)
			var uvs := PackedVector2Array()
			var colors := PackedColorArray()
			for row in count:
				var phase := fmod(strip.samples[row], 2.0)
				for j in width:
					uvs.append(Vector2(2 * roundi(style[1]*100) + phase, 2 * style[2] + float(j) / (width-1)))
					colors.append(Color(Color.WHITE, strip.weights[row]))
			for base in [0, 1, 2, 3, 4, 29, 124, 750, 230, 8844, 3, 3]:
				var indices := PackedInt32Array()
				for row in count-1:
					for j in width-1:
						var n: int = base + row*width + j
						indices.append_array(PackedInt32Array([n,n+1,n+1+width,n,n+1+width,n+width]))
				strip.prepare(base)
				checks += 1
				if strip.indices != indices or strip.uvs != uvs or strip.colors != colors:
					push_error("Ribbon differs at base %d, width %d, count %d" % [base, width, count])
					quit(1)
					return
	print("RIBBON PARITY ", checks, " checks, 0 failures")
	quit()
