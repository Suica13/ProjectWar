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
