shader_type canvas_item;
render_mode unshaded;

uniform float age = 0.0;

void vertex() {
    float phase = INSTANCE_CUSTOM.x * TAU;
    float speed = mix(0.35, 0.78, INSTANCE_CUSTOM.y);
    float pulse = 0.5 + 0.5 * sin(age * speed + phase);
    pulse *= pulse;
    float intensity = mix(0.045, 0.115, INSTANCE_CUSTOM.z);
    COLOR = vec4(0.73, 0.83, 1.0, 0.055 + intensity * pulse * pulse);
}
