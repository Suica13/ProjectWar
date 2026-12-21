shader_type canvas_item;
uniform float wet = 0.0;
uniform bool damaged_sensor = false;

float noise_cell(vec2 p) {
	vec3 v = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}

void fragment() {
	vec2 uv = UV;
	if (wet > 0.0) {
		uv.x += sin(floor(UV.y / (TEXTURE_PIXEL_SIZE.y * 12.0)) * TEXTURE_PIXEL_SIZE.y * 456.0 + TIME * 1.8) * TEXTURE_PIXEL_SIZE.x * 1.5 * wet;
	}
	vec4 scene = texture(TEXTURE, uv);
	if (damaged_sensor) {
		// Short irregular bursts of displaced video blocks, below the HUD.
		float tick = floor(TIME * 7.0);
		if (noise_cell(vec2(tick, 8.0)) < 0.44) {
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
	}
	if (wet > 0.0) {
		scene.rgb = mix(scene.rgb, vec3(0.0745,0.3294,0.4118), 0.1255 * wet);
		float edge = smoothstep(0.28, 0.7, length(UV - vec2(0.5)));
		scene.rgb = mix(scene.rgb, vec3(0.035,0.216,0.263), edge * 0.53 * wet);
	}
	COLOR = scene;
}
