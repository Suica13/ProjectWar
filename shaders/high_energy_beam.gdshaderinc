// The source frames have a broad, forward-loaded pulse, followed by a few
// irregular blue-white streamers. All coordinates follow the simulated head.
// Establish each arc with a coarse path and two short-wavelength kinks.
float mag_arc(float x, float phase) {
	return sin(x + phase) + 0.42 * sin(2.71*x - phase) + 0.17 * sin(6.7*x + phase*1.4);
}

vec3 magnum_round(vec2 p, vec3 tint, float age, float body, float extent, float wake) {
	float x = p.x;
	float y = abs(p.y);
	float trail = body - x;
	float tail = smoothstep(0.0, min(43.0, max(body, 1.0)), trail);
	float launch = 1.0 - smoothstep(0.0, 0.105, age);
	float feed = (1.0 - smoothstep(0.14,0.23,age)) * smoothstep(0.0,4.0,trail);
	// Two half-ellipses keep the hot centre broad well past the nose.
	// A fine filament outlives the trailing cap as the bolt drains on hit.
	float axial = (x - 65.0) / (x < 65.0 ? 65.0 : 109.0);
	float oval = sqrt(max(0.0,1.0-axial*axial));
	// As the tail catches the stopped head it gets a travelling rounded cap.
	float cap = 1.0-clamp(trail/56.0,0.0,1.0);
	oval = min(oval,sqrt(max(0.0,1.0-cap*cap)));
	float shape = max(oval,0.12*smoothstep(60.0,155.0,x));
	float flow = x*0.057 + age*36.0;
	float width = (6.6 + 1.2*launch + 0.29*sin(flow)) * shape;
	float core = 1.0-smoothstep(width*0.36,width*0.57+0.35,y);
	float edge = 1.0-smoothstep(width*0.74,width*1.45+0.38,y);
	float bloom = exp(-y*0.14)*shape*(1.0-0.38*smoothstep(35.0,176.0,x));
	float level = smoothstep(-1.0,3.0,x) * max(tail,feed*0.75);
	vec3 light = level*(vec3(1.34*core)+tint*1.12*edge);
	light += tint*bloom*1.25*smoothstep(-12.0,11.0,x)*max(tail,feed);
	vec2 head = vec2((x-15.0)*0.44,p.y);
	light += (tint*1.28+vec3(0.32))*exp(-length(head)*0.16)*smoothstep(0.0,15.0,body);
	// Bright sheets peel off the nose and sweep towards the tail. Advect
	// the narrow white crests and the tinted gas together in bolt space.
	float energy = smoothstep(0.0,26.0,x)*smoothstep(-max(1.0,wake),0.0,trail);
	float slip = x-age*198.0;
	float flux = 0.50+0.50*sin(slip*0.086+1.9*sin(slip*0.038));
	float jacket = abs(y-width*(1.18+flux*0.36));
	light += energy*shape*(tint+vec3(0.28))*(0.44+flux*0.7)*exp(-jacket*0.78);
	vec3 cold = vec3(0.19,0.47,1.0);
	if (energy>0.0) {
		for (int i=0;i<2;++i) {
			float j = float(i);
			float side = i==0 ? p.y : -p.y;
			float u = fract((x-age*(192.0+j*32.0))/(108.0+j*17.0)+j*0.41);
			float pulse = 4.0*u*(1.0-u);
			float peel = smoothstep(0.0,46.0,x)*(1.0-smoothstep(140.0,240.0,x));
			float shell = width*0.91+1.8+pulse*peel*(6.2+2.6*sin(0.047*slip+j*3.1)+0.55*sin(0.149*slip+1.5*j));
			float d = abs(side-shell);
			float band = (0.27+1.7*pulse*(1.0-u))*pulse;
			float hot = 1.0-smoothstep(0.26*band,band+0.29,d);
			vec3 rim = mix(tint,cold,smoothstep(74.0,190.0,x));
			light += energy*pulse*(rim*(hot+0.74*exp(-d*0.45))+vec3(0.82*hot));
			if (wake>0.0) {
				// Short slivers outrun the outer sheet and drift apart.
				float phase = (x-age*(320.0+64.0*j))*0.026+0.3*j;
				float id = floor(phase);
				float rnd = fract(id*0.618+0.33*j);
				float a = fract(phase);
				float fleck = smoothstep(0.01,0.14,a)*(1.0-smoothstep(0.14,0.49,a));
				float gap = abs(side-(width+3.0+8.5*rnd+3.2*a));
				light += energy*fleck*(rim+vec3(0.58))*(1.0-smoothstep(0.08,0.86*fleck+0.22,gap));
			}
		}
	}
	if (wake>0.0) {
		// Soft, broken ribbons persist behind the hot core. No hard line to the gun.
		float wake_light = energy*smoothstep(90.0,174.0,x);
		for (int i=0;i<2;++i) {
			float j = float(i);
			float streak = x-age*(247.0+34.0*j);
			float gap = abs(p.y-(i==1?-1.0:1.0)*(3.7+3.8*sin(streak*0.057+2.0*j)+1.6*sin(streak*0.104)));
			float run = smoothstep(-0.72,0.70,sin(streak*0.074+1.9*j));
			float hair = 1.0-smoothstep(0.09,0.71,gap);
			light += wake_light*run*(cold*(0.72*exp(-gap*0.61)+hair)+vec3(0.80*hair));
		}
	}
	return light * smoothstep(-17.8,0.0,x) * (1.0-smoothstep(14.0,23.8,y)) * smoothstep(0.0,8.0,extent-x);
}

