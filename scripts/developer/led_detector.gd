extends RefCounted
## Authoring only. Runtime uses saved pixel indices, never a brightness search.

static func eligible(path: String) -> bool:
	var name := path.get_file().to_lower()
	for token in ["_head","_eye","_close","saber","sword","blade","heat","axe","boost","flame","effect","_icon","_shadow"]:
		if name.contains(token): return false
	return true

static func detect(path: String, image: Image) -> Array:
	if image == null or not eligible(path): return []
	var weapon := path.contains("/equipment/")
	var w := image.get_width()
	var h := image.get_height()
	var pending := {}
	for y in h:
		for x in w:
			var c := image.get_pixel(x,y)
			if c.a < 0.95 or c.s < 0.35 or c.v < 0.55: continue
			# Include dim adjacent paint in the component area to reject armor panels.
			pending[y*w+x] = c
	var result := []
	for start in pending.keys():
		if not pending.has(start): continue
		var cluster := [start]
		var enclosed := true
		var peak := 0.0
		var border := 0.0
		var count := 0
		var queued := {start:true}
		var idx := 0
		while idx < cluster.size():
			var n: int = cluster[idx]
			idx += 1
			var c: Color = pending[n]
			pending.erase(n)
			peak = maxf(peak,c.v)
			for d in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
				var p: Vector2i = Vector2i(n%w,n/w)+d
				if p.x<0 or p.y<0 or p.x>=w or p.y>=h:
					enclosed = false
					continue
				var other := p.y*w+p.x
				if queued.has(other): continue
				if pending.has(other):
					cluster.append(other)
					queued[other] = true
					continue
				var edge := image.get_pixelv(p)
				if edge.a < 0.9: enclosed = false
				border += edge.v
				count += 1
		if not enclosed or count == 0 or peak < 0.80 or peak-border/count < 0.30: continue
		if cluster.size() > (6 if weapon else 4): continue
		var first: int = cluster[0]
		var hue := image.get_pixel(first%w,first/w).h * 360.0
		if not (hue >= 85 and hue <= 205 or weapon and ((hue >= 32 and hue <= 60) or (hue >= 315 and hue <= 350))): continue
		result.append_array(cluster)
	result.sort()
	return result
