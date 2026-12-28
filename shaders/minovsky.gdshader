shader_type canvas_item;
render_mode unshaded;
uniform vec2 center;
uniform vec2 second_center;
uniform bool second_active;
uniform float radius;
uniform bool blind;
uniform vec2 aspect;
void fragment() {
	float d = length((UV-center) * aspect);
	if (second_active) {
		d = min(d, length((UV-second_center) * aspect));
	}
	float zone = 1.0-smoothstep(radius-0.012,radius,d);
	float ring = 1.0-smoothstep(0.0,0.009,abs(d-radius));
	vec2 q = floor(FRAGCOORD.xy*0.55);
	vec3 hash = fract(vec3(q,floor(TIME*14.0)) * vec3(0.1031,0.1030,0.0973));
	hash += dot(hash,hash.yzx+33.33);
	float n = fract((hash.x+hash.y)*hash.z);
	float a = (0.08+0.34*step(0.78,n)) * max(zone,blind ? 0.58 : 0.0);
	COLOR = vec4(mix(vec3(0.08,0.18,0.25),vec3(0.63,0.94,1.0),n),a+ring*0.44);
}
