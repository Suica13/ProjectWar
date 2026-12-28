// Local +X is down the bore. Project a circular wave seen edge-on, with a
// soft veil inside the front. Correct the thickness along the compressed axis.
vec2 muzzle_front(vec2 p, float radius, float squeeze, float sharpness) {
	vec2 q = vec2(p.x*squeeze,p.y);
	float r = length(q);
	float d = (radius-r)/(1.0+(squeeze-1.0)*abs(q.x)/max(r,0.001));
	float edge = exp(-abs(d)*sharpness);
	float veil = smoothstep(-0.03,0.018,d)*exp(-max(0.0,d)*sharpness*0.18);
	return vec2(edge,veil);
}

// One angular cell per spark. Use a wider fan than the projected ring so
// individual flecks overtake the rim and coast away from the muzzle.
float muzzle_spray(vec2 p, float t, float cells) {
	float r = length(p);
	if (r>0.98 || r<0.06 || t>=1.0) return 0.0;
	float sector = (atan(p.y,p.x+0.00001)+3.141593)*(cells/6.283185);
	float id = floor(sector);
	float seed = hash_cell(vec2(id,5.0));
	float speed = hash_cell(vec2(id,23.0));
	float age = clamp((t-0.115*seed)*(0.94+0.54*speed),0.0,1.0);
	float head = (0.48+0.46*speed)*age*(2.0-age);
	float tail = head-r;
	float width = abs(fract(sector)-0.17-0.66*seed)*max(0.16,r)*(6.283185/cells);
	float point = exp(-abs(tail)*92.0);
	float ray = smoothstep(-0.015,0.0,tail)*(1.0-smoothstep(0.0,0.035+0.095*(1.0-age),tail));
	return (point+0.62*ray)*exp(-width*115.0)*(1.0-smoothstep(0.41,1.0,age));
}

// A charged rifle opens a short, split aperture. The tips peel forward
// slightly faster than the centre. Uncharged shots keep their normal flash.
vec3 charged_rifle_flash(vec2 p, vec3 tint, float t, float detail) {
	float u = t*(2.0-t);
	vec2 q = p-vec2(0.19*u,0.0);
	float r = length(p);
	float fade = 1.0-smoothstep(0.30,1.0,t);
	float focus = exp(-abs(p.y)*68.0-abs(p.x)*3.8);
	float crosslight = exp(-abs(p.x)*92.0-abs(p.y)*6.0);
	vec3 light = (tint*(2.6*exp(-r*6.8)+1.9*crosslight+1.7*focus)
		+vec3(2.4*exp(-r*13.0)+focus))*(1.0-smoothstep(0.02,0.60,t));
	float radius = 0.035+0.68*u;
	q.x -= 0.08*abs(q.y);
	vec2 rim = muzzle_front(q,radius,3.6,82.0);
	float cap = smoothstep(0.08,0.54,abs(q.y)/radius);
	light += ((tint+0.28)*rim.x*0.58+tint*rim.y*0.38)*cap*fade;
	if (detail>0.5) {
		light += (tint+0.49)*muzzle_spray(vec2(p.x*1.5-0.28*u,p.y),t,20.0)*0.94;
	}
	return light*(1.0-smoothstep(0.85,0.99,r));
}

// Beam bazookas throw a broad wave from the barrel, followed a little later
// by a smaller, brighter shock farther along the shot.
vec3 heavy_discharge_waves(vec2 p, vec3 tint, float t, float detail) {
	float u = t*(2.0-t);
	vec2 q = p-vec2(0.085*u,0.0);
	vec2 front = muzzle_front(q,0.03+0.83*u,3.85,56.0);
	vec3 light = ((tint+0.16)*front.x*0.42+tint*front.y*0.43)*(1.0-smoothstep(0.23,0.93,t));
	if (t>0.15) {
		float v = (t-0.15)/0.85;
		vec2 echo = muzzle_front(p-vec2(0.10+0.33*v,0.0),0.04+0.52*v*(2.0-v),4.6,86.0);
		light += ((tint+0.24)*echo.x*0.41+tint*echo.y*0.26)*(1.0-smoothstep(0.16,1.0,v));
	}
	if (detail>0.5) {
		light *= 0.54+0.92*cloud(q*10.0-vec2(1.8*t,0.0));
		light += (tint+0.46)*muzzle_spray(vec2(p.x*1.15-0.20*u,p.y),t,29.0);
	}
	return light*(1.0-smoothstep(0.86,0.99,length(p)));
}
