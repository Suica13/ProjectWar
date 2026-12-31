shader_type canvas_item;
render_mode unshaded, blend_add;

// The strip follows the live blade curve. Only the outer edge gets a hot core.
float streak(float radius, float center, float width) {
	return 1.0 - smoothstep(0.0, width, abs(radius-center));
}

// The strip has a fixed profile and lifetime. UV stores those integers
// alongside birth time in [0, 2) and distance down the blade in [0, 1].
uniform float trail_clock;

void vertex() {
	float life = floor(UV.x * 0.5) * 0.01;
	float age = mod(trail_clock - mod(UV.x, 2.0), 2.0);
	// A just-born sample can round a few microseconds past the uniform.
	// Live trails are trimmed after 0.34 s, never anywhere near a full period.
	if (age > 1.0) { age = 0.0; }
	float profile = floor(UV.y * 0.5);
	UV = vec2(profile, UV.y - 2.0 * profile);
	float strength = profile == 2.0 ? 0.58 : (profile == 3.0 ? 1.15 : 0.78);
	float fade = max(0.0, 1.0 - age / life);
	COLOR.a = floor(min(COLOR.a * fade * fade * strength, 1.0) * 255.0) / 255.0;
}

void fragment() {
	float y = clamp(UV.y,0.0,1.0);
	float energy;
	float core;
	if (UV.x < 0.5) {
		// Beam, from tip to grip. A second fine reflection trails the cutting edge.
		core = streak(y,0.048,0.044);
		energy = 0.41*(1.0-smoothstep(0.02,0.89,y)) + core*1.08 + 0.32*streak(y,0.16,0.022);
		energy *= smoothstep(0.0,0.045,y);
	} else if (UV.x < 1.5) {
		core = streak(y,0.048,0.048);
		energy = 0.45*sin(y*3.141593) + core + 0.52*streak(y,0.70,0.045);
	} else if (UV.x < 2.5) {
		core = streak(y,0.81,0.081);
		energy = 0.28*sin(y*3.141593) + core + 0.44*streak(y,0.53,0.048);
	} else {
		// Charged slash. Split the leading ridge into a hot rim and two filaments.
		core = streak(y,0.063,0.061);
		float ridge = 0.018*sin(COLOR.a*17.0);
		energy = 0.74*(1.0-smoothstep(0.03,0.91,y)) + core*1.26
			+ 0.62*streak(y,0.18+ridge,0.036) + 0.38*streak(y,0.39-ridge,0.021);
		energy *= smoothstep(0.0,0.038,y);
	}
	COLOR.rgb = mix(COLOR.rgb, vec3(1.0), core*0.52);
	COLOR.a *= energy;
}
