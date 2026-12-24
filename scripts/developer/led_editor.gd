extends ConfirmationDialog
## Shared source masks are independent of the unit document and its paint.
const Store = preload("res://scripts/rendering/led_masks.gd")
const Detector = preload("res://scripts/developer/led_detector.gd")
const Paints = preload("res://scripts/network/unit_paints.gd")
const Led = preload("res://scripts/rendering/sensor_led.gd")

var paths: Array = []
var pending := {}
var selected := ""
var indices: Array = []
var source: Image
var art: Texture2D
var zoom := 8
var files := ItemList.new()
var canvas := Control.new()
var scroll := ScrollContainer.new()
var info := Label.new()
var status := Label.new()
var preview := CheckButton.new()
var glow := TextureRect.new()
var output := Store.MANUAL

func _button(row: Container, caption: String, callback: Callable) -> void:
	var b := Button.new()
	b.text = caption
	b.pressed.connect(callback)
	row.add_child(b)

func setup(session) -> void:
	title = "发光件 · " + str(session.variant().unit.name)
	theme = preload("res://assets/ui/themes/project_war.tres")
	dialog_hide_on_ok = false
	get_ok_button().text = "保存灯点"
	get_cancel_button().text = "取消"
	confirmed.connect(_save)
	canceled.connect(queue_free)
	var body := VBoxContainer.new()
	add_child(body)
	var note := Label.new()
	note.text = "左键添加或移除灯点，右键擦除。修改按贴图共享，使用同图的机体和套件都会生效。"
	body.add_child(note)
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(row)
	var sidebar := VBoxContainer.new()
	sidebar.custom_minimum_size.x = 270
	row.add_child(sidebar)
	var search := LineEdit.new()
	search.placeholder_text = "搜索部件或武器贴图"
	search.text_changed.connect(_filter)
	sidebar.add_child(search)
	files.size_flags_vertical = Control.SIZE_EXPAND_FILL
	files.item_selected.connect(func(i): select_path(files.get_item_metadata(i)))
	sidebar.add_child(files)
	var panel := VBoxContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(panel)
	info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	panel.add_child(info)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(scroll)
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	canvas.draw.connect(_draw_canvas)
	canvas.gui_input.connect(_input_pixel)
	canvas.resized.connect(_layout_glow)
	scroll.add_child(canvas)
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/sensor_led.gdshader")
	material.set_shader_parameter("gain",0.85)
	glow.material = material
	canvas.add_child(glow)
	var controls := HBoxContainer.new()
	panel.add_child(controls)
	_button(controls,"自动识别",func(): _change(Detector.detect(selected,source)))
	_button(controls,"清空",func(): _change([]))
	_button(controls,"还原",_restore)
	_button(controls,"−",func(): _zoom(zoom-1))
	_button(controls,"＋",func(): _zoom(zoom+1))
	preview.text = "预览柔光"
	preview.toggled.connect(func(_v): _refresh())
	controls.add_child(preview)
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	body.add_child(status)
	var assets := Paints.unit_art(session.current_unit)
	var materials: Dictionary = session.preview_model().unit.materials
	for path in materials.textures.values():
		if path == materials.get("icon",""): continue
		if str(path).begins_with("res://assets/") and ResourceLoader.exists(path,"Texture2D"): assets[path] = {}
	Store.prepare()
	for path in assets:
		if Detector.eligible(path): paths.append(path)
	paths.sort()
	# Put textures with lamps first, including optional weapons from other kits.
	paths = paths.filter(_has_lights) + paths.filter(func(path): return not _has_lights(path))
	_filter("")
	if not paths.is_empty():
		files.select(0)
		select_path(paths[0])
	else:
		status.text = "没有可编辑的贴图。眼部和面罩由开闭差分自动处理。"
		get_ok_button().disabled = true

func _has_lights(path: String) -> bool:
	if pending.has(path): return not pending[path][2].is_empty()
	var entry = Store.entries.get(path,[])
	return entry.size() == 3 and not entry[2].is_empty()

func _caption(path: String) -> String:
	return ("* " if pending.has(path) else "") + ("● " if _has_lights(path) else "   ") + path.get_file().get_basename()

