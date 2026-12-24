shader_type canvas_item;

// Keep sampling inside the object's own tile on expanded and rotated quads.
instance uniform vec4 cell_uv = vec4(0.0, 0.0, 1.0, 1.0);
instance uniform float pixel_step = 1.0;
instance uniform float line_weight = 1.0;
varying vec2 stroke;
varying vec2 pitch;

void vertex() {
    mat4 transform = CANVAS_MATRIX * MODEL_MATRIX;
    vec2 scale_px = max(vec2(length(transform[0].xy), length(transform[1].xy)), vec2(0.001));
    float width_px = clamp(0.85 + 0.35 * scale_px.x, 1.0, 1.85) * line_weight;
    vec2 margin = width_px / scale_px;
    vec2 corner = sign(UV - 0.5 * (cell_uv.xy + cell_uv.zw));
    stroke = TEXTURE_PIXEL_SIZE * margin;
    pitch = TEXTURE_PIXEL_SIZE * pixel_step;
    VERTEX += corner * margin;
    UV += corner * stroke;
}

vec4 sample_tile(sampler2D tex, vec2 p) {
    vec2 valid = step(cell_uv.xy, p) - step(cell_uv.zw, p);
    vec2 snapped = cell_uv.xy + (floor((p - cell_uv.xy) / pitch) + 0.5) * pitch;
    vec4 value = texture(tex, snapped);
    value.a *= valid.x * valid.y;
    return value;
}

void fragment() {
    vec4 src = sample_tile(TEXTURE, UV);
    if (src.a < 0.5) {
        vec2 u = vec2(stroke.x, 0.0);
        vec2 v = vec2(0.0, stroke.y);
        float edge = max(max(sample_tile(TEXTURE, UV + u).a, sample_tile(TEXTURE, UV - u).a),
                         max(sample_tile(TEXTURE, UV + v).a, sample_tile(TEXTURE, UV - v).a));
        COLOR = vec4(0.004, 0.006, 0.009, step(0.5, edge) * sqrt(line_weight));
    } else {
        COLOR = vec4(src.rgb, 1.0);
    }
}
