// The muzzle brake vents to both sides. The jet collapses before the two
// powder clouds finish expanding. Local +X is the firing direction.
vec3 sniper_launch(vec2 local, float t, float detail) {
	vec2 p = local * vec2(160.0, 102.0);
	float burn = 1.0 - smoothstep(0.045, 0.53, t);
	float spread = t * (2.0 - t);
	float n = cloud(p * vec2(0.066, 0.092) - vec2(5.2, sign(p.y) * 2.0) * spread);
	if (detail > 0.5) n = mix(n, cloud(p * 0.18 - t * vec2(10.0, 1.5)), 0.29);
	float x = clamp(p.x / (57.0 + 80.0 * burn), 0.0, 1.0);
	float cone = smoothstep(-3.0, 4.0, p.x) * (1.0 - smoothstep(0.61, 1.0, x));
	float width = (4.0 + 19.0 * x * (1.0 - x)) * (0.56 + n + 0.54 * burn);
	float jet = cone * (1.0 - smoothstep(0.10, 1.0, abs(p.y) / width));
	float needle = cone * exp(-abs(p.y) * 0.62);
	vec2 port = vec2(p.x, abs(p.y));
	float d = dot(port, vec2(0.25, 0.968));
	float offset = dot(port, vec2(-0.968, 0.25));
	float f = clamp(d / (48.0 + 35.0 * spread), 0.0, 1.0);
	float lobe = (1.0 - smoothstep(0.10, 1.0, abs(offset) / (3.0 + 32.0 * f * n)))
		* (1.0 - smoothstep(0.26, 1.0, f)) * smoothstep(-1.0, 4.0, d);
	float powder = length(vec2(offset - 1.5, d - 9.0 - 49.0 * spread) * vec2(0.77, 1.0));
	float mist = 1.0 - smoothstep(0.18, 1.0, powder / ((17.0 + 34.0 * spread) * (0.54 + n)));
	float halo = exp(-length(p * vec2(0.039, 0.051)));
	vec3 light = vec3(1.6, 0.61, 0.10) * (halo + 1.55 * jet + 1.93 * lobe);
	light += vec3(1.68, 1.43, 1.04) * (jet * jet + needle + lobe * lobe);
	return (light * burn + vec3(0.33, 0.29, 0.24) * mist * n * (1.0 - t))
		* (1.0 - smoothstep(0.80, 0.98, length(local)));
}

// Distances are measured behind the physical tip. A brass sabot, a thin
// incandescent tracer and the expanding air wake fit in a single moving quad.
vec3 sniper_round(vec2 uv, float span, float travel, float detail) {
	float x = (1.0 - uv.x) * span;
	float y = abs(uv.y - 0.5) * 42.0;
	float tip = smoothstep(0.0, 3.0, x);
	float jacket = (1.0 - smoothstep(19.0, 24.0, x)) * tip;
	float width = clamp(x * 0.26, 0.0, 3.25);
	float body = jacket * (1.0 - smoothstep(width - 0.62, width + 0.55, y));
	float heat = exp(-abs(x - 19.0) * 0.054 - y * 0.23) * tip;
	float u = clamp(x / 320.0, 0.0, 1.0);
	float fade = (1.0 - u) * (1.0 - u) * smoothstep(12.0, 22.0, x);
	float line = (1.0 - smoothstep(0.25, 2.3 - u, y)) * fade;
	vec3 light = vec3(1.26, 0.84, 0.29) * body + vec3(1.0, 0.87, 0.69) * body * step(y, 1.17);
	light += vec3(1.05, 0.48, 0.089) * (heat + 0.82 * exp(-y * 0.29) * fade);
	light += vec3(2.05, 1.58, 0.94) * line;
	if (detail > 0.5) {
		float drift = cloud(vec2((travel - x) * 0.041, uv.y * 2.4));
		float air = abs(y - 2.4 - sqrt(x) * (0.57 + drift * 0.41));
		float streak = (1.0 - smoothstep(0.2, 1.73, air)) * (0.29 + 0.71 * drift);
		light += vec3(0.65, 0.58, 0.43) * streak * fade;
	}
	return light * smoothstep(0.0, 9.0, span - x) * (1.0 - smoothstep(16.0, 20.9, y));
}

// Spall fans back towards the shooter. Each angular cell describes a
// different chip, so the cost stays fixed regardless of fragment count.
vec3 sniper_contact(vec2 local, float t, float detail) {
	vec2 p = local * vec2(121.0, 104.0);
	float r = length(p);
	float hit = exp(-t * 11.5);
	float surge = t * (2.0 - t);
	float glint = exp(-abs(p.x + p.y * 0.10) * 0.55 - abs(p.y) * 0.028);
	float core = exp(-length(p * vec2(0.095, 0.065)));
	vec3 light = hit * (vec3(4.0, 3.68, 3.03) * (core + glint) + vec3(1.9, 0.61, 0.12) * exp(-r * 0.035));
	float angle = atan(p.y, -p.x + 0.00001);
	float density = detail > 0.5 ? 5.6 : 3.0;
	float sector = angle * density;
	float seed = hash_cell(vec2(floor(sector), 0.73));
	float back = 1.0 - smoothstep(1.35, 2.00, abs(angle));
	float radius = 6.0 + surge * (19.0 + 88.0 * seed) * (0.55 + 0.45 * back);
	float extent = 2.3 + (1.0 - t) * (3.5 + fract(seed * 11.7) * 28.0);
	float side = abs(fract(sector) - 0.21 - 0.58 * fract(seed * 7.3)) * r / density;
	float tail = 1.0 - smoothstep(0.0, extent, abs(r - radius));
	float chip = 1.0 - smoothstep(0.4, 2.2, abs(r - radius));
	float spark = max(tail * step(r, radius), chip);
	float width = 0.32 + 0.59 * spark + 0.84 * fract(seed * 4.2);
	float shard = (1.0 - smoothstep(0.12, width, side)) * spark;
	vec3 metal = mix(vec3(1.86, 0.59, 0.11), vec3(2.8, 2.14, 1.16), chip);
	light += metal * shard * (0.10 + 0.90 * back) * (1.0 - smoothstep(0.12, 0.55 + 0.45 * seed, t));
	if (detail > 0.5) {
		float n = cloud((p + vec2(24.0 * surge, 0.0)) * 0.088);
		float dust = length(vec2(p.x + 17.0 * surge, p.y * 0.72));
		float puff = 1.0 - smoothstep(0.12, 1.0, dust / ((13.0 + surge * 39.0) * (0.54 + n)));
		light += vec3(0.40, 0.36, 0.30) * n * puff * (1.0 - t);
		// Short chips break away at slower speeds than the hot sparks.
		float debris = abs(r - radius * 0.58) * 0.61 + abs(fract(sector) - 0.48) * r / density;
		light += vec3(0.94, 0.55, 0.21) * (1.0 - smoothstep(0.35, 2.4, debris)) * n * back * (1.0 - t);
	}
	return light * (1.0 - smoothstep(0.83, 0.98, length(local)));
}
