shader_type canvas_item;

// Sprite2D supplies the final frame and texel grid, also used by CoverEdge.
// Keep the same alpha cutoff as the silhouette without re-sampling the atlas.
void fragment() {
    COLOR.a = step(0.5, COLOR.a);
}
