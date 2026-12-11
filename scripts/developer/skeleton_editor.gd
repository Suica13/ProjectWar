extends Control
const Document = preload("res://scripts/developer/skeleton_document.gd")
var document = Document.new()
var tree: Tree
var preview: Control
var properties: VBoxContainer
var status: Label
var unit_picker: OptionButton
var variant_picker: OptionButton
var rig_picker: OptionButton
var bone := ""
var layer_index := -1
var rebuilding := false
var unit_ids: Array = []
var rig_paths: Array = []
var confirm: ConfirmationDialog
var pending_action: Callable
var left: VBoxContainer
var right: ScrollContainer
var animation_picker: OptionButton
var animation_ids: Array = []
var timeline: HSlider
var playback_label: Label
var play_button: Button


func _ready() -> void:
 get_tree().auto_accept_quit = false
 var background = ColorRect.new()
 background.color = Color("0b1720")
 background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 background.mouse_filter = Control.MOUSE_FILTER_IGNORE
 add_child(background)
 var margin = MarginContainer.new()
 margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 for edge in ["left", "right", "top", "bottom"]: margin.add_theme_constant_override("margin_" + edge, 12)
 add_child(margin)
 var layout = VBoxContainer.new(); margin.add_child(layout)
 var toolbar = HBoxContainer.new(); layout.add_child(toolbar)
 label(toolbar, "单位骨骼编辑器")
 unit_picker = OptionButton.new(); unit_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 unit_picker.fit_to_longest_item = false; toolbar.add_child(unit_picker)
 unit_picker.item_selected.connect(func(i): guarded(func(): load_unit(unit_ids[i])))
 variant_picker = OptionButton.new(); variant_picker.custom_minimum_size.x = 150
 variant_picker.fit_to_longest_item = false; toolbar.add_child(variant_picker)
 variant_picker.item_selected.connect(func(i): document.variant_index = i; preview.select_animation(""); bone = ""; layer_index = -1; refresh())
 button(toolbar, "从当前单位新建", new_unit_dialog)
 button(toolbar, "保存单位", save_unit)
 var body = HBoxContainer.new(); body.size_flags_vertical = Control.SIZE_EXPAND_FILL
 body.add_theme_constant_override("separation", 12); layout.add_child(body)
 left = VBoxContainer.new(); left.custom_minimum_size.x = 235; body.add_child(left)
 label(left, "骨骼节点 / 绑定贴图")
 tree = Tree.new(); tree.hide_root = true; tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
 left.add_child(tree); tree.item_selected.connect(select_item)
 button(left, "＋ 新增骨骼节点", add_bone_dialog)
 button(left, "删除所选节点 / 贴图", remove_selected)
 var center = VBoxContainer.new(); center.size_flags_horizontal = Control.SIZE_EXPAND_FILL; body.add_child(center)
 var viewbar = HBoxContainer.new(); center.add_child(viewbar)
 button(viewbar, "居中", func(): preview.pan = Vector2.ZERO; preview.zoom = 4; preview.refresh_transform())
 var bones_toggle = CheckBox.new(); bones_toggle.text = "骨骼"; bones_toggle.button_pressed = true; viewbar.add_child(bones_toggle)
 bones_toggle.toggled.connect(func(v): preview.show_bones = v; preview.refresh_transform())
 var hidden_toggle = CheckBox.new(); hidden_toggle.text = "隐藏贴图"; viewbar.add_child(hidden_toggle)
 hidden_toggle.toggled.connect(func(v): preview.show_hidden = v; update_preview())
 preview = preload("res://scripts/developer/skeleton_preview.gd").new()
 preview.size_flags_vertical = Control.SIZE_EXPAND_FILL; preview.custom_minimum_size = Vector2(200, 240)
 center.add_child(preview)
 preview.bone_selected.connect(func(id): bone = id; layer_index = -1; refresh())
 var animation_bar = HBoxContainer.new(); center.add_child(animation_bar)
 animation_picker = OptionButton.new(); animation_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 animation_picker.fit_to_longest_item = false; animation_bar.add_child(animation_picker)
 animation_picker.item_selected.connect(func(i): preview.select_animation(animation_ids[i]))
 play_button = button(animation_bar, "播放", func():
  if preview.duration <= 0: return
  if preview.playback_time >= preview.duration: preview.seek(0)
  preview.playing = not preview.playing; sync_playback())
 button(animation_bar, "停止", func(): preview.playing = false; preview.seek(0))
 var loop_toggle = CheckBox.new(); loop_toggle.text = "循环"; loop_toggle.button_pressed = true; animation_bar.add_child(loop_toggle)
 loop_toggle.toggled.connect(func(v): preview.looping = v)
 var speed = OptionButton.new(); animation_bar.add_child(speed)
 for value in [0.25, 0.5, 1.0, 2.0]: speed.add_item(str(value) + "×")
 speed.select(2); speed.item_selected.connect(func(i): preview.playback_speed = [0.25, 0.5, 1.0, 2.0][i])
 var timebar = HBoxContainer.new(); center.add_child(timebar)
 timeline = HSlider.new(); timeline.step = 0.001; timeline.size_flags_horizontal = Control.SIZE_EXPAND_FILL; timebar.add_child(timeline)
 timeline.value_changed.connect(func(v): preview.seek(v))
 playback_label = label(timebar, "0.00 / 0.00 s")
 preview.playback_changed.connect(sync_playback)
 label(center, "滚轮缩放 · 中键平移 · 点击选择挂点")
 right = ScrollContainer.new(); right.custom_minimum_size.x = 300
 right.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; body.add_child(right)
 properties = VBoxContainer.new(); properties.size_flags_horizontal = Control.SIZE_EXPAND_FILL; right.add_child(properties)
 status = Label.new(); status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS; layout.add_child(status)
 confirm = ConfirmationDialog.new(); add_child(confirm)
 confirm.confirmed.connect(func(): pending_action.call())
 confirm.canceled.connect(sync_pickers)
 refresh_units()
 load_unit("RGM_79" if "RGM_79" in unit_ids else unit_ids[0])

