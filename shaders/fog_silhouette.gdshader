shader_type canvas_item;
render_mode unshaded;
varying vec4 team_color;

void vertex() {
	team_color = COLOR;
}

void fragment() {
	// A thin screen-space edge around the combined alpha, never the original RGB.
	vec2 d = clamp(fwidth(UV) * 1.45, TEXTURE_PIXEL_SIZE * 0.7, TEXTURE_PIXEL_SIZE * 4.0);
	vec2 diagonal = d * 0.7071;
	float body = texture(TEXTURE, UV).a;
	float rim = max(texture(TEXTURE, UV + vec2(d.x, 0.0)).a, texture(TEXTURE, UV - vec2(d.x, 0.0)).a);
	rim = max(rim, max(texture(TEXTURE, UV + vec2(0.0, d.y)).a, texture(TEXTURE, UV - vec2(0.0, d.y)).a));
	rim = max(rim, max(texture(TEXTURE, UV + diagonal).a, texture(TEXTURE, UV - diagonal).a));
	diagonal.y = -diagonal.y;
	rim = max(rim, max(texture(TEXTURE, UV + diagonal).a, texture(TEXTURE, UV - diagonal).a));
	float edge = smoothstep(0.12, 0.82, rim) * (1.0 - body);
	COLOR = vec4(team_color.rgb, team_color.a * (body + edge));
}