// One discharge sheet, five original cels (1, 5, 6, 7, 8). The optical
// centre lies on the barrel axis at (154,201) in each 360 x 401 cell.
uniform sampler2D magnum_sheet : source_color, filter_linear, repeat_disable;

vec3 magnum_cel(vec2 px, float frame, vec3 tint) {
	vec2 sample_pos = clamp(px,vec2(0.5),vec2(359.5,400.5));
	sample_pos.x += frame*360.0;
	vec4 ink = texture(magnum_sheet,sample_pos/vec2(1800.0,401.0));
	// Map the luminous ridges to the weapon colour. Keep the cooler,
	// translucent fringe and white-hot core separate through interpolation.
	vec3 outside = mix(vec3(0.12,0.34,1.0),tint,0.30);
	vec3 color = mix(outside,tint*1.26,smoothstep(0.51,0.93,ink.g));
	color += vec3(1.46)*smoothstep(0.52,0.98,ink.r);
	float border = 1.0-smoothstep(190.0,200.0,abs(px.y-200.5));
	return color*ink.a*border;
}

vec3 magnum_launch(vec2 p, vec3 tint, float t, float detail) {
	// The hot initial cell opens into two displaced, expanding fronts.
	// Between cells 1 and 5 interpolate radius as well as light intensity.
	float rise = min(t/0.30,1.0);
	float scale = 0.23+0.71*rise*(2.0-rise)+0.12*t;
	float frame = smoothstep(0.015,0.18,t)+clamp((t-0.23)*4.65,0.0,3.0);
	float cell = floor(frame);
	vec2 px = vec2(154.0,201.0)+p*vec2(259.0,244.0)/scale;
	vec3 light = mix(magnum_cel(px,cell,tint),magnum_cel(px,min(4.0,cell+1.0),tint),fract(frame));
	light *= 1.36*(1.0-smoothstep(0.62,1.0,t));
	float flash = exp(-t*8.0);
	float r = length(p);
	float feed = 1.0-smoothstep(0.19,0.73,t);
	// Spill from the open bore lights the space between the two moving rims.
	float pressure = smoothstep(0.0,0.16,t)*(1.0-smoothstep(0.19,0.75,t));
	vec2 envelope = vec2((p.x-0.04)*1.56,p.y)/scale;
	light += mix(vec3(0.12,0.26,0.66),tint,0.46) * pressure
		* exp(-dot(envelope,envelope)*2.55);
	float cone = abs(p.y)/(0.09+0.26*max(0.0,p.x));
	light += (vec3(0.46)+tint)*feed*exp(-cone*cone-abs(p.x)*2.7)*smoothstep(-0.04,0.12,p.x);
	light += (vec3(2.25)*exp(-r*10.0)+tint*1.84*exp(-r*4.8))*(flash+0.62*feed);
	light += (tint+vec3(0.55))*flash*(exp(-abs(p.x)*81.0-abs(p.y)*2.7)
		+exp(-abs(p.y)*55.0-abs(p.x)*2.1));
	if (detail>0.5) {
		// Flecks ride the lip at first, then shoot forward beyond the flash.
		vec2 jets = vec2(p.x*1.38-0.58*t,p.y);
		float speed = min(1.0,t*1.22);
		float spark = energy_shards(jets,speed,31.0)*smoothstep(0.02,0.21,t);
		light += spark*(tint+vec3(0.86))*smoothstep(-0.37,0.05,p.x)
			*(1.0-smoothstep(0.08,0.81,t));
	}
	return light;
}

