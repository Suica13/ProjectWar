shader_type canvas_item;
render_mode unshaded;
varying vec4 fx;
void vertex(){ fx = INSTANCE_CUSTOM; }
void fragment(){
    vec2 p = UV * 2.0 - 1.0;
    float d = length(p);
    vec4 c;
    if (fx.x < 0.5) { // Ground shadow.
        c = vec4(0.016,0.031,0.053,0.39 * (1.0-smoothstep(0.65,1.0,d)));
    } else if (fx.x < 1.5) { // Tracer.
        float falloff = max(0.0,1.0-abs(p.y));
        c = vec4(mix(vec3(1.0,0.38,0.04),vec3(1.0,1.0,0.91),falloff*falloff),
            falloff * smoothstep(0.0,0.84,UV.x));
    } else if (fx.x < 2.5) { // Muzzle or impact.
        float star = max(0.0,1.0-min(abs(p.x),abs(p.y))*8.0);
        float brightness = max(0.0,1.0-d);
        vec3 hot = mix(vec3(1.0,0.46,0.05),vec3(0.42,0.8,1.0),fx.z);
        c = vec4(mix(hot,vec3(1.0,1.0,0.91),smoothstep(0.34,0.76,brightness)),
            min(1.0,brightness*(1.75+star))*fx.y);
    } else if (fx.x < 3.5) { // Boost plume.
        float power = max(0.,1.-abs(p.y)/max(0.01,UV.x));
        c = vec4(mix(vec3(0.13,0.44,1.),vec3(0.95,1.,1.),power*UV.x),power*UV.x);
    } else { // Viewer-relative team plate.
        c = abs(p.x)>0.94 || abs(p.y)>0.63 ? vec4(0.01,0.06,0.1,0.88) : vec4(0.18,0.87,1.,0.87);
    }
    COLOR = c;
}
