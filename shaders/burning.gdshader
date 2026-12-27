shader_type canvas_item;
render_mode unshaded;
uniform sampler2D turbulence : filter_linear, repeat_enable;
varying flat vec4 fire;
varying vec2 local;

void vertex() {
	fire = INSTANCE_CUSTOM;
	local = VERTEX;
}

vec4 burn(vec2 p, float age, float seed, bool field) {
	// Fuel stays fixed to the ground. Two currents advect through it at
	// different speeds, stretching the hot spots into rising tongues.
	float scale = field ? 0.85 : 0.46;
	vec2 offset = vec2(seed, seed * 2.9);
	vec2 uv = p * scale;
	float fuel = texture(turbulence, uv * 0.48 + offset).r;
	float curl = texture(turbulence, uv * 0.28 - offset + vec2(0.0, age * 0.125)).r - 0.5;
	vec2 flow = uv + vec2(curl * 0.085, fuel * 0.05);
	float billow = texture(turbulence, flow * vec2(0.68, 0.38) + offset + vec2(0.0, 0.1875) * age).r;
	float detail = texture(turbulence, flow * vec2(1.52, 0.95) - offset + vec2(-0.0625, 0.4375) * age).r;
	float plume = billow * 0.69 + detail * 0.31;
	float dist = length(p);
	float spread = field ? 0.24 + 0.76 * smoothstep(0.0, 0.30, age) : 1.0;
	float edge = spread - dist + 0.21 * (fuel - 0.5) + 0.18 * curl;
	float bed = smoothstep(-0.04, 0.21, edge);
	float heat = (plume - 0.5) * 1.33 + (fuel - 0.5) * 0.84 + 0.37;
	heat += 0.13 * bed - 0.41 * (1.0 - smoothstep(-0.10, 0.25, edge));
	float tongues = smoothstep(-0.10, 0.12, edge + (plume - 0.53) * 0.46);
	float charcoal = field ? 0.47 : 0.06;
	float glow = smoothstep(-0.36, 0.20, edge);
	float flames = smoothstep(0.16, 0.57, heat) * tongues;
	// Short orange ignition front, followed by darker gaps between the hot coals.
	float flash = field ? 1.0 - smoothstep(0.04, 0.53, age) : 0.0;
	heat += flash * (0.63 - dist * 0.42);
	vec3 tint = mix(vec3(0.28,0.085,0.048),vec3(0.95,0.20,0.055),smoothstep(0.0,0.46,heat));
	tint = mix(tint,vec3(1.0,0.52,0.12),smoothstep(0.49,0.86,heat));
	tint = mix(tint,vec3(1.0,0.91,0.60),smoothstep(0.80,1.12,heat));
	float opacity = max(charcoal * bed, flames * (field ? 0.82 : 0.77));
	opacity = max(opacity, glow * (0.22 + 0.24 * plume));
	opacity = max(opacity, flash * tongues);
	// Leave armour details legible below the rising flame fronts.
	if (!field) {
		float hull = length(p - vec2(0.0,0.23));
		opacity *= mix(0.31, 1.0, smoothstep(0.15, 0.77, hull + curl * 0.22));
	}
	// Soft drifting smoke on the upper side of the footprint.
	float smoke = smoothstep(0.25,0.90,plume + curl) * (1.0 - smoothstep(0.76,1.34,length(p + vec2(0.0,0.15))));
	float soot = 0.34 * smoke * (1.0 - opacity);
	tint = mix(tint,vec3(0.22,0.20,0.19),soot / max(0.001, opacity + soot));
	return vec4(tint, opacity + soot);
}

void fragment() {
	vec4 result;
	if (fire.z > 1.5) {
		float intensity = 1.0 - smoothstep(0.1, 1.0, length(local));
		result = vec4(1.0, 0.88 - 0.46 * fire.x, 0.22, intensity);
	} else {
		result = burn(local * 1.5, fire.x, fire.w, fire.z > 0.5);
	}
	COLOR = vec4(result.rgb, result.a * fire.y);
}
