shader_type canvas_item;
render_mode unshaded;

// A single continuous band. Project onto the selected direction so the
// highlight has no split at +/-PI, even for the lower slot.
uniform vec2 focus_dir = vec2(0.);
uniform float sector_limit = 0.;
uniform vec4 accent : source_color = vec4(0.15,0.92,0.89,1.0);

void fragment(){
	vec2 pos = UV * 2.0 - 1.0;
	float r = max(0.001,length(pos));
	float aa = max(fwidth(r),0.001);
	float edge = smoothstep(0.368-aa,0.368+aa,r) * (1.0-smoothstep(0.994-aa,0.994+aa,r));
	float focus = smoothstep(sector_limit,1.0,dot(pos/r,focus_dir)) * length(focus_dir);
	float rim = smoothstep(0.973,0.988,r) + 1.0-smoothstep(0.371,0.384,r);
	float sheen = 1.0-smoothstep(0.0,0.28,abs(r-0.96));
	vec3 ink = mix(vec3(0.016,0.063,0.106),vec3(0.03,0.14,0.19),sheen);
	vec3 rgb = ink + accent.rgb * focus * (0.16 + 0.24 * sheen);
	rgb = mix(rgb, mix(vec3(0.26,0.53,0.61),accent.rgb,focus),rim*0.87);
	COLOR = vec4(rgb,edge * (0.70+focus*0.13+rim*0.11)*COLOR.a);
}
