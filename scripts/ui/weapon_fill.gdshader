shader_type canvas_item;
render_mode unshaded;

uniform vec2 span = vec2(0.0, 1.0);
uniform float fill : hint_range(0.0, 1.0) = 1.0;
uniform bool recovering = false;
uniform bool flash = false;

void fragment() {
	float ink = dot(COLOR.rgb, vec3(0.299, 0.587, 0.114));
	vec3 empty = recovering ? vec3(1.0, 0.19, 0.16) : vec3(0.45);
	vec3 tint = UV.x < mix(span.x, span.y, fill) ? vec3(1.0) : empty;
	if (flash) {
		tint = vec3(1.0, 0.84, 0.12);
	}
	// Keep the dark pixel-art outlines readable over bright terrain.
	COLOR.rgb = ink < 0.07 ? vec3(0.055, 0.085, 0.1) : tint * min(1.0, 0.62 + ink * 0.45);
}
