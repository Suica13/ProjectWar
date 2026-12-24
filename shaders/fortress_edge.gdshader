shader_type canvas_item;

// Trace a single texel on the imported pixel grid, independent of zoom.
void fragment() {
	vec2 x = vec2(TEXTURE_PIXEL_SIZE.x, 0.0);
	vec2 y = vec2(0.0, TEXTURE_PIXEL_SIZE.y);
	float across = min(texture(TEXTURE, UV-x).a, texture(TEXTURE, UV+x).a);
	float along = min(texture(TEXTURE, UV-y).a, texture(TEXTURE, UV+y).a);
	float edge = step(0.32, COLOR.a) * (1.0 - step(0.72, min(across, along)));
	COLOR = vec4(0.025, 0.031, 0.041, edge);
}
