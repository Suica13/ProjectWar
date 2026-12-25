shader_type canvas_item;
uniform float clock;
uniform float lifetime;
uniform bool foam;
varying vec4 segment;
void vertex() {
	segment = INSTANCE_CUSTOM;
	segment.x = mod(clock - segment.x + 16.0, 16.0) / lifetime;
	if (foam) {
		float join = 1.0 - UV.x;
		segment.x += join * COLOR.b * 0.25 / lifetime;
		VERTEX.x += VERTEX.y * join * (COLOR.r - 0.5) * 32.0;
		VERTEX.y *= mix(1.0, COLOR.g, join);
	}
}
void fragment() {
	float t = clamp(segment.x,0.0,1.0);
	float along = segment.y + UV.x * segment.z;
	float side = abs(UV.y * 2.0 - 1.0);
	float fade = 1.0 - smoothstep(0.08,1.0,t);
	vec4 mark;
	if (foam) {
		// A spreading bow wave, two broken foam crests and a churned center.
		float wave = sin(along * 0.392699 + UV.y * 9.0 + t * 5.0);
		float edge = 0.18 + 0.73 * t + 0.024 * wave;
		float crest = 1.0 - smoothstep(0.012,0.083,abs(side-edge));
		float ripple = 1.0 - smoothstep(0.0,0.04,abs(side-edge*0.69));
		float churn = max(0.0,1.0-side/edge)*(0.19+0.09*wave);
		mark = vec4(0.71,0.91,0.93,segment.w * fade * (churn + crest*(0.55+0.15*wave)+ripple*0.26));
	} else {
		float snow = segment.y;
		float wet = mod(segment.w,2.0);
		float x = UV.x;
		float imprint;
		float lip;
		float tread;
		if (segment.w >= 4.0) {
			// Chamfered toe, heel and a recessed arch.
			float edge = max(side,abs(x*2.0-1.0));
			edge = max(edge,side + max(0.0,abs(x-0.5)-0.35)*2.0);
			edge += (1.0-smoothstep(0.05,0.12,abs(x-0.37)))*0.32;
			imprint = 1.0-smoothstep(0.85,1.0,edge);
			tread = step(0.31,fract(x*5.0))*step(0.12,side);
			lip = smoothstep(0.71,0.9,edge)*step(0.5,UV.y);
		} else if (segment.w >= 2.0) {
			imprint = 1.0-smoothstep(0.86,1.0,side);
			tread = smoothstep(0.12,0.3,side);
			lip = smoothstep(0.75,0.86,side);
		} else {
			// Individual steel shoes. Recessed center pads and paired link pins.
			float lug = abs(x-0.49+side*0.14);
			float pad = 1.0-smoothstep(0.28,0.39,lug);
			float pin = step(0.67,side)*step(lug,0.23);
			imprint = (0.17+0.83*max(pad,pin))*(1.0-smoothstep(0.88,1.0,side));
			tread = max(pin,step(0.12,side)*(1.0-step(0.61,side)));
			lip = smoothstep(0.73,0.9,side)+step(0.24,lug)*step(lug,0.32);
		}
		float exposure = 1.0-smoothstep(0.1,mix(0.49,1.0,snow),t);
		float depth = (segment.w >= 4.0 ? 0.12 : 0.23)+wet*0.12+snow*0.21;
		vec3 dirt = mix(vec3(0.063,0.059,0.055),vec3(0.15,0.22,0.29),snow);
		vec3 glint = mix(dirt,vec3(0.82,0.91,0.95),clamp(lip*(snow*0.62+wet*0.32),0.0,1.0));
		mark = vec4(glint,imprint*exposure*(depth+0.15*tread));
	}
	COLOR = mark;
}
