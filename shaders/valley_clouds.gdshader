shader_type canvas_item;
render_mode unshaded;
uniform sampler2D cloud_bank : repeat_enable, filter_linear;
uniform vec2 map_size;
uniform float viewer_height;

void fragment() {
	float surface = texture(TEXTURE, UV).r * 255.0 - 100.0;
	float depth = smoothstep(10.0, 31.0, viewer_height - surface);
	if (depth <= 0.0) { discard; }
	vec2 xy = UV * map_size;
	float a = textureLod(cloud_bank, (xy - vec2(TIME*13.0,TIME*3.0)) / vec2(1180.0,710.0), 0.0).a;
	float b = textureLod(cloud_bank, (xy.yx + vec2(TIME*2.0,-TIME*8.0)) / vec2(1510.0,1920.0), 0.0).a;
	COLOR = vec4(vec3(0.80,0.88,0.93), depth*(0.045 + a*0.40 + b*0.24));
}
