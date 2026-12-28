// Soft additive spill on nearby sprites and terrain, independent of particle detail.
vec3 illumination(vec2 p, vec3 color, float age) {
	float r = length(p);
	float glow = 1.0 - smoothstep(0.0, 0.98, r);
	return color * glow * glow * (1.0 - age) * (1.0 - age);
}

vec3 hot_fragments(vec2 p, float t, float arc, float bias) {
	// All twelve fragments lie in a thin expanding annulus. Outside its
	// conservative bounds even the brightest exponential tail is below 1/255.
	if (t >= 1.0) return vec3(0.0);
	float r = length(p);
	float inner = 0.07 + 0.62 * (1.0 - exp(-2.5*t)) - 0.02 - 0.17 * exp(-3.0*t);
	float outer = 0.07 + 0.93 * (1.0 - exp(-4.6*t));
	if (r < inner - 0.11 || r > outer + 0.11) return vec3(0.0);
	float sparks = 0.0;
	for (int i = 0; i < 12; i++) {
		float id = float(i);
		float seed = fract(id * 0.618 + 0.11);
		float a = bias + arc * (seed - 0.5);
		vec2 d = vec2(cos(a), sin(a));
		float age = t * (1.0 + 0.84 * fract(id * 0.71));
		float x = 0.07 + (0.62 + seed * 0.31) * (1.0 - exp(-2.5 * age));
		float len = 0.02 + 0.17 * exp(-age * 3.0);
		vec2 q = p - d * clamp(dot(p, d), x - len, x);
		sparks += exp(-length(q) * 90.0) * (1.0 - smoothstep(0.28, 1.0, age));
	}
	return sparks * vec3(2.4, 1.48, 0.57);
}

// Gas rolls out of both sides of the muzzle brake. The small asymmetry in
// the drift keeps the two plumes from turning into mirrored cones.
vec3 brake_exhaust(vec2 p, float t, float style) {
	bool mortar = style > 8.5;
	bool rocket = style > 3.5 && !mortar;
	float u = t*(2.0-t);
	float side = sign(p.y);
	float reach = mortar ? 0.38 : rocket ? 0.56 : 0.62;
	float drift = mortar ? 0.31 : rocket ? -0.34 : -0.14;
	vec2 offset = vec2(0.035+(drift+0.055*side)*u,side*(0.06+reach*u)-0.06*t);
	vec2 size = vec2(0.09+0.25*u,0.075+(mortar ? 0.30 : 0.17)*u);
	vec2 q = (p-offset)/size;
	float r = length(q);
	if (r>1.64) return vec3(0.0);
	float swirl = cloud(q*1.45+vec2(1.75*t,side));
	float noise = 0.63*swirl+0.37*cloud(q*4.2+vec2(swirl*2.7,-t));
	float density = 1.0-smoothstep(0.05,1.34,r+(0.50-noise)*0.94);
	float fade = smoothstep(0.0,0.15,t)*(1.0-smoothstep(0.21,1.0,t));
	vec3 gas = mix(vec3(0.58,0.37,0.19),vec3(0.33,0.34,0.35),smoothstep(0.04,0.34,t));
	return gas*density*(0.28+noise)*fade;
}

// A thin condensation front perpendicular to the barrel, breaking into
// vapour before the slower smoke plume clears. No energy-coloured outline.
vec3 powder_wave(vec2 p, float t, float style, float detail) {
	bool mortar = style>8.5;
	bool rocket = style>3.5 && !mortar;
	float u = min(1.0,t*(mortar ? 1.2 : 1.45));
	u *= 2.0-u;
	vec2 q = p-vec2((rocket ? 0.08 : mortar ? 0.26 : 0.14)*u,0.0);
	float radius = 0.035+u*(mortar ? 0.58 : rocket ? 0.83 : 0.76);
	if (abs(q.x)>0.54 || abs(q.y)>radius+0.19) return vec3(0.0);
	float noise = detail>0.5 ? cloud(q*vec2(13.0,8.0)-vec2(0.0,2.0*t)) : 0.5;
	vec2 rim = muzzle_front(q,radius+0.09*u*(noise-0.5),mortar ? 2.55 : 3.9,42.0);
	float opacity = (rim.x*0.45+rim.y*0.24)*(0.18+1.52*noise);
	return vec3(1.0,0.95,0.83)*opacity*(1.0-smoothstep(0.14,0.88,t));
}

