shader_type canvas_item;
render_mode unshaded, blend_add;

// Age comes from the simulated shot or muzzle event so paused frames stay still.
varying vec4 state;
void vertex() {
	state = INSTANCE_CUSTOM;
}

vec3 muzzle(vec2 p, vec3 tint, float age, float detail) {
	float falloff = (1.0 - age) * (1.0 - age * 0.67);
	float radius = length(p);
	float bloom = exp(-radius * 0.057);
	float glint = exp(-abs(p.y) * 0.68 - abs(p.x) * 0.035)
	            + exp(-abs(p.x) * 0.87 - abs(p.y) * 0.057);
	vec3 light = tint * (2.05 * bloom + glint * 1.50) + vec3(2.3 * exp(-radius * 0.16));
	if (detail > 0.5) {
		float ring = abs(length(p * vec2(1.45, 1.0)) - (6.0 + age * 49.0));
		light += tint * (0.44 * exp(-ring * 0.76));
		// Short ejecta depart from the barrel, independently of the flying round.
		for (int i = 0; i < 5; ++i) {
			float f = float(i);
			float a = (f - 2.0) * 0.55 + 0.14;
			vec2 d = vec2(cos(a), sin(a));
			float travel = (12.0 + age * 61.0) * (0.71 + 0.27 * fract(0.71 * f));
			vec2 q = p - d * clamp(dot(p,d), travel, travel + 8.0);
			light += (tint + vec3(0.35)) * (1.0 - smoothstep(0.0, 1.35, length(q)));
		}
	}
	// Keep a pinpoint discharge at the barrel as the expanding flare fades.
	light += vec3(1.8) * exp(-radius * 0.29) + tint * exp(-radius * 0.10);
	// Fade along an ellipse inside the quad, including rotated muzzle flashes.
	float envelope = 1.0 - smoothstep(23.0, 56.0, length(p * vec2(0.70, 1.0)));
	return light * falloff * envelope;
}

vec3 gather_light(vec2 p, vec3 tint, float t, float detail) {
	float radius = length(p);
	float strength = t * t;
	float line = exp(-abs(p.y) * 0.95 - abs(p.x) * 0.062);
	vec3 light = (tint * (1.65 * exp(-radius * 0.084) + line) + vec3(1.4 * exp(-radius * 0.30))) * strength;
	if (detail > 0.5) {
		float ring = abs(radius - 39.0 * (1.0 - t));
		light += tint * exp(-ring * 0.9) * (0.14 + t * 0.32);
		for (int i = 0; i < 6; ++i) {
			float a = float(i) * 1.047 + 0.4 * t;
			vec2 d = vec2(cos(a), sin(a));
			float r = (1.0 - t) * (32.0 + 16.0 * fract(float(i) * 0.6));
			vec2 q = p - d * clamp(dot(p,d), r, r + 6.0);
			light += (tint + vec3(0.33)) * (1.0 - smoothstep(0.0, 1.1, length(q)));
		}
	}
	return light * smoothstep(0.0, 0.25, t) * (1.0 - smoothstep(32.0, 54.0, radius));
}

// Distances increase backwards from the physical point of contact. The thin
// wake is part of the same quad and cannot extend behind the launch point.
vec3 bolt(vec2 p, vec3 tint, float age, float body, float extent, float wake, bool heavy) {
	float x = p.x;
	float u = clamp(x / 198.0, 0.0, 1.0);
	float y = abs(p.y);
	float nose = smoothstep(0.0, heavy ? 23.0 : 16.0, x);
	float tail = body - x;
	float phase = x * 0.078 - age * 41.0;
	// Keep the feed bright at the barrel. As the pulse detaches, taper the
	// same core, sheath and bloom continuously into the fading wake.
	float released = max(smoothstep(134.0, 198.0, body), smoothstep(0.0, 20.0, extent - body));
	float taper = mix(1.0, smoothstep(-28.0, 62.0, tail), released);
	float persistence = 1.0 - smoothstep(0.0, max(wake, 0.01), -tail);
	float strength = mix(0.27, 1.0, taper) * persistence;
	float width = (5.6 + 0.28 * sin(phase)) * (1.0 - 0.55 * u) * nose;
	width *= mix(0.32, 1.0, taper);
	float core = 1.0 - smoothstep(0.40 * width, 0.55 * width + 0.5, y);
	float edge = 1.0 - smoothstep(max(0.0, width - 0.8), width + 0.6, y);
	float glow = exp(-y * mix(0.38, 0.16, taper)) * (1.0 - 0.5 * u);
	vec3 light = vec3(core * taper) + tint * (0.83 * edge + 1.24 * glow);
	if (wake > 0.0) {
		float arc = 4.0 * u * (1.0 - u);
		float bend = arc * (10.0 + 1.7 * sin(phase)) * taper;
		float strand = exp(-abs(y - bend) * 1.15);
		light += (tint + vec3(0.22)) * strand * smoothstep(6.0, 28.0, x) * smoothstep(0.0, 42.0, tail);
	}
	if (heavy) {
		float shell = width * (1.43 + 0.08*sin(phase*1.6));
		float rim = exp(-abs(y - shell)*1.25)*nose*taper;
		light += tint * (rim*0.94 + glow*0.52) + vec3(core*0.25*taper);
	}
	light *= strength * smoothstep(0.0, 6.0, x);
	if (heavy) light *= smoothstep(0.0, 8.0 + y*1.35, x);
	float end_fade = mix(3.0, 23.0, released);
	return light * smoothstep(0.0, end_fade, extent - x) * (1.0 - smoothstep(17.0, 23.0, y));
}

