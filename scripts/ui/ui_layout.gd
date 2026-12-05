extends RefCounted
## Shared Canvas scaler: 1920x1080 reference pixels, 150% UI density.
## Canvas items remain vector rendered at native resolution; expand preserves aspect.
const REFERENCE := Vector2i(1920, 1080)
const DENSITY := 1.5

static func configure(window: Window) -> void:
	window.content_scale_size = REFERENCE
	window.content_scale_factor = DENSITY
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND

static func safe_insets(canvas_size: Vector2) -> Vector4:
	if not OS.has_feature("android"): return Vector4.ZERO
	var screen := Vector2(DisplayServer.screen_get_size())
	if screen.x <= 0 or screen.y <= 0: return Vector4.ZERO
	var safe := DisplayServer.get_display_safe_area()
	if not safe.has_area(): return Vector4.ZERO
	var ratio := canvas_size / screen
	return Vector4(safe.position.x * ratio.x, safe.position.y * ratio.y,
		(screen.x - safe.end.x) * ratio.x, (screen.y - safe.end.y) * ratio.y)
