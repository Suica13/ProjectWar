shader_type canvas_item;
render_mode unshaded;

// Keep the grip fixed. The strip carries the original palette on a moving spine.
uniform bool strip = false;
uniform vec2 energy;
uniform vec2 emitter;
uniform float flow_phase;
varying float local_y;
varying vec2 blade_px;

void vertex() {
	local_y = VERTEX.y;
	// Texture space follows the spine even when the blade bends or is mirrored.
	blade_px = (UV / TEXTURE_PIXEL_SIZE - emitter) * vec2(1.0, -1.0);
}

// A narrow head with a longer, soft wake. Positive distance runs toward the tip.
float stream(float distance_px, float phase, float spacing, float length_px) {
	float behind = (fract(phase - distance_px / spacing + 0.2) - 0.2) * spacing;
	return smoothstep(-1.6, 0.0, behind) * (1.0 - smoothstep(0.0, length_px, behind));
}

void fragment() {
	if (!strip) {
		if (local_y < 12.0) COLOR = vec4(0.0);
	} else {
		float flash = 1.0 - smoothstep(0.35, 1.0, energy.x);
		float light = 0.22 * energy.y + flash * 0.52;
		// Let the white core stay steady. Stagger the two flanks so the
		// emission reads as flowing filaments rather than flashing rings.
		float s = blade_px.y;
		float side = step(0.0, blade_px.x);
		float taper = smoothstep(0.0, 16.0, 47.0 - s);
		float lane = abs(blade_px.x) - (0.55 + 0.85 * taper);
		float phase = flow_phase + side * 0.47;
		float plume = stream(s, TIME * 4.25 + phase, 23.0, 10.0);
		float sparks = stream(s, TIME * 7.5 + phase * 1.37, 17.0, 4.0);
		float flow = plume * (1.0 - smoothstep(0.0, 1.8, abs(lane)))
			+ sparks * (1.0 - smoothstep(0.0, 0.95, abs(lane - 0.55)));
		flow *= smoothstep(0.65, 1.0, energy.x) * (1.0 - energy.y)
			* smoothstep(0.0, 2.0, s) * smoothstep(0.0, 5.0, 47.0 - s);
		COLOR.rgb = mix(COLOR.rgb, vec3(1.0), min(1.0, light * COLOR.a + flow * 0.49));
		COLOR.a = min(1.0, COLOR.a * (1.0 + light + flow * 0.60));
	}
}
