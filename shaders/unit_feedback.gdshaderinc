// Flight motor. Local x = 0.72 is the nozzle, negative X points down the wake.
vec3 rocket_exhaust(vec2 p, float age) {
	float x = max(0.0, 0.72 - p.x);
	float n = cloud(vec2(x * 5.0 - age * 37.0, p.y * 4.0));
	float fuel = (1.0 - smoothstep(0.73, 0.82, p.x)) * (1.0 - smoothstep(0.2, 1.59, x));
	float width = 0.13 + 0.10 * exp(-x * 3.4) + 0.06 * n;
	float y = abs(p.y + 0.08 * (n - 0.5) * x) / width;
	float center = exp(-y * y * 1.8) * fuel;
	vec3 heat = mix(vec3(2.8, 0.48, 0.04), vec3(3.7, 2.8, 1.6), exp(-x * 2.45));
	return center * heat + vec3(1.35, 0.37, 0.05) * exp(-y * 0.84) * fuel * (0.6 + n);
}

// A few short discharges crawl over the hull. Quantize the path updates
// separately from the brightness envelope so arcs persist across frames.
vec3 electrical_fault(vec2 p, float clock, float dying, float detail) {
	float arcs = 0.0;
	float tick = floor(clock * 11.0);
	for (int i = 0; i < 3; i++) {
		if (i > 0 && detail < 0.5) break;
		float seed = tick + float(i) * 37.0;
		float a = seed * 2.39;
		vec2 dir = vec2(cos(a), sin(a));
		vec2 q = vec2(dot(p, dir), dot(p, vec2(-dir.y, dir.x)));
		float path = cloud(vec2(q.x * 8.0, seed)) - 0.5;
		path += (cloud(vec2(q.x * 25.0, seed + 0.31)) - 0.5) * 0.47;
		float dy = abs(q.y - 0.24 - path * 0.51);
		float line = exp(-dy * 109.0) * 2.4 + exp(-dy * 24.0) * 0.59;
		arcs += line * (1.0 - smoothstep(0.24, 0.72, abs(q.x))) * (0.63 + 0.32 * sin(seed + clock * 23.0));
	}
	vec3 light = vec3(0.28, 0.69, 1.7) * arcs + vec3(0.61, 0.74, 0.89) * arcs * arcs;
	if (dying > 0.5) light += vec3(1.28, 0.27, 0.035) * exp(-length(p) * 4.6) * (0.61 + 0.36 * sin(clock * 21.0));
	return light;
}

vec3 armor_shock(vec2 p, float t, float grade, float detail) {
	bool heavy = grade > 1.5;
	vec3 tint = heavy ? vec3(1.0, 0.24, 0.048) : vec3(1.0, 0.74, 0.27);
	if (grade < 0.5) tint = vec3(0.25, 0.69, 1.0);
	float r = length(p);
	float a = atan(p.y, p.x + 0.00001);
	float edge = 0.27 + 0.58 * (1.0 - exp(-4.5 * t));
	float breaks = smoothstep(-0.5, 0.62, sin(a * 4.0 - t * 3.0) + 0.3 * sin(a * 9.0));
	float wave = exp(-abs(r - edge) * 62.0) * breaks;
	float rays = pow(max(0.0, cos(a * (heavy ? 13.0 : 8.0))), 12.0);
	float surge = rays * exp(-abs(r - edge + 0.12) * 9.0);
	vec3 light = tint * (wave * 1.8 + surge * 2.2 + exp(-r * 3.6 - t * 5.0));
	if (detail > 0.5 && grade > 0.5) light += hot_fragments(p, t, 6.283, grade);
	if (heavy) light += vec3(1.7, 0.55, 0.12) * exp(-abs(r - edge + 0.16) * 54.0) * (1.0 - breaks);
	return light * (1.0 - smoothstep(0.13, 1.0, t));
}

// Ground has rolling secondary combustion, water has a cold spray front,
// vacuum has ballistic fragments with a brief, hot plasma flash.
vec3 unit_destruction(vec2 p, float t, float medium, float detail) {
	float r = length(p);
	float front = 1.0 - exp(-5.0 * t);
	float flare = exp(-t * 12.0);
	float angle = atan(p.y, p.x + 0.00001);
	float fan = angle * 6.3662;
	float seed = hash_cell(vec2(floor(fan), 5.1));
	float streak = exp(-abs(fract(fan) - 0.5) * 28.0);
	float radius = 0.08 + front * (0.36 + 0.53 * seed);
	float ray = streak * exp(-abs(r - radius) * 14.0);
	float wave = exp(-abs(r - 0.89 * front) * 52.0);
	vec2 q = p / (0.16 + 0.55 * front);
	float n = cloud(q * 4.7 + vec2(-t, 2.0*t));
	if (detail > 0.5) n = n * 0.55 + 0.31 * cloud(q * 10.0 + n * 2.0 - 2.0 * t) + 0.14 * cloud(q * 23.0 + t);
	float plume = 1.0 - smoothstep(0.24, 1.12, length(q) + (0.5 - n) * 1.25);
	vec3 light = vec3(3.0, 2.95, 2.7) * flare * (exp(-r * 3.0) + exp(-r * 10.0));
	if (medium > 1.5) {
		float plasma = plume * exp(-t * 4.6);
		light += vec3(4.9, 2.3, 0.75) * plasma + vec3(1.7, 2.8, 4.3) * plasma * plasma;
		light += vec3(1.52, 1.99, 2.68) * exp(-abs(p.y)*66.0 - abs(p.x)*1.78 - t*6.0);
		light += vec3(3.0, 1.33, 0.56) * ray * (1.0 - t);
		if (detail > 0.5) light += hot_fragments(p, t * 0.8, 6.283, 1.62);
	} else if (medium > 0.5) {
		float foam = wave + exp(-abs(r - 0.69 * front) * 58.0) * 0.55;
		float spray = plume * (0.23 + n) * (1.0 - t);
		ray *= seed * (0.41 + n) * (1.0 - smoothstep(0.21, 0.61, t));
		light += vec3(0.23, 0.75, 1.29) * (foam * (0.24 + n) + spray * 1.75);
		light += vec3(0.93, 1.54, 1.89) * (ray + spray * spray);
		if (detail > 0.5) {
			vec2 cell = (p + vec2(0.0, t * 0.49)) * 12.0;
			cell.x += 0.18 * sin(cell.y * 2.6 - t * 4.0);
			vec2 id = floor(cell);
			vec2 offset = vec2(hash_cell(id), hash_cell(id.yx + 42.0)) * 0.58 + 0.21;
			float bubble = abs(length(fract(cell) - offset) - 0.16 * hash_cell(id + 8.0));
			light += vec3(0.67, 0.93, 1.0) * exp(-bubble * 25.0) * plume * smoothstep(0.15,0.48,t) * smoothstep(0.21, 0.92, hash_cell(id + 0.39));
		}
	} else {
		float heat = plume * smoothstep(0.11, 0.73, n + 0.42 - t * 0.94);
		light += vec3(3.7, 0.74, 0.055) * heat + vec3(0.92, 1.84, 0.87) * heat * heat;
		light += vec3(0.68, 0.45, 0.25) * wave * (1.0 - t);
		light += vec3(0.38, 0.33, 0.29) * plume * (1.0 - n);
		if (detail > 0.5) light += hot_fragments(p, t, 6.283, 0.0) + hot_fragments(p.yx, max(0.0, t-0.12)*1.26, 6.283, 2.76) * smoothstep(0.12,0.2,t);
	}
	return light * (1.0 - smoothstep(0.42, 1.0, t));
}
