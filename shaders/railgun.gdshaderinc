// A pair of linear rails feed the muzzle. The falloff stays on the barrel,
// including while the operator turns during a long hold.
vec3 rail_charge(vec2 local, float seconds, float charge, float detail) {
	vec2 p = local*vec2(82.0,58.0);
	float x = -p.x, y = abs(p.y);
	float ready = step(1.0,charge)*exp(-seconds*12.0);
	float along = smoothstep(-2.0,1.0,x)*(1.0-smoothstep(34.0,58.0,x));
	float phase = fract(x/23.0+seconds*(1.9+2.7*charge));
	float flow = smoothstep(0.18,0.92,phase)*(1.0-smoothstep(0.92,1.0,phase));
	float rail = abs(y-5.3);
	float energy = charge*(0.86+0.14*cos(28.0*seconds));
	// Copper contacts, cold edge highlights. The pulses travel towards +X.
	vec3 light = vec3(0.22,0.49,0.62)*exp(-rail*0.49)*along*energy;
	light += vec3(1.26,1.76,1.93)*(1.0-smoothstep(0.13,0.94,rail))*along*(0.15+0.64*energy)*flow;
	float tip = length(vec2(p.x*0.67,y-5.3));
	light += vec3(1.0,0.44,0.09)*exp(-tip*0.28)*energy;
	light += vec3(1.1,0.91,0.49)*exp(-tip*0.88)*(0.35+charge);
	light += vec3(1.2,1.45,1.48)*exp(-abs(x)*0.83-y*0.061)*ready;
	if (detail>0.5) {
		float vent = abs(y-6.0-x*0.13);
		light += vec3(0.52,0.63,0.64)*exp(-vent*1.8)*along*flow*flow*charge;
	}
	return light;
}

// The pressure ring stands perpendicular to the bore. Project its depth
// onto local X so the long axis follows the barrel normal at every bearing.
vec3 rail_launch(vec2 p, float t, float full, float detail) {
	float x = p.x, y = abs(p.y);
	float k = 1.0-smoothstep(0.035,0.36,t);
	float advance = 1.0-exp(-3.7*t);
	float r = length(p);
	float jet = smoothstep(-0.05,0.025,x)*(1.0-smoothstep(0.16,0.55,x+0.63*t));
	float bore = abs(y-0.062);
	vec3 light = vec3(1.7,0.73,0.16)*exp(-length(p*vec2(8.0,10.0)))*k;
	light += vec3(1.6,1.93,1.94)*exp(-bore*64.0)*jet*k;
	light += vec3(2.45,1.3,0.52)*exp(-y*28.0)*jet*k;
	light += vec3(0.70,0.86,0.90)*exp(-abs(x)*60.0-y*5.8)*k;
	float radius = 0.063+advance*0.814;
	vec2 ring = vec2(x*4.45,p.y);
	float radial = length(ring);
	float crest = radial-radius;
	float n = cloud(ring*(5.5/radius)+t*1.4);
	float fade = 1.0-smoothstep(0.11,0.97,t);
	float near_side = smoothstep(-0.078,0.076,x);
	float side = abs(ring.x)/max(radial,0.001);
	float rim = exp(-abs(crest)*66.0/(1.0+2.55*side));
	float mist = smoothstep(-0.04-radius*(0.12+0.31*n),-0.02,crest)*(1.0-smoothstep(-0.02,0.044+0.12*side,crest));
	light += vec3(0.49,0.60,0.65)*(rim*(0.71+0.56*n)+mist*(0.21+0.69*n))*fade*(0.56+0.55*near_side);
	if (detail>0.5) {
		float sign_y = step(0.0,p.y);
		float dx = x-(0.65+sign_y*0.14)*advance;
		float dy = y-0.067-(0.36+sign_y*0.08+0.16*t)*advance;
		float slant = dy-dx*(0.32+0.81*t);
		float chip = (1.0-smoothstep(0.012,0.038,abs(slant)))*(1.0-smoothstep(0.015,0.082,abs(dx)));
		light += vec3(1.5,0.86,0.32)*chip*fade;
		float pieces = 0.0;
		for (int i=0;i<3;i++) {
			float seed = hash_cell(vec2(float(i),sign_y+4.0));
			float end = (0.25+0.59*seed)*advance;
			float d = abs(y-0.08-x*(0.23+0.39*float(i)+seed*0.21));
			pieces += (1.0-smoothstep(0.003,0.02,d))*(1.0-smoothstep(0.0,0.09,abs(x-end)));
		}
		light += vec3(1.38,0.65,0.19)*pieces*fade*(0.67+0.33*full);
	}
	return light*(1.0-smoothstep(0.87,0.995,r));
}