func label(parent: Node, text: String) -> Label:
 var node = Label.new(); node.text = text; parent.add_child(node); return node

func button(parent: Node, text: String, callback: Callable) -> Button:
 var node = Button.new(); node.text = text; parent.add_child(node); node.pressed.connect(callback); return node

func refresh_units() -> void:
 unit_picker.clear(); unit_ids.clear()
 for entry in Catalog.entries:
  unit_ids.append(str(entry.id)); unit_picker.add_item(str(entry.name) + " · " + str(entry.id))

func load_unit(id: String) -> void:
 if id == str(document.raw.get("id", "")): sync_pickers(); return
 refresh_units()
 document.load_unit(Catalog.index[id].file)
 bone = ""; layer_index = -1
 variant_picker.clear()
 for variant in document.raw.variants: variant_picker.add_item(str(variant.get("name", variant.id)))
 sync_pickers(); refresh(); status.text = "修改仅在保存后写入单位配置"

func sync_pickers() -> void:
 var i = unit_ids.find(str(document.raw.get("id", "")))
 if i < 0 and not document.raw.is_empty():
  unit_ids.append(str(document.raw.id))
  unit_picker.add_item(str(document.unit().name) + " · " + str(document.raw.id) + "（新建）")
  i = unit_ids.size() - 1
 if i >= 0: unit_picker.select(i)
 variant_picker.select(document.variant_index)

func guarded(action: Callable) -> void:
 if not document.dirty: action.call(); return
 pending_action = action
 confirm.dialog_text = "当前单位有未保存的修改，放弃修改并继续？"
 confirm.popup_centered()

func _notification(what: int) -> void:
 if what == NOTIFICATION_WM_CLOSE_REQUEST: guarded(func(): get_tree().quit())

func refresh() -> void:
 rebuilding = true
 var unit = document.resolved_unit()
 if not unit.skeleton.has(bone): bone = str(unit.skeleton.keys()[0]) if not unit.skeleton.is_empty() else ""
 tree.clear()
 var root_item = tree.create_item()
 var items: Dictionary = {}
 for id in unit.skeleton:
  var item = bone_item(str(id), unit.skeleton, root_item, items)
  if id == bone and layer_index < 0: item.select(0)
  for i in range(unit.get("layers", []).size()):
   var layer: Dictionary = unit.layers[i]
   if layer.get("bone") != id: continue
   var child = tree.create_item(item)
   child.set_text(0, ("◌ " if layer.get("hidden", false) else "▧ ") + str(layer.name))
   child.set_tooltip_text(0, str(layer.name)); child.set_metadata(0, {"bone": id, "layer": i})
   if i == layer_index: child.select(0)
 tree.scroll_to_item(tree.get_selected())
 rebuilding = false
 build_properties(); update_preview()

