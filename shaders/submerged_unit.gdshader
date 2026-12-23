shader_type canvas_item;
render_mode unshaded;

// Shared by every layer at this depth. Sample light in world space so it
// crosses the hull, arms and carried equipment without following their UVs.
uniform float depth = 10.0;
varying vec2 world_px;

void vertex() {
	world_px = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec3 paint = COLOR.rgb;
	float immersion = smoothstep(0.0, 9.0, depth);
	float deep = smoothstep(10.0, 20.0, depth);
	float lum = dot(paint, vec3(0.299, 0.587, 0.114));
	vec3 light = mix(vec3(0.70, 0.96, 1.0), vec3(0.44, 0.81, 0.96), deep);
	vec3 scatter = mix(vec3(0.115, 0.45, 0.53), vec3(0.09, 0.37, 0.49), deep);
	vec3 hull = mix(paint, vec3(lum), 0.17 + 0.18 * deep) * light;
	hull = mix(hull, scatter, 0.20 + 0.11 * deep);
	// Retain the bright edge of a dark plate against the blue pool floor.
	hull += vec3(0.05, 0.16, 0.18) * smoothstep(0.07, 0.68, lum);

	vec2 p = floor(world_px * 0.5) * vec2(0.118, 0.205);
	float t = TIME * 0.67;
	float wave = sin(p.y + 0.76 * sin(p.x + t) - t)
		+ 0.46 * sin(p.y * 1.47 - p.x * 0.7 + t);
	float crest = 1.0 - smoothstep(0.0, 0.29, abs(wave - 0.7));
	hull += vec3(0.47, 0.94, 1.0) * crest * (0.085 + 0.23 * lum) * (1.0 - 0.50 * deep);
	COLOR.rgb = mix(paint, hull, immersion);
}
