shader_type canvas_item;
render_mode unshaded, blend_add;
uniform float simulation_time = 0.0;
varying vec4 jet_state;
void vertex() { jet_state = INSTANCE_CUSTOM; }
void fragment() {
 vec2 p = vec2(UV.x * 42.0 - 36.0, (UV.y - 0.5) * 36.0);
 float pulse = 1.0 + 0.05*sin(simulation_time*39.0) + 0.03*sin(simulation_time*67.0);
 float jet_length = 17.0*pulse*jet_state.y;
 float u = -p.x/max(jet_length,0.01);
 float sway = sin(simulation_time*24.0+jet_state.w)*0.35;
 float shell_width = mix(1.7,0.0,clamp(u,0.0,1.0)) + sin(clamp(u,0.0,1.0)*3.14159265)*1.15;
 float edge = 1.0-smoothstep(max(0.0,shell_width-0.35),shell_width+0.2,abs(p.y));
 float along = smoothstep(-0.03,0.02,u)*(1.0-smoothstep(0.65,1.0,u));
 vec3 sheath = mix(vec3(0.275,0.627,1.0),vec3(1.0,0.196,0.275),jet_state.x);
 vec3 hot = mix(vec3(0.667,0.961,1.0),vec3(1.0,0.667,0.706),jet_state.x);
 vec3 tone = mix(vec3(1.0),hot,smoothstep(0.0,0.2,u));
 tone = mix(tone,sheath,smoothstep(0.2,0.65,u));
 float glow = pow(max(0.0,1.0-length(p-vec2(-4.0,0.0))/(jet_length*0.55)),2.0)*0.28;
 vec3 rgb = sheath*glow + tone*edge*along;
 for(int i=0;i<2;i++) {
  float reach = i==0?0.86:0.62;
  float width = i==0?1.2:0.65;
  float t=clamp(u/reach,0.0,1.0);
  float core_width=width*(1.0-t)*(1.0+0.3*sin(t*3.14159265));
  float core=(1.0-smoothstep(max(0.0,core_width-0.2),core_width+0.15,abs(p.y-sway*t*0.4)))*(1.0-t)*step(0.0,u)*step(u,reach);
  rgb+=mix(vec3(1.0),hot,t)*core*(i==0?0.52:0.82);
 }
 for(int i=0;i<2;i++) {
  float fraction=i==0?0.25:0.48;
  vec2 d=(p-vec2(-jet_length*fraction,sway*fraction))/vec2(1.1,0.55);
  rgb+=hot*(1.0-smoothstep(0.6,1.0,length(d)))*(0.16+0.04*sin(simulation_time*31.0));
 }
 COLOR=vec4(rgb,jet_state.z);
}
