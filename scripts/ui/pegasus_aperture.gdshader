shader_type canvas_item;
render_mode unshaded;

// Signed forward distance and cross-track offset from the physical bow.
// All rig layers share this material, including the weapon and shield.
uniform vec2 mouth;
uniform float forward_scale;
uniform vec2 opening;
varying vec2 local;

void vertex() {
	vec2 offset = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy - mouth;
	local = offset * forward_scale;
}

void fragment() {
	if (local.x < 0.0) {
		if (local.x < -opening.x || abs(local.y) > opening.y) {
			discard;
		}
		float light = smoothstep(-opening.x, 0.0, local.x);
		COLOR.rgb *= mix(vec3(0.36, 0.39, 0.53), vec3(1.0), light);
	}
}
