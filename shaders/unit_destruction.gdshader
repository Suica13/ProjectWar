shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform sampler2D ground_sheet : source_color, filter_linear, repeat_disable;
uniform sampler2D water_sheet : source_color, filter_linear, repeat_disable;
uniform sampler2D space_sheet : source_color, filter_linear, repeat_disable;
varying vec4 animation;

void vertex() {
	animation = INSTANCE_CUSTOM;
}

// Tighten the bilinear footprint slightly at magnification. Clamp to texel
// centers in each frame so even the outside edge cannot sample the next one.
vec4 sample_pair(sampler2D sheet, vec2 uv) {
	vec2 size = vec2(textureSize(sheet, 0));
	vec2 cell = vec2(size.x / animation.z, size.y);
	vec2 p = clamp(uv * cell - 0.5, vec2(0.0), cell - 1.0);
	vec2 f = fract(p);
	p = floor(p) + mix(f, smoothstep(vec2(0.0), vec2(1.0), f), 0.40) + 0.5;
	float frame = floor(animation.x);
	p.x += frame * cell.x;
	vec4 a = texture(sheet, p / size);
	vec4 b = texture(sheet, (p + vec2(frame < animation.z - 1.0 ? cell.x : 0.0, 0.0)) / size);
	// Blending premultiplied samples keeps the main silhouette solid.
	return mix(vec4(a.rgb * a.a, a.a), vec4(b.rgb * b.a, b.a), fract(animation.x));
}

void fragment() {
	vec4 result;
	if (animation.y > 1.5) result = sample_pair(space_sheet, UV);
	else if (animation.y > 0.5) result = sample_pair(water_sheet, UV);
	else result = sample_pair(ground_sheet, UV);
	// The first two frames of the space sheet have amber cores. Keep the
	// white highlights but shift warm pixels to pink for ship secondaries.
	if (animation.y > 2.5 && result.g > result.b) {
		float warm = result.g - result.b;
		result.gb += vec2(-0.62, 0.88) * warm;
	}
	COLOR = result * animation.w;
}
