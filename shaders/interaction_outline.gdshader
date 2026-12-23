shader_type canvas_item;
render_mode unshaded;
varying vec4 rim_color;

void vertex() {
	rim_color = COLOR;
}

void fragment() {
	float here = texture(TEXTURE, UV).a;
	// Two display pixels at normal zoom. Keep the rim visible on the low-res pass.
	vec2 d = max(TEXTURE_PIXEL_SIZE, fwidth(UV) * 2.0);
	float edge = 0.0;
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 0.785398163;
		edge = max(edge, texture(TEXTURE, UV + vec2(cos(a),sin(a))*d).a);
	}
	COLOR = vec4(rim_color.rgb, rim_color.a * smoothstep(0.15,0.7,edge) * (1.0-here));
}