vec3 impact_light(vec2 p, vec3 tint, float t, float drain, float detail) {
	float r = length(p);
	float feed = 1.0 - smoothstep(drain, drain + 0.17, t);
	float strike = exp(-t * 8.0);
	float pulse = max(strike, feed * (0.57 + 0.10 * sin(58.0 * t)));
	float flash = exp(-abs(p.x) * 0.82 - abs(p.y) * 0.041);
	float surface = length(p * vec2(1.55, 0.92));
	float bloom = exp(-r * 0.061) * (0.38 + pulse * 1.85);
	vec3 light = tint * (bloom + flash * (strike + pulse)) + vec3(2.5 * pulse * exp(-surface * 0.13));
	if (detail > 0.5) {
		float wave = 6.0 + 47.0 * (1.0 - exp(-t * 4.0));
		light += tint * exp(-abs(surface - wave) * 0.82) * (1.0 - t) * 0.86;
		// Short hot streaks fan back towards the incoming beam.
		for (int i = 0; i < 9; i++) {
			float f = float(i);
			float a = 1.12 + 0.51 * f + 0.16 * sin(f * 7.3);
			vec2 dir = vec2(cos(a), sin(a));
			float life = t * (1.08 + fract(f * 0.618));
			float travel = 4.0 + (36.0 + 20.0 * fract(f * 0.71)) * life;
			float len = 2.0 + (1.0 - min(life, 1.0)) * 12.0;
			vec2 q = p - dir * clamp(dot(p,dir), travel, travel + len);
			float spark = (1.0 - smoothstep(0.3, 1.6, length(q))) * (1.0 - smoothstep(0.35, 1.0, life));
			light += spark * (tint + vec3(0.62));
		}
	}
	return light * (1.0 - smoothstep(0.45, 1.0, t)) * (1.0 - smoothstep(46.0, 70.0, r));
}

// Each angular sector contains one tapered shard. Cost is independent of shard count.
float energy_shards(vec2 p, float t, float sectors) {
	float r = length(p);
	float sector = (atan(p.y, p.x + 0.00001) / TAU + 0.5) * sectors;
	float seed = fract(floor(sector) * 0.618034 + 0.17);
	float travel = 1.0 - (1.0 - t) * (1.0 - t);
	float tip = (0.32 + 0.64 * seed) * (0.34 + travel * 0.85);
	float tail = max(0.0, tip - (0.32 - 0.26 * t));
	float side = abs(fract(sector) - 0.24 - 0.5 * fract(seed * 5.1)) * r * TAU / sectors;
	float along = smoothstep(tail, tip, r);
	float width = (0.009 + 0.024 * (1.0 - t) * seed) * (1.0 - 0.75 * along);
	return (1.0 - smoothstep(width * 0.32, width + 0.006, side))
		* smoothstep(tail, tail + 0.065, r) * (1.0 - along * along);
}