// The dark penetrator is drawn below this additive pass. Light only the
// leading bevel, rear driving band and pressure wake, leaving a steel spine.
vec3 rail_round(vec2 uv, float span, float travel, float flags) {
	float full = step(1.5,flags);
	float size = 1.0+0.23*full;
	float x = (1.0-uv.x)*span/size;
	float y = abs(uv.y-0.5)*56.0/size;
	float path = travel-x*size;
	float rear = max(0.0,x-16.0);
	float face = 1.0-smoothstep(1.6,3.3,length(vec2((x-1.6)*1.08,y*0.9)));
	float band = exp(-abs(x-14.1)*0.87)*(1.0-smoothstep(2.6,3.5,y));
	vec3 light = vec3(1.66,1.38,0.97)*face+vec3(1.7,0.87,0.18)*band;
	light += vec3(0.21,0.25,0.29)*(1.0-smoothstep(1.4,3.0,y))*(1.0-smoothstep(12.0,15.0,x));
	light += vec3(1.31,0.56,0.14)*exp(-abs(x-17.0)*0.19-y*0.33);
	float fade = (1.0-smoothstep(12.0,226.0+53.0*full,rear))*smoothstep(14.0,17.0,x);
	// A hot core streams aft inside a softer, nearly parallel slipstream.
	light += vec3(1.66,0.86,0.33)*exp(-rear*0.026-y*0.56)*fade;
	light += vec3(0.60,0.72,0.78)*exp(-y*0.80)*fade;
	if (mod(flags,2.0)>0.5) {
		float n = cloud(vec2(path*0.052,uv.y*5.6));
		float width = 3.8+rear*0.017+n*4.0;
		float mist = 1.0-smoothstep(0.25,width*1.74,y);
		light += vec3(0.27,0.32,0.35)*mist*fade*(0.36+n);
		light += vec3(0.47,0.54,0.56)*exp(-abs(y-3.4)*1.35-rear*0.014)*fade;
	}
	return light*smoothstep(0.0,4.0,path)*(1.0-smoothstep(20.0,27.8,y*size));
}

// Armour perforation throws hot metal backwards and punches a narrow spray
// through the far side. Only explosive shells carry a ground blast wave.
vec3 rail_contact(vec2 p, float t, float variant, float detail) {
	float area = step(1.5,variant);
	float full = step(0.5,variant)-area;
	float r = length(p);
	float entry = 1.0-smoothstep(0.04,0.30,t);
	float shock = 1.0-exp(-5.0*t);
	float n = cloud(p*9.0-vec2(shock*2.9,0.0));
	float y = abs(p.y);
	float lance = smoothstep(-0.29,0.0,p.x)*(1.0-smoothstep(0.21,0.89,p.x));
	vec3 light = vec3(2.2,1.14,0.38)*exp(-r*7.6)*entry;
	light += vec3(2.1,2.03,1.72)*lance*exp(-y*30.0)*entry;
	light += vec3(1.08,1.39,1.58)*exp(-abs(p.x)*48.0-y*5.6)*entry;
	float mist = length(vec2((p.x+shock*0.13)*1.47,p.y*0.72))+n*0.14;
	float shell = abs(mist-0.43*shock);
	light += vec3(0.47,0.47,0.43)*exp(-shell*10.0)*(1.0-t)*n;
	if (area>0.5) {
		float wave = 0.98*shock;
		float pressure = exp(-abs(r-wave)*63.0)*(0.5+n);
		light += vec3(0.80,0.70,0.56)*pressure*(1.0-smoothstep(0.22,0.88,t));
		float fire = 1.0-smoothstep(0.04,0.21+wave*0.37,r+0.39*(n-0.5)+0.18*t);
		light += vec3(1.91,0.73,0.17)*fire*(1.0-smoothstep(0.07,0.68,t));
	}
	float a = atan(p.y,-p.x+0.00001);
	float sector = a*(detail>0.5 ? 6.5 : 3.1);
	float seed = hash_cell(vec2(floor(sector),13.7));
	float forward = smoothstep(2.29,3.12,abs(a));
	float back = 1.0-smoothstep(0.63,1.69,abs(a));
	float spread = max(max(back,forward),area*0.64);
	float dist = (0.26+0.71*seed)*(0.41+0.59*spread)*sqrt(shock);
	float offset = abs(fract(sector)-0.19-0.62*fract(seed*12.7))*max(r,0.20);
	float edge = abs(r-dist);
	float cut = (1.0-smoothstep(0.009,0.043,offset))*(1.0-smoothstep(0.007,0.046,edge));
	float chip = (1.0-smoothstep(0.002,0.030,offset))*(1.0-smoothstep(0.0,0.036+0.34*(1.0-t)*seed,edge))*step(r,dist);
	vec3 spark = vec3(1.72,0.87,0.20)*chip + vec3(1.88,1.54,0.88)*cut;
	light += spark*(0.23+spread)*(1.0-smoothstep(0.23,0.78+0.22*seed,t))*(1.0+0.24*full);
	return light*(1.0-smoothstep(0.96,1.0,r));
}
