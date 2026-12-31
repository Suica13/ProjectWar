shader_type canvas_item;
render_mode unshaded;
varying float flash;
void vertex(){
    UV = (clamp(UV,vec2(0.003),vec2(0.997)) + INSTANCE_CUSTOM.xy) * 0.125;
    flash = INSTANCE_CUSTOM.z;
}
void fragment(){
    vec4 tex = texture(TEXTURE,UV);
    COLOR = vec4(mix(tex.rgb,vec3(1.0,0.73,0.39),flash), tex.a);
}
