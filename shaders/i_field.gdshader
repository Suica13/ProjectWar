shader_type canvas_item;
render_mode blend_mix, unshaded;
uniform float age;
uniform vec2 contact;
varying vec2 surface;

void vertex() {
	surface = VERTEX / vec2(398.0,348.0);
}

void fragment() {
	vec2 p = surface;
	float d = length(p-contact);
	float wave = d-1.42*age;
	float pulse = cos(31.*wave)*exp(-abs(wave)*5.2);
	float surge = exp(-d*4.8-age*4.);
	float r = length(p)+.060*surge+.017*pulse+.008*exp(-d*4.)*sin(d*56.-age*29.);
	float edge = 1.-r;
	float fade = 1.-smoothstep(.12,.98,age);
	float zone = smoothstep(-.36,.54,dot(p,contact))*(1.-smoothstep(.32,1.12,d-2.*age));
	float film = (.133+.09*smoothstep(.57,1.,r))*(1.-smoothstep(.98,1.007,r));
	float rim = .34*exp(-abs(edge)*53.)+.35*exp(-abs(edge)*210.)+.115*exp(-abs(edge)*17.);
	float refraction = exp(-abs(edge-.023+.005*pulse)*155.)*surge*.62;
	float pressure = (.105*pulse+.08*exp(-abs(wave)*12.))*(1.-smoothstep(.85,1.02,r));
	float hit = exp(-age*7.1);
	float spark = .93*exp(-d*14.)*(.2+hit*1.75)+.45*exp(-abs(p.y-contact.y)*162.-d*5.)*hit;
	COLOR = vec4(vec3(1.),COLOR.a*clamp((zone*(film+rim+pressure+refraction)+spark)*fade,0.,1.));
}