// The beam enters from -X. The white strike falls off quickly, then a second
// pulse lands as the last of the beam drains into the armor.
vec3 rifle_impact(vec2 p, vec3 tint, float t, float drain, float detail) {
	float strike = exp(-t * 10.0);
	float surge = 0.56 * exp(-abs(t - min(drain, 0.56)) * 17.0);
	float feed = 1.0 - smoothstep(drain, drain + 0.22, t);
	float power = strike + surge + 0.35 * feed;
	float r = length(p);
	float contact = length(p * vec2(1.65, 0.94));
	float flare = exp(-abs(p.x) * 86.0 - abs(p.y) * 2.7);
	float hot = exp(-contact * 12.0);
	vec3 light = tint * (exp(-r * 5.6) * (0.55 + 3.4 * power) + flare * 3.0 * power);
	light += vec3((hot * 4.4 + flare) * power);
	float wave = 0.09 + 0.76 * (1.0 - exp(-t * 5.0));
	float arc = abs(contact - wave);
	light += (tint + vec3(0.28)) * (exp(-arc * 96.0) + 0.34 * exp(-arc * 19.0))
		* (1.0 - smoothstep(0.04, 0.63, t)) * (0.45 + abs(p.y) / wave);
	if (detail > 0.5) {
		float spray = energy_shards(p, t, 23.0) * (1.0 - smoothstep(-0.35, 0.32, p.x));
		light += (tint * 1.7 + vec3(0.85)) * spray * (1.0 - t);
	}
	return light * (1.0 - smoothstep(0.56, 1.0, t));
}

// Signed longitudinal coordinate is positive in front of the muzzle.
vec3 discharge(vec2 p, vec3 tint, float t, float detail) {
	float r = length(p);
	float fade = (1.0-t)*(1.0-t);
	float forward = smoothstep(-0.08,0.13,p.x);
	float fan = abs(p.y) / (0.04 + max(0.0,p.x)*0.30);
	float plume = forward * exp(-fan*fan - 2.4*abs(p.x));
	float crosslight = exp(-abs(p.x)*125.0 - 2.8*abs(p.y));
	vec3 light = tint * (exp(-r*4.2)*3.0 + crosslight*2.8 + plume*3.6);
	light += vec3(exp(-r*11.0)*4.5 + plume*1.6);
	if (detail > 0.5) {
		for (int i=0; i<9; i++) {
			float f=float(i);
			float a=0.39*(f-4.0)+0.12*sin(f*5.0);
			vec2 d=vec2(cos(a),sin(a));
			float travel=(0.06+t*1.2)*(0.64+0.36*fract(f*0.618));
			vec2 q=p-d*clamp(dot(p,d),travel,travel+0.18*(1.0-t));
			light+=(tint+vec3(0.38))*exp(-length(q)*76.0);
		}
	}
	if (t < 0.52 && detail > 0.5) {
		float u = t / 0.52;
		light += (tint * 2.4 + vec3(0.78)) * energy_shards(p, u, 19.0) * (0.42 + forward) * (1.0 - u);
	}
	return light*fade*(1.0-smoothstep(0.64,0.99,r));
}