func select_item() -> void:
 if rebuilding or tree.get_selected() == null: return
 var selection = tree.get_selected().get_metadata(0)
 bone = selection.bone; layer_index = selection.layer
 build_properties(); update_preview()

func update_preview() -> void:
 preview.display(document.resolved_unit(), bone, document.preview_model())
 animation_ids = [""] + preview.animation_names()
 animation_picker.clear(); animation_picker.add_item("静态装配姿态")
 for id in animation_ids.slice(1): animation_picker.add_item(str(id))
 if not preview.animation in animation_ids: preview.select_animation("")
 animation_picker.select(animation_ids.find(preview.animation))
 sync_playback()

func sync_playback() -> void:
 if timeline == null: return
 timeline.max_value = maxf(preview.duration, 0.001)
 timeline.set_value_no_signal(preview.playback_time)
 timeline.editable = preview.duration > 0
 play_button.disabled = preview.duration <= 0
 play_button.text = "暂停" if preview.playing else "播放"
 playback_label.text = "%.2f / %.2f s" % [preview.playback_time, preview.duration]

func changed() -> void:
 document.dirty = true; status.text = "未保存 · " + str(document.raw.id); update_preview()

func number(parent: Node, title: String, value: float, callback: Callable, minimum := -4096.0, maximum := 4096.0, step := 0.1) -> void:
 var row = HBoxContainer.new(); parent.add_child(row)
 var caption = label(row, title); caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 var spin = SpinBox.new(); spin.min_value = minimum; spin.max_value = maximum; spin.step = step; spin.value = value
 spin.custom_minimum_size.x = 132; row.add_child(spin)
 spin.value_changed.connect(func(v): callback.call(v); changed())

func build_properties() -> void:
 for child in properties.get_children(): properties.remove_child(child); child.queue_free()
 label(properties, "适配骨骼类型")
 rig_picker = OptionButton.new(); rig_picker.fit_to_longest_item = false; properties.add_child(rig_picker)
 rig_paths = Document.Store.files(Document.RIG_ROOT)
 rig_picker.add_item("选择骨骼模板…")
 var current = str(document.unit().skeleton.get("$resource", ""))
 if current.is_empty(): rig_picker.set_item_text(0, "单位内置骨骼")
 for path in rig_paths:
  rig_picker.add_item(path.get_file().get_basename())
  if path == current: rig_picker.select(rig_picker.item_count - 1)
 button(properties, "应用所选骨骼", func():
  if rig_picker.selected <= 0: return
  var message = document.apply_rig(rig_paths[rig_picker.selected - 1])
  if message.is_empty(): changed(); refresh()
  else: status.text = message)
 button(properties, "当前骨骼另存为新类型", save_rig_dialog)
 label(properties, "节点：" + bone)
 if bone.is_empty(): return
 var skeleton = document.bones()
 label(properties, "父节点（坐标相对于父节点）")
 var parents = OptionButton.new(); parents.fit_to_longest_item = false; properties.add_child(parents)
 var parent_ids: Array = [""] + skeleton.keys()
 for id in parent_ids:
  parents.add_item("根节点" if str(id).is_empty() else str(id))
  if id == Document.Rig.parent_name(skeleton[bone]): parents.select(parents.item_count - 1)
 parents.item_selected.connect(func(i):
  var message = document.reparent(bone, str(parent_ids[i]))
  if message.is_empty(): changed(); refresh()
  else: status.text = message; build_properties())
 for field in [["x", "局部 X"], ["y", "局部 Y"], ["endDirOffset", "角度 °"], ["drawDirOffset", "绘制偏转 °"]]:
  var key = str(field[0])
  number(properties, field[1], float(skeleton[bone].get(key, 0)), func(v):
   var value = document.bones(); value[bone][key] = v; document.set_bones(value))
 button(properties, "＋ 绑定贴图", texture_dialog)
 if layer_index < 0: return
 var layer: Dictionary = document.resolved_unit().layers[layer_index]
 var title = label(properties, "贴图：" + str(layer.name)); title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
 var mount = OptionButton.new(); mount.fit_to_longest_item = false; properties.add_child(mount)
 var keys = skeleton.keys()
 for key in keys:
  mount.add_item(str(key))
  if key == bone: mount.select(mount.item_count - 1)
 mount.item_selected.connect(func(i):
  layer.bone = keys[i]; document.set_layer(layer_index, layer); bone = str(keys[i]); changed(); refresh())
 for field in [["order", "绘制顺序", -400, 400, 1], ["scale", "缩放", 0.01, 100, 0.01], ["rotation", "旋转 °", -360, 360, 0.1]]:
  var key = str(field[0])
  number(properties, field[1], float(layer.get(key, 1 if key == "scale" else 0)), func(v): layer[key] = v; document.set_layer(layer_index, layer), field[2], field[3], field[4])
 for axis in ["x", "y"]:
  number(properties, "贴图偏移 " + axis.to_upper(), float(layer.get("offset", {}).get(axis, 0)), func(v):
   if not layer.has("offset"): layer.offset = {}
   layer.offset[axis] = v; document.set_layer(layer_index, layer))
 var hidden = CheckBox.new(); hidden.text = "隐藏该贴图"; hidden.button_pressed = layer.get("hidden", false); properties.add_child(hidden)
 hidden.toggled.connect(func(v): layer.hidden = v; document.set_layer(layer_index, layer); changed(); refresh())

