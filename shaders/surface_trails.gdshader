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
		float wet = segment.w;
		float imprint = 1.0-smoothstep(0.86,1.0,side);
		float tread = smoothstep(0.12,0.3,side);
		float lip = smoothstep(0.75,0.86,side);
		float exposure = 1.0-smoothstep(0.1,mix(0.49,1.0,snow),t);
		float depth = 0.23+wet*0.12+snow*0.21;
		vec3 dirt = mix(vec3(0.063,0.059,0.055),vec3(0.15,0.22,0.29),snow);
		vec3 glint = mix(dirt,vec3(0.82,0.91,0.95),clamp(lip*(snow*0.62+wet*0.32),0.0,1.0));
		mark = vec4(glint,imprint*exposure*(depth+0.15*tread));
	}
	COLOR = mark;
}