// Stagger three waves. The last wave ends at the barrel, so no outer
// orbs disappear when the fully charged filament loop takes over.
vec3 charge_orbs(vec2 p, vec3 tint, float progress, float detail) {
	float r = length(p);
	float radius = 0.02 + 0.115 * sqrt(progress);
	float heat = 0.32 + 0.68 * progress;
	float core = 1.0 - smoothstep(0.35, 1.0, r / radius);
	vec3 light = vec3(core * 1.55) + tint * (core + 1.8 * exp(-r * (14.0 - heat * 8.0)));
	light *= heat;
	for (int i = 0; i < 8; i++) {
		if (detail < 0.5 && i >= 4) break;
		float f = float(i);
		float cycle = progress * 3.0 + fract(f * 0.618);
		float t = fract(cycle);
		float angle = f * 2.40 + floor(cycle) * 1.39 + t * 0.26;
		float distance_out = (0.72 + 0.14 * fract(f * 0.37)) * (1.0 - t * t);
		vec2 center = vec2(cos(angle), sin(angle)) * distance_out;
		float size = (0.048 + 0.030 * fract(f * 0.73)) * (0.74 + 0.26 * t);
		float d = length(p - center) / size;
		float fade = smoothstep(0.0, 0.17, t) * (1.0 - smoothstep(0.88, 1.0, t));
		float ball = 1.0 - smoothstep(0.48, 1.0, d);
		vec3 glow = tint * (ball + 1.45 * exp(-d * 0.88)) + vec3(1.15 * ball);
		light += glow * fade * (1.0 - step(3.0, cycle));
	}
	return light * smoothstep(0.0, 0.05, progress) * (1.0 - smoothstep(0.86, 1.0, r));
}
vec3 charging(vec2 p, vec3 tint, float seconds, float progress, float detail) {
	float r = length(p);
	float ready = step(1.0, progress);
	float beat = 0.5+0.5*cos(19.0*seconds);
	float ignition = exp(-8.0*seconds);
	float energy = 0.32+0.51*progress+ready*(0.17+0.22*beat)+0.53*ignition;
	float focus = exp(-r*(10.0-4.0*energy));
	float core = 1.0-smoothstep(0.01,0.038+0.086*energy,r);
	float glint = exp(-abs(p.y)*100.0 - abs(p.x)*4.0)
	            + exp(-abs(p.x)*125.0 - abs(p.y)*5.8);
	vec3 light = tint*(1.8*focus+glint*energy) + vec3(core*1.8+focus*0.25);
	if (detail > 0.5) {
		// Three curved filaments feed the core continuously when fully charged.
		// The bright knots travel inward while their outer ends dissolve.
		float phase=seconds*1.95+r*1.6;
		vec2 axis=vec2(cos(phase),sin(phase));
		float feed=(ready+ignition)*smoothstep(0.0,0.12,r);
		for (int i=0; i<3; i++) {
			float along=dot(axis,p);
			float dist=abs(dot(vec2(-axis.y,axis.x),p));
			float surge=fract(seconds*1.9+float(i)*0.3333);
			float knot=exp(-abs(along-0.86*(1.0-surge))*11.0);
			float glow=exp(-dist*39.0)*0.42+exp(-dist*118.0);
			float filament=glow*smoothstep(0.0,0.12,along)*(1.0-smoothstep(0.16,0.83,r));
			light+=(tint+vec3(knot*0.8))*filament*(0.86+1.5*knot)*feed;
			axis=mat2(vec2(-0.5,0.8660254),vec2(-0.8660254,-0.5))*axis;
		}
		for (int i=0; i<7; i++) {
			float f=float(i);
			float s=fract(seconds*(1.36+0.44*fract(f*0.47))+f*0.618);
			float a=f*2.40+seconds*0.82+0.55*r;
			vec2 d=vec2(cos(a),sin(a));
			float start=0.82*(1.0-s*s);
			float along=dot(p,d);
			float trail=clamp((along-start)/(0.23+0.24*s),0.0,1.0);
			float dist=length(p-d*max(start,along));
			float streak=exp(-dist*(75.0+70.0*trail))*(1.0-trail);
			light+=(tint+vec3(0.45*(1.0-trail)))*streak*smoothstep(0.0,0.4,s);
		}
	}
	return light*energy*smoothstep(0.0,0.09,seconds)*(1.0-smoothstep(0.72,0.99,r));
}

float hash_cell(vec2 p) {
	vec3 q = fract(p.xyx*vec3(0.1031,0.1030,0.0973));
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}

float cloud(vec2 p) {
	vec2 c = floor(p);
	vec2 u = fract(p);
	u = u*u*(3.0-2.0*u);
	return mix(mix(hash_cell(c),hash_cell(c+vec2(1.0,0.0)),u.x),
	           mix(hash_cell(c+vec2(0.0,1.0)),hash_cell(c+vec2(1.0)),u.x),u.y);
}

