// The pressure front expands from the muzzle in a plane normal to the
// barrel. The thin veil and particle tails stay behind the moving rim.
vec3 precision_iris(vec2 p, vec3 tint, float t, float detail) {
	float advance = t*(2.0-t);
	float radius = mix(0.025,0.83,advance);
	vec2 rim = muzzle_front(p,radius,4.75,89.0);
	float intensity = (0.63+0.41*smoothstep(-0.08,0.08,p.x))*(1.0-smoothstep(0.38,1.0,t));
	vec3 light = ((tint+0.19)*rim.x*0.55 + tint*rim.y*0.29)*intensity;
	if (detail>0.5) {
		light *= 0.50+0.94*cloud(p*vec2(32.0,8.0)/max(radius,0.20));
		light += (tint+0.5)*muzzle_spray(vec2(p.x*1.65,p.y),t,23.0);
	}
	return light;
}

// The central flash peaks at launch and fades as the ring expands.
vec3 precision_flash(vec2 p, vec3 tint, float t, float detail) {
	float r = length(p);
	float k = 1.0-smoothstep(0.02,0.64,t);
	float iris = exp(-abs(p.x)*68.0-abs(p.y)*8.5);
	float ray = exp(-abs(p.y)*93.0-abs(p.x)*4.3);
	float focus = exp(-length(p*vec2(7.0,13.0)));
	vec3 light = tint*(1.48*exp(-r*6.2)+2.3*iris+1.38*ray)*k;
	light += vec3(2.2*focus+0.87*iris)*k;
	light += tint*exp(-r*14.0)*(1.0-t);
	if (abs(p.x)<0.61) {
		light += precision_iris(p,tint,t,detail);
	}
	return light*(1.0-smoothstep(0.84,0.99,r));
}

// X increases towards the tail. The same moving boundary drives travel,
// the stationary head during contact, and the last fading afterimage.
vec3 precision_bolt(vec2 uv, vec3 tint, float age, float body, float span) {
	float x = mix(span,-18.0,uv.x);
	float y = abs(uv.y-0.5)*48.0;
	float front = smoothstep(-1.0,0.8,x);
	float end = 1.0-smoothstep(span-6.0,span,x);
	float live = smoothstep(0.0,4.0,body);
	float shaft = (1.0-smoothstep(body*0.61,body+0.02,x))*front*live;
	float tip = exp(-length(vec2((x-1.6)*0.29,y*0.40)))*front*live;
	float core = 1.0-smoothstep(0.45,1.8,y);
	float aura = exp(-y*0.29);
	vec3 light = (vec3(1.55)*core+tint*(1.42*aura+0.82*exp(-y*0.84)))*shaft;
	light += (tint*1.84+vec3(0.83))*tip;
	if (age>=0.0) {
		light += tint*(0.25*aura+0.38*exp(-y*0.96))*front;
		// Slender, separated particle streaks skim the outside of the beam.
		float side = step(0.5,uv.y);
		float phase = x/19.0+side*0.51-age*(8.0+2.0*side);
		float seed = hash_cell(vec2(floor(phase),side));
		float offset = 4.3+seed*9.5;
		float u = (fract(phase)-0.24-0.47*seed)/(0.045+0.18*fract(seed*4.9));
		float fleck = 1.0-smoothstep(0.04,1.0,abs(u));
		float intensity = (0.26+0.91*fract(seed*7.72))*(0.24+0.76*shaft)*live;
		light += (tint+0.24)*fleck*exp(-abs(y-offset)*1.42)*front*intensity;
	}
	return light*end*(1.0-smoothstep(17.0,23.9,y));
}

vec3 precision_hit(vec2 p, vec3 tint, float t, float drain, float detail) {
	float r = length(p);
	float feed = 1.0-smoothstep(drain,drain+0.14,t);
	float pulse = 1.0-smoothstep(0.045,0.42,t);
	float flare = exp(-abs(p.x-0.19*p.y)*63.0-abs(p.y)*3.4);
	float flash = exp(-abs(p.y+0.14*p.x)*79.0-abs(p.x)*5.8);
	float core = exp(-r*13.0);
	vec3 light = (vec3(2.8*core)+tint*2.35*exp(-r*7.2))*(0.51*feed+0.65*pulse);
	light += (tint+0.54)*(1.86*flare+1.24*flash)*pulse;
	// Hot spall thrown back across the struck surface. The aperture stays
	// lit while the trailing pulse is still draining into the contact.
	if (detail>0.5) {
		float advance = 1.0-exp(-4.5*t);
		for (int i=0;i<12;i++) {
			float seed = hash_cell(vec2(float(i),13.0));
			float a = (float(i)+seed*0.76)*0.5236;
			vec2 d = normalize(vec2(cos(a)*0.67-0.28,sin(a)));
			float end = (0.35+0.59*seed)*advance;
			float start = max(0.0,end-(0.064+seed*0.23)*(1.0-t));
			float along = dot(d,p);
			vec2 gap = p-d*clamp(along,start,end);
			float heat = smoothstep(start,end+0.001,along);
			light += (tint*1.6+0.69*heat)*exp(-length(gap)*125.0)*(0.22+heat)*(1.0-t);
		}
	}
	return light*(1.0-smoothstep(0.85,0.99,r));
}
