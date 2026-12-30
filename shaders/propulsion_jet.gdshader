shader_type canvas_item;
render_mode unshaded, blend_add;
uniform float simulation_time = 0.0;
instance uniform float normal_gain = 1.0;
varying vec4 jet_state;
void vertex() { jet_state = INSTANCE_CUSTOM; }

void fragment() {
	// The nozzle is stationary in sprite space. Only the cooler gas bends.
	vec2 p = vec2(36.0 - UV.x*42.0, (UV.y-0.5)*36.0);
	if (jet_state.x > 0.5) {
		float phase = simulation_time*25.13274;
		float surge = 0.5 + 0.5*sin(phase);
		float d = p.x/jet_state.y;
		float t = max(d,0.0)/(29.0+3.0*surge);
		float r = abs(p.y-jet_state.w*7.0*t*t*jet_state.y);
		float gate = smoothstep(-0.85,0.35,d)*(1.0-smoothstep(0.72,1.0,t));
		float w = (1.65+0.26*surge)*(1.0-0.91*t);
		float q = r/max(w,0.1);
		float edge = d-0.49*r*r;
		float shell = smoothstep(-0.55,0.4,edge)*exp(-max(edge,0.0)*0.17-r*r*0.062);
		float lip = d-0.115*r*r;
		float crown = smoothstep(-0.42,0.25,lip)*exp(-max(lip,0.0)*0.39-r*r*0.044);
		vec3 hot = vec3(1.0,0.072,0.025)*exp(-q*q*0.58-1.65*t);
		hot += vec3(1.0,0.60,0.10)*exp(-q*q*1.4-4.2*t);
		hot += vec3(1.1,1.25,0.84)*exp(-q*q*2.3-9.0*t);
		hot += vec3(1.0,0.36,0.044)*(shell*0.48+crown*0.83)*(0.86+0.28*surge);
		hot += vec3(0.34,0.032,0.009)*exp(-0.58*r-2.0*t);
		hot *= gate;
		float intensity = min(1.0,max(hot.r,max(hot.g,hot.b)));
		COLOR = vec4(hot/max(intensity,0.001),intensity*jet_state.z);
	} else {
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
		float gain = normal_gain * alpha * jet_state.z;
		COLOR = vec4(light/max(alpha,0.001) * max(1.0,gain), min(1.0,gain));
	}
}
