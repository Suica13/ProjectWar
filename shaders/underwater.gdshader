shader_type canvas_item;
uniform vec3 sky_tint = vec3(1.0);
uniform float wet = 0.0;
uniform bool damaged_sensor = false;

float hash_cell(vec3 v) {
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}


float noise_cell(vec2 p) {
	return hash_cell(fract(p.xyx * vec3(0.1031, 0.1030, 0.0973)));
}

// The burst gate is uniform across the view. Compute it for the quad,
// not for every pixel behind the HUD.
varying flat float sensor_tick;
void vertex() {
	sensor_tick = -1.;
	if (damaged_sensor) {
		float tick = floor(TIME * 7.0);
		if (noise_cell(vec2(tick, 8.0)) < 0.44) sensor_tick = tick;
	}
}

// Weather is applied only to the world viewport, before the sensor/HUD.
uniform int weather = 0;
uniform float intensity = 0.0;
uniform vec2 camera_px;
uniform vec2 view_size;
uniform float seconds;
uniform bool precipitation = true;
uniform sampler2D weather_noise : repeat_enable, filter_linear;

vec3 weather_random(vec2 p) {
	vec3 q = fract(p.xyx * vec3(.1031,.1030,.0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.xxy + q.yzz) * q.zyx);
}

// Shear in the direction of fall before hashing. Each stroke stays inside
// its own cell so crossing a column never breaks or doubles a streak.
float shower(vec2 p, vec2 cell, float speed, float lean, float density, float width, vec2 lengths) {
	p.x += p.y * lean;
	p.y -= seconds * speed;
	vec3 r = weather_random(floor(p/cell));
	float len = mix(lengths.x, lengths.y, r.z);
	vec2 pos = fract(p/cell)*cell;
	float dx = abs(pos.x - mix(2.,cell.x-2.,r.x));
	// Reject dry pixels before the stroke profile. The cutoff is the
	// exact zero of the smooth edge, including the half-pixel fringe.
	if (r.z > density || dx >= width*.75) return 0.;
	float y = (pos.y - (cell.y-len)*r.y)/len;
	float head = smoothstep(0.,.8,y) * (1.-smoothstep(.9,1.,y));
	return (1.-smoothstep(width*.25,width*.75,dx))*head;
}

float haze(vec2 p) {
	vec2 c = floor(p);
	vec2 f = smoothstep(vec2(0.),vec2(1.),fract(p));
	// The four corners share two X and two Y inputs.
	vec3 lo = fract(c.xyx * vec3(.1031, .1030, .0973));
	vec3 hi = fract((c.xyx + 1.) * vec3(.1031, .1030, .0973));
	return mix(mix(hash_cell(lo), hash_cell(vec3(hi.x, lo.y, hi.z)), f.x),
		mix(hash_cell(vec3(lo.x, hi.y, lo.z)), hash_cell(hi), f.x), f.y);
}

float flake(vec2 p, float grid, float speed, float size, bool sandy) {
	p -= seconds*(sandy ? vec2(speed,speed*.1) : vec2(-speed*.2,speed));
	vec2 cell = p/grid;
	vec2 uv = fract(cell);
	// Each center stays within [0.21, 0.79] vertically. Skip whole
	// scanlines before hashing, and evaluate sway only on occupied rows.
	if (abs(uv.y-.5) > .291 + size/grid) return 0.;
	vec3 r = weather_random(floor(cell));
	vec2 center = mix(vec2(.21),vec2(.79),r.xy);
	if (abs((uv.y-center.y)*grid) > size) return 0.;
	if (!sandy) center.x += .14*sin(seconds*1.7+r.z*6.28);
	float dx = abs((uv.x-center.x)*grid);
	return step(dx*(sandy ? .35 : 1.),size)*r.z;
}

vec3 grade(vec3 scene, vec3 tint, float sat, float contrast, vec3 veil, float amount) {
	float gray = dot(scene,vec3(.299,.587,.114));
	vec3 graded = (mix(vec3(gray),scene,sat)-.5)*contrast+.5;
	return mix(graded*tint,veil,amount);
}

// A broad valley layer, moving banks and close streaks shear past each other.
// Warp the streaks with the slower layers to break up the repeating pattern.
float fog_density(vec2 back, vec2 front) {
	float fog_time = seconds * 0.5;
	vec2 far_uv = (back - fog_time*vec2(24.,-5.))/vec2(2900.,1450.);
	float base = texture(weather_noise,far_uv).r;
	vec2 mid_uv = (front - fog_time*vec2(59.,-9.))/vec2(1620.,540.);
	float bank = texture(weather_noise,mid_uv + vec2(.05,.145)*(base-.5)).r;
	vec2 close_uv = (front - fog_time*vec2(88.,4.))/vec2(930.,290.);
	float wisp = texture(weather_noise,close_uv + vec2(.03,.18)*(bank-.5)).r;
	float density = .40*base + .41*bank + .19*wisp;
	return .105 + .50*smoothstep(.34,.69,density);
}