func ask_text(title: String, action: Callable, with_name := false) -> void:
 var dialog = ConfirmationDialog.new(); dialog.title = title; add_child(dialog)
 var body = VBoxContainer.new(); dialog.add_child(body)
 var id = LineEdit.new(); id.placeholder_text = "唯一 ID（英文 / 数字 / 下划线）"; id.custom_minimum_size.x = 400; body.add_child(id)
 var caption = LineEdit.new(); caption.placeholder_text = "显示名称"; caption.visible = with_name; body.add_child(caption)
 dialog.confirmed.connect(func(): action.call(id.text.strip_edges(), caption.text.strip_edges()); dialog.queue_free())
 dialog.canceled.connect(dialog.queue_free)
 dialog.popup_centered(); id.grab_focus()

func add_bone_dialog() -> void:
 ask_text("新增骨骼节点", func(id, _name):
  var message = document.add_bone(id, bone)
  if message.is_empty(): bone = id; layer_index = -1; changed(); refresh()
  else: status.text = message)

func save_rig_dialog() -> void:
 ask_text("保存新的骨骼类型", func(id, _name):
  var message = document.save_rig(id)
  if message.is_empty(): changed(); refresh(); status.text = "骨骼类型已保存；保存单位后生效"
  else: status.text = message)

func new_unit_dialog() -> void:
 ask_text("以当前单位为基础新建（保留属性与武器）", func(id, caption):
  if Catalog.index.has(id): status.text = "单位 ID 已存在"; return
  guarded(func():
   var message = document.clone_unit(id, caption)
   if message.is_empty(): changed(); sync_pickers(); refresh(); status.text = "新单位：" + id + " · 选择骨骼后保存"
   else: status.text = message), true)

func texture_dialog() -> void:
 var dialog = FileDialog.new(); dialog.title = "选择要绑定的项目贴图"
 dialog.access = FileDialog.ACCESS_RESOURCES; dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
 dialog.filters = PackedStringArray(["*.png, *.webp, *.svg, *.jpg; 贴图"])
 dialog.current_dir = "res://assets/units"
 add_child(dialog)
 dialog.file_selected.connect(func(path):
  var message = document.bind_texture(bone, path)
  if message.is_empty(): layer_index = document.unit().layers.size() - 1; changed(); refresh()
  else: status.text = message
  dialog.queue_free())
 dialog.canceled.connect(dialog.queue_free); dialog.popup_centered_ratio(0.75)

func remove_selected() -> void:
 if layer_index >= 0:
  document.remove_layer(layer_index); layer_index = -1; changed(); refresh()
 else:
  var message = document.remove_bone(bone)
  if message.is_empty(): changed(); refresh()
  else: status.text = message

func save_unit() -> void:
 var message = document.save_unit()
 if not message.is_empty(): status.text = message; return
 Catalog.reload_authored(); refresh_units(); sync_pickers()
 status.text = "已保存：data/authored/units/" + str(document.raw.id) + ".json"

func bone_item(id: String, skeleton: Dictionary, root_item: TreeItem, items: Dictionary) -> TreeItem:
 if items.has(id): return items[id]
 var parent = Document.Rig.parent_name(skeleton[id])
 var above = bone_item(parent, skeleton, root_item, items) if skeleton.has(parent) else root_item
 var item = tree.create_item(above)
 item.set_text(0, id)
 item.set_metadata(0, {"bone": id, "layer": -1})
 items[id] = item
 return item
