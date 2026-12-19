shader_type canvas_item;
render_mode unshaded, blend_add;
uniform float simulation_time = 0.0;
varying vec4 jet_state;
void vertex() { jet_state = INSTANCE_CUSTOM; }

void fragment() {
	// The nozzle is stationary in sprite space. Only the cooler gas bends.
	vec2 p = vec2(36.0 - UV.x*42.0, (UV.y-0.5)*36.0);
	float length_px = (23.5+0.23*sin(simulation_time*11.0))*jet_state.y;
	float x = p.x / length_px;
	float u = clamp(x,0.0,1.0);
	float y = abs(p.y - jet_state.w*7.0*u*u*jet_state.y);
	float width = mix(1.66,2.28,smoothstep(0.0,0.24,u))*(1.0-0.74*smoothstep(0.20,1.04,u));
	float radial = y / width;
	float exit_ramp = smoothstep(-1.2,0.6,p.x);
	float taper = 1.0-smoothstep(0.15,1.12,u);
	float gas = exp(-radial*radial*0.78)*taper;
	float core = exp(-radial*radial*2.7)*(1.0-smoothstep(0.0,0.52,u));
	float haze = exp(-y*0.57-abs(x-0.08)*2.2);
	vec3 hue = mix(vec3(0.19,0.47,1.0),vec3(1.0,0.21,0.09),jet_state.x);
	vec3 light = hue * (gas*0.75 + haze*0.35);
	light += mix(vec3(0.63,0.87,1.0),vec3(1.0,0.66,0.42),jet_state.x)*core*0.83;
	light += vec3(0.68,0.61,0.48)*exp(-abs(p.x)*0.64-y*0.75);
	light *= exit_ramp*(1.0-smoothstep(0.86,1.20,x))*(1.0-smoothstep(10.0,16.0,y));
	float alpha = min(1.0,max(light.r,max(light.g,light.b)));
	COLOR = vec4(light/max(alpha,0.001), alpha*jet_state.z);
}