float snowflakes(vec2 p, float grid, vec2 wind, float size) {
	vec2 q = (p - wind*seconds)/grid;
	vec2 at = fract(q);
	vec3 seed = weather_random(floor(q));
	vec2 center = mix(vec2(.21),vec2(.79),seed.xy);
	float radius = size*(.60+.55*seed.z);
	float dy = (at.y-center.y)*grid;
	if (abs(dy) > radius+.6) return 0.;
	center.x += .14*sin(seconds*(.95+seed.y)+seed.z*6.28);
	vec2 d = vec2((at.x-center.x)*grid,dy);
	return (1.-smoothstep(radius-.6,radius+.6,length(d))) * (.48+.52*seed.z);
}

vec3 atmosphere(vec3 scene, vec2 p) {
	vec3 out_rgb;
	vec2 back = p + camera_px*.32;
	vec2 front = p + camera_px*.58;
	if (weather==1) {
		out_rgb = grade(scene,vec3(.84,.89,.94),.78,1.04,vec3(.58,.65,.72),.10);
		if (precipitation) {
			float far_rain = shower(back,vec2(32.,48.),580.,.14,.66,1.3,vec2(14.,22.));
			float near_rain = shower(front,vec2(64.,96.),920.,.18,.53,2.,vec2(26.,38.));
			out_rgb = mix(out_rgb,vec3(.67,.75,.82),far_rain*.24);
			out_rgb += (1.-out_rgb)*vec3(.76,.83,.89)*near_rain*.31;
		}
	} else if (weather==2) {
		out_rgb = grade(scene,vec3(.91,.96,1.),.78,1.03,vec3(.74,.83,.92),.075);
		if (precipitation) {
			float gust = sin(seconds*.79)*14. + sin(seconds*1.77)*4.;
			float snow = .54*snowflakes(back+vec2(gust*.5,0.),28.,vec2(-12.,44.),1.0)
			           + .84*snowflakes(front+vec2(gust,0.),44.,vec2(-31.,81.),1.55)
			           + .91*snowflakes(p+camera_px*.78+vec2(gust*1.8,0.),91.,vec2(-52.,127.),2.43);
			out_rgb = mix(out_rgb,vec3(.95,.98,1.),min(snow,1.));
		}
	} else if (weather==3) {
		float depth = fog_density(back,front);
		out_rgb = grade(scene,vec3(.89,.93,.97),.72,.93,vec3(.74,.79,.83),depth);
	} else {
		vec2 wind = vec2(84.,8.);
		vec2 scale = vec2(270.,59.);
		float drift = haze((back-seconds*wind)/scale)+.55*haze((front-seconds*wind*1.5)*2./scale)-.775;
		out_rgb = grade(scene,vec3(.95,.86,.74),.75,.94,vec3(.66,.56,.44),.22+drift*.18);
		if (precipitation) out_rgb = mix(out_rgb,vec3(.83,.71,.54),flake(front,40.,260.,1.,true)*.24);
	}
	return mix(scene,out_rgb,intensity);
}

void fragment() {
	vec2 uv = UV;
	if (wet > 0.0) {
		uv.x += sin(floor(UV.y / (TEXTURE_PIXEL_SIZE.y * 12.0)) * TEXTURE_PIXEL_SIZE.y * 456.0 + TIME * 1.8) * TEXTURE_PIXEL_SIZE.x * 1.5 * wet;
	}
	vec4 scene = texture(TEXTURE, uv);
	if (wet == 0. && weather != 0) {
		vec3 air = atmosphere(scene.rgb, floor(uv*view_size));
		// Fog and rain scatter ambient light. Avoid whitening the night sky.
		scene.rgb = min(scene.rgb, air) + max(air - scene.rgb, vec3(0.0)) * sky_tint;
	}
	if (sensor_tick >= 0.) {
		float tick = sensor_tick;
		vec2 grid = vec2(22.0, 22.0 * TEXTURE_PIXEL_SIZE.x / TEXTURE_PIXEL_SIZE.y);
		vec2 cell = floor(uv * grid + vec2(tick * 0.35, 0.0));
		float n = noise_cell(cell + tick);
		if (n < 0.065) {
			float shift = noise_cell(cell.yx + tick + 4.0) - 0.5;
			vec2 displaced = clamp(uv + vec2(shift * 0.26, 0.025), vec2(0.0), vec2(1.0));
			vec3 block = texture(TEXTURE, displaced).rgb;
			block.r = texture(TEXTURE, displaced + vec2(0.008, 0.0)).r;
			block.b = texture(TEXTURE, displaced - vec2(0.008, 0.0)).b;
			float stripe = noise_cell(vec2(floor(uv.y * 240.0), tick));
			scene.rgb = mix(scene.rgb, block * 1.13 + vec3(0.08, 0.21, 0.26) * stripe, 0.85);
		}
	}
	if (wet > 0.0) {
		scene.rgb = mix(scene.rgb, vec3(0.0745,0.3294,0.4118)*sky_tint, 0.1255 * wet);
		float edge = smoothstep(0.28, 0.7, length(UV - vec2(0.5)));
		scene.rgb = mix(scene.rgb, vec3(0.035,0.216,0.263)*sky_tint, edge * 0.53 * wet);
	}
	COLOR = scene;
}