// Noise moves with the advancing front. The interior cools first, leaving
// outward-rolling lobes of the projectile colour instead of a flat disc.
vec3 fireball(vec2 p, vec3 tint, float t, float drain, float detail) {
	float r=length(p);
	float radius=0.045+0.64*(1.0-exp(-5.0*t))+0.09*t;
	vec2 q=p/radius;
	float n=cloud(q*3.8+vec2(1.3,-1.5)*t);
	if (detail>0.5) {
		n=0.54*n+0.30*cloud(q*8.0+n*1.7-t*2.0)+0.16*cloud(q*19.0+t*2.8);
	}
	float front=length(q)+0.5*(n-0.5);
	float hot=1.0-smoothstep(0.32,1.09,front+t*1.18);
	float shell=1.0-smoothstep(0.72,1.07,front);
	float flicker=smoothstep(0.24,0.72,1.0-n);
	float roll=smoothstep(-0.18,0.20,front-1.28*t+0.32*flicker);
	float plasma=shell*roll*(0.5+1.28*flicker);
	float feed=1.0-smoothstep(drain,drain+0.16,t);
	float flash=exp(-t*14.0);
	float star=exp(-abs(p.y)*130.0-abs(p.x)*2.0);
	float halo=exp(-r*3.6)*(1.6+flash);
	vec3 light=tint*(halo+plasma+star*flash*2.4+hot*1.2);
	light+=vec3(hot*1.4+plasma*0.17+feed*exp(-r*14.0)*1.6);
	if (detail>0.5) {
		float a=atan(p.y,p.x+0.00001)*3.18;
		float strand=hash_cell(vec2(floor(a),4.0));
		float end=(1.0-exp(-t*6.2))*(0.65+0.36*strand);
		float ray=exp(-abs(fract(a)-0.5)*36.0)*exp(-abs(r-end)*22.0);
		light+=(tint+vec3(0.55))*ray*(1.0-smoothstep(0.18,0.58,t));
	}
	return light*(1.0-smoothstep(0.24,1.0,t))*(1.0-smoothstep(0.74,0.99,r));
}

#include "res://shaders/high_energy_beam.gdshaderinc"
#include "res://shaders/muzzle_waves.gdshaderinc"
#include "res://shaders/ordnance.gdshaderinc"
#include "res://shaders/rotary_gun.gdshaderinc"
#include "res://shaders/kinetic_sniper.gdshaderinc"
#include "res://shaders/beam_sniper.gdshaderinc"
#include "res://shaders/railgun.gdshaderinc"
#include "res://shaders/unit_feedback.gdshaderinc"

