// One 75 ms discharge. Offset the white spear and two gas vents through
// the rotating ports, leaving a little amber heat between the bright peaks.
vec3 rotary_flash(vec2 p, float t, float detail) {
	float turn = t * 3.0;
	float port = floor(turn);
	float age = fract(turn);
	float side = port < 0.5 ? -1.0 : (port < 1.5 ? 1.0 : 0.0);
	float pressure = 1.0 - smoothstep(0.03, 1.06, age);
	float reach = (78.0 - 14.0 * side) * (0.28 + 0.72 * pressure);
	p.y -= side * 4.7;
	float heat = detail * (cloud(p*vec2(0.13,0.23)-vec2(9.0*turn,port))-0.5);
	float x = clamp(p.x / reach, 0.0, 1.0);
	float tip = smoothstep(-2.0, 2.0, p.x) * (1.0 - smoothstep(0.82, 1.0, x));
	float width = (0.32 + 9.8 * (1.0 - x) * (0.4 + x + heat*0.38)) * (0.42 + pressure);
	float jet = tip * (1.0 - smoothstep(0.12, 1.0, abs(p.y) / width));
	float spear = tip * exp(-abs(p.y)*0.95);
	vec2 vent = vec2(p.x, abs(p.y));
	float d = dot(vent, vec2(0.54, 0.84));
	float flare = dot(vent, vec2(-0.84, 0.54));
	float span = 25.0 + 8.0 * sign(p.y) * side + 7.0 * age;
	float lobe = clamp(d / span, 0.0, 1.0);
	float fringe = 4.5*heat + 1.3*sin(0.8*d+port);
	float gas = (1.0 - smoothstep(0.17, 1.0, abs(flare + fringe) / (0.55 + 31.0*lobe*(1.0-lobe)))) *
		smoothstep(-1.0, 4.0, d) * (1.0 - smoothstep(0.65, 1.0, lobe));
	float halo = exp(-length(p * vec2(0.055, 0.071)));
	float glow = exp(-abs(p.y)*0.15) * tip;
	float flame = (1.34*jet + gas) * (0.36 + 0.84*pressure);
	vec3 color = vec3(1.0,0.29,0.024) * (halo*(0.74+pressure) + glow*pressure);
	color += vec3(2.85,1.32,0.21)*flame + vec3(1.45,1.28,0.93)*smoothstep(0.48,1.14,flame);
	color += vec3(1.4,1.0,0.58)*spear;
	// Blown powder and the two edges of the vent fan retain their own
	// direction as the next port fires. No circular shock ring.
	if (detail > 0.5) {
		float sparks = 0.0;
		for (int i = 0; i < 6; ++i) {
			float k = float(i);
			float cycle = fract(t+0.152*k);
			float a = (0.36+1.03*fract(k*0.71+0.34)) * (mod(k,2.0)*2.0-1.0);
			vec2 ray = vec2(cos(a),sin(a));
			float lead = (13.0 + cycle*58.0)*(0.70 + fract(0.37*k)*0.46);
			vec2 q = p - ray*clamp(dot(p,ray),lead-9.0+5.0*cycle,lead);
			sparks += (1.0-smoothstep(0.0,1.6,length(q)))*(1.0-cycle);
		}
		float lip = abs(flare - 8.0*lobe);
		float rim = exp(-lip*1.3)*smoothstep(0.0,8.0,d)*(1.0-smoothstep(span,span*1.37,d));
		color += vec3(2.8,1.35,0.26)*(sparks + rim*pressure);
	}
	return color * (1.0-smoothstep(0.89,1.0,t));
}

// All three needles are contained in the same moving quad. x is distance
// behind the leading round, so near walls the tail never crosses the nose.
vec3 rotary_needle(float x, float y, float span, float gain) {
	float u = clamp(x/span,0.0,1.0);
	float envelope = smoothstep(0.0,0.046,u)*(1.0-smoothstep(0.22,1.0,u));
	float width = 0.38 + 1.32*smoothstep(0.0,0.30,u);
	float dist = abs(y);
	float core = 1.0-smoothstep(0.14, width+0.58, dist);
	float hot = (1.0-smoothstep(0.15,0.62,u))*core;
	float bloom = exp(-dist*0.32);
	float head = exp(-abs(u-0.16)*9.0-dist*0.61);
	float fringe = exp(-abs(dist-3.4*u)*1.6)*u;
	return (vec3(2.0,0.84,0.075)*(core+fringe) + vec3(0.95,0.95,0.76)*hot +
		vec3(0.89,0.30,0.018)*bloom + vec3(1.7,0.91,0.22)*head) * (gain*envelope);
}

vec3 rotary_stream(vec2 uv, float span, float delay, float spread) {
	float x = (1.0-uv.x)*span;
	float y = (uv.y-0.5)*60.0;
	float drift = clamp(spread-3.6-x*0.032,0.0,15.0);
	vec3 light = rotary_needle(x,y+4.7,158.0,1.0);
	light += rotary_needle(x-delay,y-4.7-drift,111.0,0.93);
	light += rotary_needle(x-2.0*delay,y+drift*0.69,78.0,0.82);
	return light*smoothstep(0.0,6.0,span-x)*(1.0-smoothstep(23.0,29.5,abs(y)));
}