vec3 rocket_smoke(vec2 p, float t) {
	// Cool gas expands past the barrel once the short hot flash has faded.
	vec2 q = (p - vec2(0.12 + 0.35*t, -0.10*t)) / (0.13 + 0.42*t);
	float noise = cloud(q*2.4 - vec2(0.8,1.7)*t);
	noise = 0.68*noise + 0.32*cloud(q*5.8 + noise*2.4);
	float density = 1.0 - smoothstep(0.32,1.22,length(q) + (0.52-noise)*0.95);
	return vec3(0.24,0.22,0.20)*density*(0.35+noise)*smoothstep(0.08,0.30,t)*(1.0-smoothstep(0.32,1.0,t))
		+brake_exhaust(p,t,4.0);
}

vec3 powder_flash(vec2 p, float age, float style, float detail) {
	float r = length(p);
	bool rocket = style > 3.5 && style < 4.5;
	bool mortar = style > 8.5;
	bool missile = style > 4.5 && !mortar;
	bool cannon = (style>1.5 && style<3.5) || mortar;
	// The long-lived gas shares the flash quad. The flame still lasts 0.22 s.
	float t = cannon ? age*(mortar ? 2.5 : 2.0) : age;
	float gain = rocket ? 0.78 : style > 2.5 ? 0.54 : 1.0;
	vec3 smoke = vec3(0.0);
	if (cannon && detail>0.5) smoke = brake_exhaust(p,age,style);
	if (t>=1.0) return smoke*gain;
	float width = missile ? 0.19 : rocket ? 0.32 : style > 2.5 ? 0.34 : (style > 1.5 ? 0.30 : 0.23);
	float fade = exp(-4.5 * t);
	if (style < 1.5 || rocket) {
		// Keep a short bright core, then let the gas cool more slowly.
		fade = (1.0 - smoothstep(0.13, 0.88, t)) * (0.72 - 0.42*t);
	}
	float x = max(0.0, p.x);
	float flank = abs(p.y) / (0.047 + width * x);
	float jet = smoothstep(-0.09, 0.04, p.x) * exp(-flank * flank - 3.3*x) * (1.0 - smoothstep(0.28, 0.9, x));
	float vents = exp(-abs(abs(p.y) - 1.8 * x) * 38.0 - r * 4.0) * step(0.0,p.x);
	float star = exp(-abs(p.x)*64.0 - abs(p.y)*5.0);
	float heat = exp(-r * 8.0) + jet * 1.5 + vents * 0.6 + star * 0.32;
	vec3 light = illumination(p, vec3(0.67,0.31,0.072), t);
	light += vec3(4.5,2.3,0.66) * heat * fade + vec3(1.7) * heat * heat * fade;
	if (rocket) {
		// Lateral jets from the launcher brake and a forward-moving gas plume.
		float side = abs(p.y);
		float reach = 0.13 + 0.62 * (1.0 - exp(-7.0*t));
		float fan = exp(-abs(p.x-0.26*side)*23.0) * (1.0-smoothstep(0.0,reach,side));
		float cone = length(vec2(p.x - 0.16 - t*0.56, p.y*1.45));
		float gas = 1.0-smoothstep(0.04,0.24+0.24*t,cone);
		if (detail > 0.5) gas *= cloud(p*9.0-vec2(t*4.0,0.0));
		light += (vec3(2.1,1.1,0.38)*fan + vec3(1.6,0.63,0.14)*gas) * (1.0-smoothstep(0.06,0.77,t));
	}
	if (detail > 0.5 && style > 1.5 && !missile) {
		light += hot_fragments(p, t * 1.4, 2.7, 0.0) * 0.68;
		float dust = cloud(p*7.0-vec2(3.0*t,0.0));
		light += vec3(0.42,0.32,0.25) * dust * exp(-r*3.0) * (1.0-t);
	}
	// Paired howitzers overlap at the muzzle.
	if (cannon || rocket) light += powder_wave(p,t,style,detail);
	return (light+smoke)*gain;
}

vec3 steel_hit(vec2 p, float t, float detail) {
	float r = length(p);
	vec3 light = illumination(p,vec3(0.69,0.33,0.09),t);
	float slash = exp(-abs(p.x + p.y * 0.22)*56.0 - abs(p.y)*3.6);
	light += vec3(3.2,2.3,1.55)*(exp(-r*10.0)+slash*0.72)*exp(-t*7.0);
	if (detail > 0.5) light += hot_fragments(p,t,3.65,3.14);
	return light;
}

