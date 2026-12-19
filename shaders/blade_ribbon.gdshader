shader_type canvas_item;
render_mode unshaded, blend_add;
void fragment() {
 float edge = sin(clamp(UV.y,0.0,1.0) * 3.14159265359);
 if (UV.x > 0.5) {
  float streak = exp(-abs(UV.y-0.77)*19.0);
  COLOR.rgb += vec3(0.82,0.68,0.46)*streak;
  edge = edge*0.82 + streak*0.92;
 }
 COLOR.a *= edge;
}
