shader_type canvas_item;
render_mode unshaded;

// World-space waves share the scan clock. Keep a soft one-pixel edge at far zoom.
uniform float phase : hint_range(0.0, 1.0);
varying vec2 offset;

void vertex() {
	offset = VERTEX;
}

float band(float delta, float half_width, float aa) {
	return 1.0 - smoothstep(half_width - aa, half_width + aa, abs(delta));
}

void fragment() {
	float d = max(length(offset), 0.001);
	float aa = max(fwidth(d) * 0.65, 0.35);
	vec2 radial = offset / d;
	float turn = phase * TAU - 1.9;
	vec2 scan = vec2(cos(turn), sin(turn));
	float along = dot(radial, scan);
	float across = dot(radial, vec2(-scan.y,scan.x));
	float tail = smoothstep(0.04,1.0,along) * (1.0 - smoothstep(-0.05,0.02,across));
	float front = 15.0 + 121.0 * (1.0 - (1.0-phase)*(1.0-phase));
	float delta = d-front;
	float fade = smoothstep(0.0,0.065,phase) * (1.0-smoothstep(0.50,1.0,phase));
	float inside = smoothstep(7.0,29.0,d)*(1.0-smoothstep(-6.0,0.0,delta));
	float ray = band(across*d,0.65,aa) * step(0.0,along);
	float halo = (1.0-smoothstep(0.0,9.0,abs(delta)));
	float rim = band(delta,0.92,aa);
	float echo = band(delta+23.0,0.58,aa) * smoothstep(24.0,54.0,d);
	float head = smoothstep(0.98,1.0,along) * (1.0-smoothstep(0.0,7.0,abs(delta)));
	float trace = band(delta-4.0,0.64,aa) * tail;
	float energy = inside*(0.26*tail + 0.64*ray)
		+ rim*(0.39+0.48*tail) + echo*(0.17+0.16*tail) + 0.11*halo*halo + 0.43*trace + 0.45*head;
	vec3 aqua = mix(vec3(0.06,0.76,0.88),vec3(0.66,1.0,1.0),
		clamp(0.24*rim + 0.50*tail + 0.78*ray + 0.55*head,0.0,1.0));
	COLOR = vec4(aqua,clamp(energy,0.0,1.0)*fade*COLOR.a);
}
