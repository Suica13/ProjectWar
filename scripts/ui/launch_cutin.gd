extends Control
## Screen-space identification plate, driven entirely by the carrier's clock.
const FRAME := 136.0
const TEXT_X := FRAME + 18.0
const SEGMENTS := 10
const INK := Color("081725")
const GOLD := Color("ffce72")

var portrait: Texture2D
var unit_name := ""
var designation := ""
var mirrored := false
var launched := false
var accent := Color("75deff")
var heading := FontVariation.new()
var plate_width := 0.0
var title_size := 32
var slide := 0.0
var segments := 0

func setup(unit: Dictionary, faction: String, from_right: bool) -> void:
	name = "LaunchCutin"
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	hide()
	mirrored = from_right
	var side := faction if not faction.is_empty() else str(unit.get("faction", ""))
	if side == "ZEON": accent = Color("ff946e")
	if side == "EFSF": side = "E.F.S.F."
	var code := str(unit.get("code", unit.get("id", ""))).trim_suffix("_CharCustom").replace("_", "-")
	designation = code if side.is_empty() else "%s   /   %s" % [side, code]
	var lang := TranslationServer.get_locale().get_slice("_", 0)
	unit_name = str(unit.get("localization", {}).get(lang, {}).get("name", ""))
	if unit_name.is_empty(): unit_name = tr(str(unit.get("name", code)))
	var path := str(unit.get("materials", {}).get("icon", ""))
	if not path.is_empty() and ResourceLoader.exists(path):
		portrait = load(path) as Texture2D
	heading.base_font = get_theme_default_font()
	heading.variation_embolden = 0.65
	var width := heading.get_string_size(unit_name, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size).x
	title_size = clampi(floori(title_size * 355.0 / maxf(width, 1.0)), 18, title_size)
	plate_width = TEXT_X + clampf(width, 236, 356) + 60
	unit_name = _fit(unit_name, title_size, plate_width - TEXT_X - 52)
	designation = _fit(designation, 17, plate_width - TEXT_X - 30)

func _fit(text: String, pixels: int, width: float) -> String:
	if heading.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x <= width:
		return text
	while heading.get_string_size(text + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x > width:
		text = text.left(-1)
	return text + "…"

func present(age: float, release: float, ignition: bool, end: float) -> void:
	var opacity := smoothstep(0.12, 0.38, age) * (1.0 - smoothstep(end - 0.48, end - 0.18, age))
	visible = opacity > 0
	if not visible: return
	modulate.a = opacity
	slide = (1.0 - opacity) * 64
	launched = ignition
	segments = SEGMENTS if launched else clampi(floori(age / release * SEGMENTS), 0, SEGMENTS - 1)
	queue_redraw()

func _draw() -> void:
	var factor := minf(size.y / 720.0, size.x / 1040.0)
	if factor <= 0: return
	var anchor := Vector2((24 - slide) * factor, size.y - (FRAME + 26) * factor).round()
	if mirrored: anchor.x = size.x - anchor.x
	# Mirror the silhouette and charge direction only. Keep the original
	# portrait orientation, lettering and numerals on either launch side.
	draw_set_transform(anchor, 0, Vector2(-factor if mirrored else factor, factor))
	_panel(0, 8, plate_width, 56, 120, Color(INK, 0.94))
	_panel(0, 8, plate_width, 16, 34, Color(accent, 0.12))
	_panel(0, 8, plate_width, 1.4, 3, accent)
	for x in [5, 13]:
		_panel(plate_width + x, 8, 4, 16, 34, accent)
	var status_color := GOLD if launched else accent
	for i in SEGMENTS:
		_panel(TEXT_X + 4 + i * 14, 104, 11, 4, 9, status_color if i < segments else Color("395267"))
	draw_set_transform(anchor, 0, Vector2.ONE * factor)
	var x := -FRAME if mirrored else 0.0
	draw_rect(Rect2(x, 0, FRAME, FRAME), accent)
	draw_rect(Rect2(x + 2, 2, FRAME - 4, FRAME - 4), INK)
	if portrait:
		var image_size := portrait.get_size()
		image_size *= (FRAME - 10) / maxf(image_size.x, image_size.y)
		var offset := (Vector2.ONE * FRAME - image_size) * 0.5
		draw_texture_rect(portrait, Rect2(Vector2(x, 0) + offset, image_size), false)
	else:
		_label("—", 0, 77, FRAME, 26, accent)
	_label(designation, TEXT_X, 33, plate_width - TEXT_X - 30, 17, accent)
	_label(unit_name, TEXT_X, 69 + title_size * 0.36, plate_width - TEXT_X - 52, title_size, Color.WHITE)
	_label("LAUNCH" if launched else "STANDBY", TEXT_X + 154, 114, 86, 15, status_color)

func _panel(x: float, y: float, width: float, slant: float, height: float, color: Color) -> void:
	var inset := slant if x > 0 else 0.0
	draw_colored_polygon(PackedVector2Array([
		Vector2(x, y), Vector2(x + width, y), Vector2(x + width - slant, y + height),
		Vector2(x - inset, y + height)
	]), color)

func _label(text: String, x: float, baseline: float, width: float, pixels: int, color: Color) -> void:
	var pos := Vector2(-x - width if mirrored else x, baseline)
	var align := HORIZONTAL_ALIGNMENT_RIGHT if mirrored else HORIZONTAL_ALIGNMENT_LEFT
	draw_string(heading, pos, text, align, width, pixels, color)