vec3 shell_burst(vec2 p, float t, float style, float detail) {
	// The quad radius is WeaponDistances.outer. The wave tapers inwards
	// from the front and reaches the damage boundary before dissipating.
	float r = length(p);
	float front = 1.0 - 0.91*pow(max(0.0,1.0-t/0.48), 2.7);
	float wave = exp(-abs(r-front+0.024)*52.0) * (1.0-smoothstep(front-0.015,front,r));
	wave *= 1.0-smoothstep(0.19,0.70,t);
	vec2 q = p/(0.08+0.54*(1.0-exp(-t*5.0)));
	float n = 0.5;
	if (dot(q,q) < 2.341) {
		n = cloud(q*3.0+vec2(-t,t*2.0));
		if (detail > 0.5) {
			n = 0.50*n + 0.34*cloud(q*7.0+n*2.0-t*2.3) + 0.16*cloud(q*17.0-t);
		}
	}
	float density = 1.0-smoothstep(0.58,1.17,length(q)+0.72*(n-0.5));
	float heat = density * (1.3-n) * (1.0-smoothstep(0.10,0.78,t));
	float flare = exp(-t*12.0);
	vec3 light = vec3(1.0,0.58,0.27)*wave;
	light += illumination(p,vec3(1.1,0.39,0.07),t);
	light += vec3(3.5,0.76,0.08)*heat + vec3(1.1,1.9,0.84)*heat*heat;
	light += vec3(2.7,2.35,1.9)*flare*(exp(-r*4.0)+exp(-abs(p.y)*65.0-abs(p.x)*2.5));
	light += vec3(0.29,0.24,0.21)*density*(1.0-n);
	if (detail > 0.5) {
		light += hot_fragments(p,t*1.32,6.283,style);
		if (style > 2.5 && style < 3.5) light += hot_fragments(p.yx,t*1.06,6.283,0.45)*0.77;
	}
	return light * (style > 2.5 && style < 3.5 ? 0.67 : 1.0) * (1.0-smoothstep(0.54,1.0,t));
}

vec3 shield_deflection(vec2 p, float t, float detail) {
	// A local metal strike, without a persistent shield silhouette.
	float r = length(p);
	float contact = exp(-r*13.0) + 0.72*exp(-abs(p.x+0.2*p.y)*65.0-abs(p.y)*5.0);
	vec3 light = vec3(1.7,2.9,4.1)*contact*exp(-t*6.0);
	light += vec3(0.24,0.60,1.0)*exp(-r*5.0-t*4.0);
	if (detail > 0.5) {
		light += hot_fragments(p,t*0.92,2.95,3.14)*1.15;
		light += vec3(0.5,1.0,1.6)*exp(-abs(p.x)*42.0-abs(abs(p.y)-t*0.82)*12.0);
	}
	return light * (1.0-smoothstep(0.25,1.0,t));
}

// A bow of compressed air and streaks along the flanks of the charging unit.
vec3 tackle_wake(vec2 p, float t, float detail) {
	float y = abs(p.y);
	float nose = 0.65 - 1.62*y*y;
	float wave = abs(p.x-nose);
	float arc = (exp(-wave*77.0)+0.31*exp(-wave*20.0)) * (1.0-smoothstep(0.34,0.84,y));
	float rush = 0.0;
	if (detail>0.5) {
		for(int i=0;i<6;i++) {
			float k = float(i)*0.618 + step(p.y,0.0)*0.24;
			float phase = fract(t*(3.2+fract(k)*1.8)+k);
			float x = 0.49-1.47*phase;
			float offset = 0.34+fract(k*2.2)*0.29+phase*0.18;
			vec2 d = vec2((p.x-x)*3.7,(y-offset+0.08*(p.x-x))*119.0);
			rush += exp(-dot(d,d))*sin(phase*3.14159);
		}
	}
	vec3 rgb = vec3(0.34,0.79,1.0)*arc*0.72 + vec3(0.68,0.85,1.0)*rush;
	return rgb*smoothstep(0.0,0.06,t)*(1.0-smoothstep(0.90,1.0,t));
}

vec3 clash_contact(vec2 p, float age, float detail) {
	float r = length(p);
	float t = min(1.0,age/0.37);
	float front = 0.09 + 0.79*(1.0-pow(1.0-t,3.0));
	float wave = exp(-abs(front-r)*61.0)*(1.0-t);
	float burst = exp(-5.0*t);
	float pulse = 0.74+0.26*sin(age*47.0);
	float rays = exp(-abs(p.x+0.54*p.y)*97.0) + exp(-abs(p.x-0.66*p.y)*95.0);
	vec3 light = vec3(1.4,0.64,0.16)*wave;
	light += vec3(1.0,0.79,0.42)*(rays*exp(-r*2.2)+exp(-r*5.2))*burst*2.4;
	light += vec3(1.4,0.74,0.22)*pulse*(exp(-r*10.0)+exp(-r*33.0)*3.0);
	if(detail>0.5) {
		light += hot_fragments(p,t,6.283,0.0);
		float cycle = age*4.3;
		light += hot_fragments(p*2.45,fract(cycle),6.283,floor(cycle)*1.95)*0.54;
	}
	return light;
}