func _filter(query: String) -> void:
	files.clear()
	for path in paths:
		if not query.is_empty() and path.get_file().findn(query) < 0: continue
		var i := files.add_item(_caption(path))
		files.set_item_metadata(i,path)
		files.set_item_tooltip(i,path)
		if path == selected: files.select(i)

func select_path(path: String) -> void:
	selected = path
	source = Paints.original(path)
	if source == null:
		status.text = "无法读取 " + path
		canvas.hide()
		return
	canvas.show()
	art = ImageTexture.create_from_image(source)
	var saved := Store.points(path,source.get_size())
	indices = pending[path][2].duplicate() if pending.has(path) else saved.duplicate()
	_zoom(clampi(mini(460/source.get_width(),390/source.get_height()),1,20))
	scroll.scroll_horizontal = 0
	scroll.scroll_vertical = 0
	_refresh()

func _origin() -> Vector2:
	return ((canvas.size-art.get_size()*zoom)*0.5).floor()

func _zoom(value: int) -> void:
	if source == null: return
	zoom = clampi(value,1,40)
	canvas.custom_minimum_size = art.get_size()*zoom
	_layout_glow()
	canvas.queue_redraw()

func _layout_glow() -> void:
	if art == null or glow.texture == null: return
	glow.position = _origin()-Vector2.ONE*Led.PAD*zoom
	glow.size = glow.texture.get_size()*zoom

func _draw_canvas() -> void:
	if source == null: return
	canvas.draw_rect(Rect2(Vector2.ZERO,canvas.size),Color("0c202c"))
	var origin := _origin()
	canvas.draw_texture_rect(art,Rect2(origin,art.get_size()*zoom),false,Color("8994af") if preview.button_pressed else Color.WHITE)
	if preview.button_pressed: return
	for n in indices:
		var cell := Vector2(int(n)%source.get_width(),int(n)/source.get_width())
		var rect := Rect2(origin+cell*zoom,Vector2.ONE*zoom)
		canvas.draw_rect(rect,Color("071721"),false,3)
		canvas.draw_rect(rect,Color("fff16d"),false,1.5)

func _input_pixel(event: InputEvent) -> void:
	if source == null or not event is InputEventMouseButton or not event.pressed: return
	if event.button_index not in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]: return
	var cell := Vector2i(((event.position-_origin())/zoom).floor())
	if not Rect2i(Vector2i.ZERO,source.get_size()).has_point(cell): return
	if source.get_pixelv(cell).a < 0.95:
		status.text = "透明像素和原图半透明光晕不可选。"
		return
	var n := cell.y*source.get_width()+cell.x
	var next := indices.duplicate()
	if n in next: next.erase(n)
	elif event.button_index == MOUSE_BUTTON_LEFT: next.append(n)
	else: return
	next.sort()
	_change(next)

func _restore() -> void:
	if source != null: _change(Store.points(selected,source.get_size()).duplicate())

func _change(next: Array) -> void:
	if source == null: return
	indices = next
	if indices == Store.points(selected,source.get_size()): pending.erase(selected)
	else: pending[selected] = [source.get_width(),source.get_height(),indices]
	for i in files.item_count:
		if files.get_item_metadata(i) == selected: files.set_item_text(i,_caption(selected))
	_refresh()

func _refresh() -> void:
	if source == null: return
	info.text = "%s    %d × %d    灯点 %d" % [selected.get_file(),source.get_width(),source.get_height(),indices.size()]
	status.text = "● 已有灯点     * 未保存 %d 张     眼部和面罩仍按原有规则独立处理" % pending.size()
	get_ok_button().disabled = pending.is_empty()
	glow.visible = preview.button_pressed and not indices.is_empty()
	if glow.visible:
		glow.texture = Led._bake(selected,"",null,indices)
		_layout_glow()
	canvas.queue_redraw()

func _save() -> void:
	if pending.is_empty(): return
	var data = Store.read(output)
	if not data is Dictionary:
		status.text = "已有遮罩文件无法读取，已保留原文件。"
		return
	data.merge(pending,true)
	var err := Store.write(output,data)
	if err != OK:
		status.text = "未能保存灯点 · "+error_string(err)
		return
	Led.masks.clear()
	queue_free()