// Evaluate one shard per angular sector. Cost per pixel stays constant as
// more fragments are added. Time comes only from the impact, even on pause.
vec3 magnum_ejecta(float r, float turn, float t, float sectors, float offset, float size, vec3 hot) {
	float lane = fract(turn + offset) * sectors;
	float id = floor(lane) + offset * 41.0;
	vec3 rng = fract(vec3(id) * vec3(0.1031,0.11369,0.13787));
	rng += dot(rng, rng.yzx + 19.19);
	rng = fract((rng.xxy + rng.yzz)*rng.zyx);
	float age = (t - 0.09*rng.z) * (1.02 + 0.81*rng.x);
	float life = smoothstep(-0.01,0.028,age)*(1.0-smoothstep(0.34,1.0,age));
	float u = clamp(age,0.0,1.0);
	float speed = mix(2.45,5.1,smoothstep(0.62,1.15,size));
	float tip = 0.042 + (0.45 + 0.46*rng.y) * (1.0 - pow(1.0-u,speed));
	// Fast fragments draw hot tails. They break into distinct embers as
	// momentum decays, while the wave dissipates much earlier.
	float span = (0.013 + (0.13+0.24*rng.x)*(1.0-u)*(1.0-u)) * size;
	float along = tip-r;
	float head = 1.0 - smoothstep(0.0,span,along);
	float edge = abs(fract(lane) - (0.18+0.64*rng.z)) * r * TAU / sectors;
	float width = (0.006 + 0.006*rng.y)*size*(0.30+0.70*head);
	float d = length(vec2(edge,min(along,0.0)));
	float streak = 1.0-smoothstep(width*0.13,width+0.003,d);
	float halo = exp(-d*62.0);
	vec3 color = mix(vec3(1.0,0.18,0.025),hot,head*(1.0-0.55*u));
	return (color*(1.7*streak+0.35*halo) + vec3(0.92)*streak*head*head)
		*head*life*smoothstep(0.04,0.14,r);
}

vec3 magnum_contact(vec2 p, vec3 tint, float t, float seed, float detail) {
	float r = length(p);
	float a = atan(p.y,p.x+0.00001);
	vec3 gold = mix(tint,vec3(1.0,0.36,0.055),0.42);
	float flash = exp(-t*14.0);
	float burn = 1.0-smoothstep(0.025,0.49,t);
	vec3 light = (vec3(3.3)*exp(-r*19.0)+gold*1.83*exp(-r*7.4)) * burn;
	light += (vec3(0.84)+tint*2.1) * (flash+0.27*burn)
		* exp(-abs(p.x)*68.0-abs(p.y)*3.0);

	// A bright lip leads a wider translucent compression band. Both expand
	// from the exact collision point independently of the contracting bolt.
	float travel = min(t*1.62,1.0);
	float radius = 0.059+0.70*travel*(2.0-travel);
	float pressure = 1.0-smoothstep(0.075,0.60,t);
	if (pressure>0.0) {
		float variation = sin(a*5.0+seed)+0.56*sin(a*13.0-seed)+0.27*sin(a*23.0+seed);
		float wave = r-radius*(1.0+0.016*variation);
		float crest = 1.0-smoothstep(0.002,0.019-0.008*travel,abs(wave));
		float rim = exp(-abs(wave)*32.0);
		float crest_gain = 0.14+0.86*smoothstep(-0.63+0.63*travel,0.8,variation);
		crest_gain *= 1.0-0.32*cos(a*2.0);
		float shell = exp(-abs(wave+0.035)*14.0) * (1.0-smoothstep(-0.01,0.012,wave));
		light += pressure*(crest_gain*((tint+vec3(0.62))*crest+gold*0.69*rim)+gold*0.34*shell);
		if (detail>0.5) {
			float fracture = abs(wave+0.058+0.032*variation);
			light += (tint+vec3(0.4))*exp(-fracture*137.0)
				*pressure*smoothstep(-0.23,0.78,sin(9.0*a+seed)+0.5*sin(a*17.0));
		}
	}
	if (detail>0.5) {
		float turn = (a+seed)/TAU;
		light += magnum_ejecta(r,turn,t,23.0,0.0,1.15,gold);
		light += magnum_ejecta(r,turn,t,43.0,0.36,0.62,tint);
		// A handful of brighter slivers overtake the pressure front.
		light += 0.96*magnum_ejecta(r,turn,t*1.38,13.0,0.79,1.28,vec3(1.0,0.39,0.06));
		if (p.x<0.02 && t<0.60) {
			// The cooler return arcs climb back along the incoming pulse.
			float s = -p.x;
			for (int i=0;i<4;++i) {
				float j = float(i);
				float k = mag_arc(s*14.0+j,t*12.2+j*1.7);
				float d = abs(p.y - (i%2==0?1.0:-1.0)*(s*0.18+t*(0.16+j*0.056)+k*0.046));
				float life = smoothstep(-0.02,0.08,s)*(1.0-smoothstep(0.32,0.92,s));
				life *= smoothstep(t*1.76-0.59,t*1.76+0.09,mag_arc(s*21.0+2.7*j,j+t*7.5));
				light += life*(1.0-smoothstep(0.06,0.60,t))*(vec3(0.22,0.49,1.0)*exp(-d*62.0)+vec3(1.12)*exp(-d*210.0));
			}
		}
	}
	return light;
}
