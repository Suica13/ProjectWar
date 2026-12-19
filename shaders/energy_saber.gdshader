shader_type canvas_item;
render_mode unshaded;

// Keep the grip fixed. The strip carries the original palette on a moving spine.
uniform bool strip = false;
uniform vec2 energy;
varying float local_y;

void vertex() {
	local_y = VERTEX.y;
}

void fragment() {
	if (!strip) {
		if (local_y < 12.0) COLOR = vec4(0.0);
	} else {
		float flash = 1.0 - smoothstep(0.35, 1.0, energy.x);
		float light = 0.22 * energy.y + flash * 0.52;
		COLOR.rgb = mix(COLOR.rgb, vec3(1.0), light * COLOR.a);
		COLOR.a = min(1.0, COLOR.a * (1.0 + light));
	}
}
