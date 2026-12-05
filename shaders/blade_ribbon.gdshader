shader_type canvas_item;
render_mode unshaded, blend_add;
void fragment() {
 COLOR.a *= sin(clamp(UV.y,0.0,1.0) * 3.14159265359);
}
