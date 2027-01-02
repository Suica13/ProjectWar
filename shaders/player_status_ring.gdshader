shader_type canvas_item;
render_mode unshaded;

// The geometry is a narrow band, so the transparent interior costs no fragments.
uniform vec2 remaining = vec2(1.0);
uniform bool overheated = false;
varying vec2 point;

void vertex() {
	point = VERTEX;
}

void fragment() {
	float radius = length(point);
	float aa = max(0.25, 0.5 * fwidth(radius));
	bool upper = point.y < 0.0;
	float fraction = upper ? remaining.x : remaining.y;
	// Both gauges share the horizontal diameter and fill from left to right.
	float angle = atan(abs(point.y), -point.x);
	float active = 1.0 - smoothstep(-aa, aa, (angle - fraction * PI) * radius);
	if (fraction <= 0.0 || fraction >= 1.0) {
		active = step(1.0, fraction);
	}
	vec4 tint = upper ? vec4(1.0, 0.29, 0.47, 0.88) : vec4(0.04, 0.92, 1.0, 0.9);
	if (!upper && overheated) {
		tint = vec4(1.0, 0.22, 0.06, 0.94);
	}
	COLOR = mix(vec4(1.0, 1.0, 1.0, 0.42), tint, active);
	if (remaining.x >= 1.0 && remaining.y >= 1.0 && !overheated) {
		COLOR.a = 0.35;
	}
	float width = mix(1.1, 2.5, active);
	COLOR.a *= 1.0 - smoothstep(width - aa, width + aa, abs(radius - 169.0));
}
