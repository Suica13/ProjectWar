shader_type canvas_item;
render_mode unshaded, blend_add;
uniform float simulation_time = 0.0;
varying vec4 particle_tint;
varying vec2 spark_state;

float seed(float i) {
	return fract(52.982 * fract(i*0.06711056+0.00583715));
}

void vertex() {
	particle_tint = COLOR;
	spark_state = vec2(-1.0);
	float age = mod(mod(simulation_time,2.0)-INSTANCE_CUSTOM.x+2.0,2.0);
	float life = INSTANCE_CUSTOM.y;
	if (particle_tint.a <= 0.001) {
		VERTEX = vec2(0.0);
	} else if (life > 0.0) {
		float fade = pow(clamp(1.0-age/life,0.0,1.0),2.0);
		VERTEX.x *= 1.57;
		VERTEX.y *= 1.0 + 0.55*(1.0 - fade);
		VERTEX += INSTANCE_CUSTOM.zw*age;
		particle_tint.a *= fade;
	} else {
		// One GPU slot per fan of incandescent fragments. The stamp changes
		// their directions and timing on every landing.
		float i = INSTANCE_CUSTOM.z;
		float height = INSTANCE_CUSTOM.w;
		float count = 8.0+4.0*floor(4.0*height+0.5);
		float key = i+INSTANCE_CUSTOM.x*233.0;
		float a = seed(key);
		float b = seed(key+41.0);
		float c = seed(key+3.0);
		age -= 0.078*b*b;
		life = 0.26+0.28*a;
		float progress = clamp(age/life,0.0,1.0);
		float angle = (i+0.67*c)*6.283185/count + INSTANCE_CUSTOM.x;
		vec2 axis = vec2(cos(angle),sin(angle));
		vec2 normal = vec2(-axis.y,axis.x);
		float speed = (102.0+120.0*c)*(0.72+0.54*height);
		float distance_out = speed*(1.0-exp(-5.5*max(age,0.0)))/5.5;
		float start = mix(5.0,10.5,step(2.5,-INSTANCE_CUSTOM.y));
		float hop = abs(sin(progress*5.2))*4.5*b*(1.0-progress);
		vec2 head = axis*(start+distance_out)-vec2(0.0,hop);
		float len = 3.0+(11.0+9.0*b)*exp(-6.2*max(0.0,age));
		float width = 5.0+5.0*progress;
		VERTEX = head + axis*(VERTEX.x-0.27)*len + normal*VERTEX.y*width;
		spark_state = vec2(progress,c);
		particle_tint.a *= age>=0.0 ? 1.0-smoothstep(0.32,1.0,progress) : 0.0;
	}
	if (particle_tint.a <= 0.001) VERTEX=vec2(0.0);
}

void fragment() {
	if (spark_state.x < 0.0) {
		float across = max(0.0,1.0-abs(UV.y*2.0-1.0));
		float along = smoothstep(0.0,0.240,min(UV.x,1.0-UV.x));
		COLOR = vec4(particle_tint.rgb + vec3(0.32)*pow(across,6.0),particle_tint.a*across*across*along);
	} else {
		float age = spark_state.x;
		float k = spark_state.y;
		vec2 p = vec2(UV.x-0.77,UV.y-0.5);
		float heat = max(0.0,1.0-1.3*age);
		float distance_to_tip = length(p*vec2(1.8,1.0));
		float filament = exp(-abs(p.y)*30.0)*smoothstep(-0.76,-0.03,p.x)*(1.0-smoothstep(-0.02,0.04,p.x));
		float halo = exp(-distance_to_tip*9.5);
		float tip = exp(-distance_to_tip*28.0);
		vec3 gold = vec3(1.0,0.38,0.035);
		vec3 light = vec3(1.0,0.18,0.015)*(0.84*halo+filament*0.65);
		light += mix(gold,vec3(1.0,0.91,0.52),heat)*(tip*2.8+filament*heat*1.65);
		// Small chips diverge from the main spark and cool independently.
		for(int j=0;j<3;j++) {
			float n = fract(k*5.7+float(j)*0.381);
			vec2 d = p + vec2(0.59*n-0.13+age*0.32,(j==1?-1.0:1.0)*(0.07+0.27*n));
			float sliver = exp(-length(d*vec2(0.69,1.0))*38.0);
			light += gold*sliver*(1.9+n*1.6);
		}
		float opacity = min(1.0,max(light.r,max(light.g,light.b)));
		COLOR = vec4(light/max(0.001,opacity), opacity*particle_tint.a);
	}
}