void fragment() {
	vec3 tint = COLOR.rgb * COLOR.rgb;
	vec3 rgb;
	vec2 local = UV*2.0-1.0;
	if (state.w > 37.5) {
		rgb = charged_rifle_flash(local,tint,state.x,state.z);
	} else if (state.w > 36.5) {
		rgb = precision_hit(local,tint,state.x,state.y,state.z);
	} else if (state.w > 35.5) {
		rgb = precision_bolt(UV,tint,state.x,state.y,state.z);
	} else if (state.w > 34.5) {
		rgb = precision_flash(local,tint,state.x,state.z);
	} else if (state.w > 33.5) {
		rgb = rail_charge(local,state.x,state.y,state.z);
	} else if (state.w > 32.5) {
		rgb = rail_contact(local,state.x,state.y,state.z);
	} else if (state.w > 31.5) {
		rgb = rail_round(UV,state.x,state.y,state.z);
	} else if (state.w > 30.5) {
		rgb = rail_launch(local,state.x,state.y,state.z);
	} else if (state.w > 29.5) {
		rgb = sniper_contact(local,state.x,state.z);
	} else if (state.w > 28.5) {
		rgb = sniper_round(UV,state.x,state.y,state.z);
	} else if (state.w > 27.5) {
		rgb = sniper_launch(local,state.x,state.z);
	} else if (state.w > 26.5) {
		rgb = rotary_stream(UV,state.x,state.y,state.z);
	} else if (state.w > 7.5) {
		// Skip the transparent corners before evaluating noise and spark paths.
		float edge = (state.w >= 9.5 && state.w <= 10.5) ? 1.0 : 0.99;
		if (dot(local, local) >= edge * edge) rgb = vec3(0.0);
		else if (state.w > 25.5) rgb = rotary_flash(local*vec2(113.0,73.0),state.x,state.z);
		else if (state.w > 24.5) rgb = magnum_contact(local,tint,state.x,state.y,state.z);
		else if (state.w > 23.5) rgb = magnum_launch(local,tint,state.x,state.z);
		else if (state.w > 22.5) {
			// Soft, elongated spill around the solid tracer drawn by the projectile pass.
			rgb = tint * (0.58 * exp(-abs(local.y)*3.7) * (1.0-smoothstep(0.45,0.98,abs(local.x))));
		}
		else if (state.w > 21.5) rgb = rifle_impact(local, tint, state.x, state.y, state.z);
		else if (state.w > 20.5) {
			float t = state.x;
			float fade = (1.0 - t) * (1.0 - t);
			float blade = exp(-abs(local.y) * 54.0 - abs(local.x) * 2.3);
			float cross = exp(-abs(local.x) * 41.0 - abs(local.y) * 5.5);
			float core = exp(-length(local) * 6.5);
			rgb = steel_hit(local, t, state.z) + fade * (
				vec3(2.9, 2.2, 1.5) * (blade + cross) + vec3(2.0, 0.8, 0.18) * core);
			for (int i = 0; i < 9; ++i) {
				float a = float(i) * 2.4;
				vec2 axis = vec2(cos(a), sin(a));
				float reach = (0.14 + 0.76 * t * (2.0 - t)) * (0.72 + 0.28 * sin(a * 3.0));
				vec2 spark = local - axis * clamp(dot(local, axis), reach * 0.52, reach);
				rgb += vec3(2.6, 1.3, 0.33) * exp(-length(spark) * 96.0) * fade;
			}
		}
		else if (state.w > 19.5) {
			float age = state.x;
			float radius = 0.08 + 0.78 * age * (2.0 - age);
			float wave = 1.0 - smoothstep(0.0, 0.05, abs(length(local) - radius));
			float strike = exp(-abs(local.x) * 17.0 - abs(local.y) * 3.8);
			rgb = steel_hit(local, age, state.z)
				+ vec3(0.62, 0.85, 1.0) * wave * (1.0 - age)
				+ vec3(1.0, 0.84, 0.50) * strike * max(0.0, 2.2 - age * 8.0);
		}
		else if (state.w > 18.5) rgb = armor_shock(local, state.x, state.y, state.z);
		else if (state.w > 17.5) rgb = electrical_fault(local, state.x, state.y, state.z);
		else if (state.w > 15.5) rgb = rocket_exhaust(local, state.x);
		else if (state.w > 14.5) rgb = clash_contact(local, state.x, state.z);
		else if (state.w > 13.5) rgb = tackle_wake(local, state.x, state.z);
		else if (state.w > 12.5) rgb = rocket_smoke(local, state.x);
		else if (state.w > 11.5) rgb = illumination(local, vec3(0.65, 0.36, 0.12), state.x);
		else if (state.w > 10.5) rgb = shield_deflection(local, state.x, state.z);
		else if (state.w > 9.5) rgb = shell_burst(local, state.x, state.y, state.z);
		else if (state.w > 8.5) rgb = steel_hit(local, state.x, state.z);
		else rgb = powder_flash(local, state.x, state.y, state.z);
		if (state.w < 9.5 || state.w > 10.5) rgb *= 1.0 - smoothstep(0.83, 0.99, length(local));
		else rgb *= 1.0 - smoothstep(0.985, 1.0, length(local));
	} else if (state.w > 6.5) {
		rgb = charge_orbs(UV*2.0-1.0, tint, state.y, state.z);
	} else if (state.w > 5.5) {
		rgb = charging(UV*2.0-1.0, tint, state.x, state.y, state.z);
	} else if (state.w > 4.5) {
		rgb = discharge(local * vec2(1.4, 1.52), tint, state.x, state.z);
		rgb += heavy_discharge_waves(local,tint,state.x,state.z);
		rgb += illumination(local, tint*0.72, state.x);
	} else if (state.w > 3.5) {
		rgb = fireball(UV*2.0-1.0, tint, state.x, state.y, state.z);
	} else if (state.w > 2.5) {
		rgb = impact_light((UV - vec2(0.5)) * vec2(152.0, 144.0), tint, state.x, state.y, state.z);
	} else if (state.w > 1.5) {
		rgb = gather_light((UV - vec2(0.5)) * 112.0, tint, state.x, state.z);
	} else if (state.w > 0.5) {
		rgb = muzzle((UV - vec2(0.5)) * vec2(245.0, 192.0), tint, state.x, state.z);
		rgb += illumination(local, tint*0.51, state.x);
	} else {
		vec2 p = vec2(mix(abs(state.z), -18.0, UV.x), (UV.y - 0.5) * 48.0);
		// Negative age identifies the large plasma round within the same batch.
		if (state.x < 0.0) rgb = magnum_round(p,tint,-state.x-1.0,state.y,abs(state.z),-state.w);
		else rgb = bolt(p, tint, state.x, state.y, abs(state.z), -state.w, state.z < 0.0);
	}
	// Additive blending multiplies RGB by source alpha. Preserve emitted light
	// while letting unlit fragments leave a transparent viewport untouched.
	float coverage = min(1.0, max(rgb.r, max(rgb.g, rgb.b)));
	COLOR = vec4(rgb / max(coverage, 0.001), COLOR.a * coverage);
}
