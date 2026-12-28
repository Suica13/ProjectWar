shader_type canvas_item;
render_mode unshaded, blend_mix;

uniform sampler2D turbulence : repeat_enable, filter_linear;
varying flat vec4 phase;

void vertex() {
	phase = INSTANCE_CUSTOM;
}

// The first quad is a brief reflection on the hull, not a fireball.
vec4 reflection(vec2 p, float age) {
	float t = age / 0.18;
	float falloff = max(0.0, 1.0 - length(p) / (0.58 + 0.41*t));
	float light = falloff * falloff * (1.0 - smoothstep(0.07, 1.0, t));
	return vec4(0.85, 0.94, 1.0, light * 0.65);
}

vec4 vent(vec2 p, float age, float seed, float medium, bool detailed) {
	bool space = medium > 1.5;
	bool water = medium > 0.5 && !space;
	float t = clamp(age / (space ? 0.36 : 0.61), 0.0, 1.0);
	float reach = 1.0 - exp(-8.2*t);
	float radius = length(p);
	// A hot fastener gives way before the pressure jet opens.
	float hot = 1.0 - smoothstep(0.025, 0.14, age);
	float glint = hot * (exp(-radius*0.14) + exp(-abs(p.y)*1.25-abs(p.x)*0.08));
	float lengthwise = smoothstep(-3.0, 4.0, p.x) * (1.0-smoothstep(10.0*reach, 40.0*reach+1.0, p.x));
	float core = lengthwise * exp(-abs(p.y)/(0.94+max(p.x,0.0)*0.12)) * (1.0-smoothstep(0.055,0.21,age));
	float mist = 0.0;
	if (detailed && t < 1.0) {
		vec2 q = p - vec2(40.0*reach + 6.0*t, sin(seed)*9.0*t);
		vec2 flow = q/91.0 + vec2(seed,seed*1.7);
		float noise = texture(turbulence,flow).r;
		noise = 0.76*noise + 0.24*texture(turbulence,flow*2.47+vec2(noise*0.21, t*0.36)).r;
		float edge = length(q / vec2(9.0+15.0*reach+8.0*t, 4.0+11.0*reach+8.0*t));
		float density = 1.0 - smoothstep(0.25,1.17,edge + (0.50-noise)*0.86);
		mist = density * (0.32+0.43*noise) * smoothstep(0.0,0.12,t) * (1.0-smoothstep(0.18,1.0,t));
		if (space) mist *= 0.45;
	}
	float sparks = 0.0;
	if (detailed && age < 0.33) {
		for (int i = 0; i < 4; i++) {
			float k = fract(seed*0.61+float(i)*0.382);
			float a = (k-0.5)*1.32;
			vec2 axis = vec2(cos(a),sin(a));
			float u = clamp(age / (0.19 + 0.14*fract(k*6.1)),0.0,1.0);
			float x = (1.0-pow(1.0-u,2.0)) * (39.0+34.0*fract(k*3.4));
			float r = length(p-axis*clamp(dot(axis,p),x-13.0*(1.0-u),x));
			sparks += (exp(-r*r*1.5)+0.38*exp(-r*0.56)) * (1.0-smoothstep(0.42,1.0,u));
		}
	}
	vec3 cold = water ? vec3(0.55,0.85,1.0) : vec3(0.77,0.88,0.95);
	vec3 metal = water ? vec3(0.85,0.98,1.0) : vec3(1.0,0.70,0.32);
	float alpha = mist + core + glint + sparks;
	vec3 color = cold*mist + vec3(0.97,1.0,1.0)*core + mix(metal,vec3(1.0),0.66)*glint + metal*sparks;
	// Keep the turbulent fringe clear of the quad's outer edge.
	float border = min(min(p.x+22.0,88.0-p.x),36.0-abs(p.y));
	return vec4(color / max(0.001,alpha), min(1.0,alpha)*smoothstep(0.0,6.0,border));
}

void fragment() {
	if (phase.z < -0.5) {
		COLOR = reflection(UV*2.0-1.0,phase.x);
	} else {
		vec2 p = (UV-vec2(0.2,0.5))*vec2(110.0,72.0);
		COLOR = vent(p,phase.x,phase.y,phase.z,phase.w>0.5);
	}
}
