shader_type canvas_item;
render_mode unshaded, blend_add;

uniform float gain = 0.36;
varying flat vec4 modulation;

void vertex() {
	modulation = COLOR;
	modulation.rgb *= 1.0 + 0.025 * sin(TIME * 3.0);
}

void fragment() {
	// The soft halo uses linear sampling. Preserve the exact lens footprint
	// when replacing the light lost to night shading on the underlying sprite.
	vec4 mask = texture(TEXTURE, UV);
	ivec2 px = clamp(ivec2(UV / TEXTURE_PIXEL_SIZE), ivec2(0), textureSize(TEXTURE, 0) - ivec2(1));
	float core = texelFetch(TEXTURE, px, 0).a;
	vec3 hue = mask.rgb / max(0.01, max(mask.r, max(mask.g, mask.b)));
	vec3 light = mask.rgb * gain + hue * core * max(0.0, gain - 0.36) * 1.15;
	COLOR = vec4(modulation.rgb * light, modulation.a);
}
