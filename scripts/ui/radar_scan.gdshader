shader_type canvas_item;
render_mode unshaded;
uniform float view_min = 0.0;
uniform float view_max = 1.0;
void fragment() {
 float sweep = mod(TIME, 2.0) / 2.0;
 float band = (1.0 - smoothstep(0.0, 0.10, abs((UV.y-view_min)/max(0.001,view_max-view_min) - sweep)));
 vec2 uv = UV;
 uv.x += sin(UV.y * 170.0 + TIME * 28.0) * 0.0015 * band;
 vec4 tex = texture(TEXTURE, uv);
 COLOR = tex;
 COLOR.rgb += vec3(0.18, 0.40, 0.34) * band * 0.24;
}
