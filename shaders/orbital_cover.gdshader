shader_type canvas_item;

// Solid orbital art keeps its authored sample pitch. The shared CoverEdge
// draws its outline separately, using the same cell and pixel grid.
instance uniform vec4 cell_uv = vec4(0.0, 0.0, 1.0, 1.0);
instance uniform float pixel_step = 1.0;

void fragment() {
    vec2 pitch = TEXTURE_PIXEL_SIZE * pixel_step;
    vec2 uv = cell_uv.xy + (floor((UV - cell_uv.xy) / pitch) + 0.5) * pitch;
    vec4 src = texture(TEXTURE, min(uv, cell_uv.zw - 0.5 * pitch));
    COLOR = vec4(src.rgb, step(0.5, src.a));
}
