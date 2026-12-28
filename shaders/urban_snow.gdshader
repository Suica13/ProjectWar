shader_type canvas_item;

// Static deposits follow the original map pixels. No changes to collision,
// sprites outside this material, or the albedo of the underlying assets.
uniform sampler2D weather_noise : repeat_enable, filter_linear;
uniform sampler2D water_cells : repeat_disable, filter_nearest;
uniform vec2 map_size;
uniform bool roofs;
uniform bool rubble;
// Only fresh rubble needs a temporary material. Avoid the per-instance
// uniform buffer on mobile canvas backends.
uniform float settled = 1.0;
uniform bool dark_city;
uniform bool canopy;
uniform bool wilderness;
uniform float strength;
varying vec2 world_px;
varying float local_y;

void vertex() {
	world_px = (MODEL_MATRIX * vec4(VERTEX,0.,1.)).xy;
	local_y = VERTEX.y;
}

void fragment() {
	vec3 src = COLOR.rgb;
	float luma = dot(src,vec3(.299,.587,.114));
	// Quantizing interpolated positions on rotated tree quads produces seams
	// at atlas batch boundaries. Sample foliage continuously in world space.
	vec2 p = canopy ? world_px : floor(world_px/2.5)*2.5;
	float drift = texture(weather_noise,p/vec2(1730.,1080.)).r;
	float edge = texture(weather_noise,p/vec2(228.,160.)).r;
	float snow = .72*drift + .28*edge;
	vec3 frost = vec3(.79,.86,.92) + (snow-.5)*.27 + (luma-.54)*.36;
	float cover;
	if (canopy) {
		// Keep shadows between branches, with more snow on exposed needles.
		cover = .98*smoothstep(.105,.265,luma+.15*(snow-.5))*smoothstep(.25,.75,COLOR.a);
	} else if (rubble) {
		// Sparse deposits on exposed slabs, no facade mask on flattened ruins.
		float slabs = smoothstep(.14,.46,luma+.19*(snow-.5));
		cover = slabs*(.42+.48*snow)*clamp(settled, 0., 1.);
	} else if (roofs) {
		// Preserve dark machinery, windows and the south-facing facades.
		float roof = 1.-smoothstep(22.,88.,local_y*2.5);
		float surface = smoothstep(.29,.60,luma+.27*(snow-.5));
		cover = surface*mix(.20,.98,roof);
		if (dark_city) {
			// The original 30 px towers have a shallow roof above rows of windows.
			float ledge = smoothstep(.15,.30,luma);
			float top = (1.-smoothstep(-6.,-4.,local_y))*smoothstep(.09,.18,luma);
			cover = max(.46*ledge,top*(.66+.32*snow));
		}
	} else if (dark_city) {
		float grass = smoothstep(.01,.05,src.g-src.b);
		float drifts = smoothstep(.32,.72,snow);
		cover = mix(.14+.39*drifts,.89,max(grass,smoothstep(.32,.52,luma)));
	} else if (wilderness) {
		// Coastline art is finer than the collision grid. Keep blue water open
		// and let sand and exposed stone show through at the snow line.
		float wet_cell = texture(water_cells,world_px/map_size).r;
		float water = smoothstep(.015,.085,src.b-src.r+.04*wet_cell);
		float bank = smoothstep(.14,.46,luma+.28*(snow-.5)+.5*(src.g-src.b));
		cover = mix(.26,.97,bank)*(1.-water);
	} else {
		// Water collision cells can straddle diagonal embankments. Refine them
		// with the blue channel of the source art so quay stones stay continuous.
		float wet_cell = texture(water_cells,world_px/map_size).r;
		float water = smoothstep(.025,.075,src.b-src.r)*(1.-smoothstep(.30,.42,luma));
		water = max(water,wet_cell*(1.-smoothstep(.20,.32,luma)));
		float sidewalk = smoothstep(.38,.49,luma+(snow-.5)*.12);
		float dusting = .085 + .22*smoothstep(.53,.70,snow);
		if (luma>.24 && luma<.39 && water<.5) {
			// Snow banks on the road side of a curb, broken up by wind.
			vec2 d = TEXTURE_PIXEL_SIZE * floor(2.0+8.0*edge);
			// Sample TEXTURE directly. Some renderers cannot pass the canvas
			// built-in sampler to a helper. Require a broad pale surface
			// beyond the curb so thin lane markings do not create snow banks.
			float pavement = 0.;
			vec2 axis = vec2(d.x,0.);
			for (int i=0; i<4; i++) {
				if (i==2) axis = vec2(0.,d.y);
				float near_luma = texture(TEXTURE,UV+axis).r;
				if (near_luma >= .44) {
					pavement = max(pavement,min(near_luma,texture(TEXTURE,UV+axis*2.6).r));
				}
				axis = -axis;
			}
			float bank = smoothstep(.44,.54,pavement)*smoothstep(.33,.62,snow);
			dusting = max(dusting,.58*bank);
		}
		float grass = smoothstep(.0,.06,src.g-src.b)*step(src.r-.05,src.g);
		cover = mix(dusting,.94,max(sidewalk,.77*grass))*smoothstep(.14,.30,luma)*(1.-water);
	}
	vec3 cool = mix(src,vec3(luma)*vec3(.84,.96,1.09),.6);
	COLOR.rgb = mix(src,mix(cool,frost,cover),strength);
}
