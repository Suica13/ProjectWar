extends RefCounted
const Preview = preload("res://scripts/ui/unit_preview.gd")
const Registry = preload("res://scripts/ui/menu_page_registry.gd")
var retained: Dictionary = {}
var active_page := ""
var active_nodes: Array = []
var signatures: Dictionary = {}
var formation_snapshot := ""
var menu
var custom_slot := 0
var inspected_unit := "RGM_79"
func _init(host): menu = host
func label(text: String, font_size: int = 16) -> Label:
	var node: Label = menu._label(text, font_size)
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return node
func button(text: String, action: Callable) -> Button:
	return menu._button(text, action)
func card(parent: Control, title: String) -> VBoxContainer:
	var panel := PanelContainer.new(); parent.add_child(panel)
	var column := VBoxContainer.new(); panel.add_child(column)
	column.add_child(label(title, 20)); return column
func select(parent: Control, title: String, choices: Array, selected: int, changed: Callable) -> OptionButton:
	parent.add_child(label(title, 14))
	var option := OptionButton.new(); option.custom_minimum_size.y = 40
	for choice in choices: option.add_item(str(choice))
	option.select(maxi(0, selected)); option.item_selected.connect(changed); parent.add_child(option)
	return option
func scroll(parent: Control) -> VBoxContainer:
	var container := ScrollContainer.new(); container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(container)
	var column := VBoxContainer.new(); column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.add_child(column); return column
func preview(parent: Control, config: Dictionary = {}) -> void:
	var view = Preview.new(); view.config = config if not config.is_empty() else Session.default_config()
	view.custom_minimum_size = Vector2(200, 180); view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(view)
func show_page(id: String) -> void:
	var parent: Control = menu.page_content
	if active_page in Registry.RETAINED and not active_nodes.is_empty():
		retained[active_page] = active_nodes.duplicate()
		if active_page != "weapons": signatures[active_page] = _signature(active_page)
		if active_page == "customize":
			var slot: int = active_nodes[0].slot
			signatures[active_page] = str(slot) + JSON.stringify(Session.formation[slot])
		for child in active_nodes:
			child.hide(); child.process_mode = Node.PROCESS_MODE_DISABLED
	else:
		for child in active_nodes:
			parent.remove_child(child); child.queue_free()
	active_nodes = []
	active_page = id
	menu.content_hint.hide()
	if retained.has(id) and signatures.get(id, "") != _signature(id):
		for child in retained[id]: parent.remove_child(child); child.queue_free()
		retained.erase(id)
	if retained.has(id):
		active_nodes = retained[id]; retained.erase(id)
		for index in range(active_nodes.size()):
			var child = active_nodes[index]
			child.show(); child.process_mode = Node.PROCESS_MODE_INHERIT
			parent.move_child(child, index)
		if id == "formation" and formation_snapshot != JSON.stringify(Session.formation): _refresh_formation(active_nodes[0])
		return
	var previous := parent.get_children()
	match id:
		"lobby": lobby(parent)
		"create_battle", "server_browser", "room_browser", "multiplayer_room": online_page(parent,id)
		"room": room(parent)
		"formation": formation(parent)
		"customize": customize(parent)
		"catalog": catalog(parent)
		"weapons": weapon_catalog(parent)
		"settings": menu.open_settings()
		"facilities": facilities(parent)
		"warehouse": inventory(parent)
		"dorm": dorm(parent)
	signatures[id] = _signature(id)
	for child in parent.get_children():
		if child not in previous: active_nodes.append(child)
	for index in range(active_nodes.size()): parent.move_child(active_nodes[index], index)

func _signature(id: String) -> String:
	if id == "customize": return str(custom_slot) + JSON.stringify(Session.formation[custom_slot])
	if id == "weapons": return inspected_unit
	if id == "dorm": return Session.pilot_name
	return ""

func lobby(parent: Control) -> void:
	var root := Registry.create("lobby"); parent.add_child(root); parent = root
	var spacer := Control.new(); spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL; parent.add_child(spacer)
	var column := card(parent, "")
	var start := button("开始战斗", func():
		menu.show_page("create_battle"))
	start.custom_minimum_size = Vector2(390, 72); start.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	start.add_theme_font_size_override("font_size", 28); column.add_child(start)
	var bottom := Control.new(); bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL; parent.add_child(bottom)
	var training := button("训练场", func():
		LobbyClient.disconnect_server(); Session.create_room(); Session.room.team_size = 1; Session.room.enemies = 5; Session.room.ready = true
		menu.start_battle())
	training.size_flags_horizontal = Control.SIZE_SHRINK_END; training.custom_minimum_size.x = 180; parent.add_child(training)

func online_page(parent:Control,id:String) -> void:
	if id=="multiplayer_room":
		var shared=Registry.create("room")
		shared.online_mode=true
		shared.navigate.connect(func(target):menu.call_deferred("show_page",target))
		shared.formation_requested.connect(func():menu.show_section("base");menu.show_page("formation"))
		shared.leave_requested.connect(LobbyClient.leave_room)
		parent.add_child(shared)
		return
	var panel=Registry.create(id)
	panel.navigate.connect(func(target):menu.call_deferred("show_page",target))
	parent.add_child(panel)

func room(parent: Control) -> void:
	if LobbyClient.state=="connected":
		online_page(parent,"multiplayer_room" if not LobbyClient.room.is_empty() else "room_browser");return
	var panel = Registry.create("room"); parent.add_child(panel)
	panel.start_requested.connect(menu.start_battle)
	panel.formation_requested.connect(func(): menu.show_section("base"); menu.show_page("formation"))
	panel.leave_requested.connect(func(): Session.room = {}; menu.show_page("lobby"))

func formation(parent: Control) -> void:
	var panel = Registry.create("formation"); parent.add_child(panel)
	panel.get_node("Header/Switch").pressed.connect(func(): _formation_dialog(panel))
	for index in range(4):
		var column = panel.get_node("Body/Cards/Slot%d/Column" % index)
		var slot_panel = column.get_parent()
		var widgets = preload("res://scripts/ui/menu_widgets.gd")
		var style = widgets.style("142b36", "527687"); style.set_content_margin_all(8)
		slot_panel.add_theme_stylebox_override("panel", style)
		column.add_theme_constant_override("separation", 7)
		column.get_node("Heading/Remove").add_theme_stylebox_override("normal", widgets.style("512d37", "b8626b"))
		column.get_node("Stats/Cost").add_theme_color_override("font_color", Color("ffe09a"))
		column.get_node("Stats/Cost").add_theme_stylebox_override("normal", widgets.style("10232c", "819ba7"))
		slot_panel.set_script(preload("res://scripts/ui/formation_drop.gd"))
		slot_panel.unit_dropped.connect(func(id):
			Session.formation[index] = Session.default_config(id).duplicate(true); custom_slot = index; _save(); _refresh_formation(panel))
		column.get_node("Actions/Select").disabled = true
		column.get_node("Actions/Select").tooltip_text = "驾驶员配属尚未开放"
		column.get_node("Actions/Customize").pressed.connect(func(): custom_slot = index; menu.show_page("customize"))
		column.get_node("Heading/Remove").pressed.connect(func(): Session.formation[index].enabled = false; _save(); _refresh_formation(panel))
	var browser = panel.get_node("Body/UnitBrowser")
	browser.formation_mode = true
	for row in browser.get_node("Scroll/Rows").get_children(): row.get_node("Row/Actions/Assign").hide()
	browser.get_node("Search").tooltip_text = "拖动单位头像到左侧槽位；允许同名单位分别整备"
	panel.get_node("Body/UnitBrowser").customize_requested.connect(func(id):
		for index in range(4):
			if Session.formation[index].unit == id: custom_slot = index; menu.show_page("customize"); return)
	_refresh_formation(panel)

func _refresh_formation(panel: Control) -> void:
	formation_snapshot = JSON.stringify(Session.formation)
	var total := 0
	for index in range(4):
		var config: Dictionary = Session.formation[index]
		var column = panel.get_node("Body/Cards/Slot%d/Column" % index)
		var data: Dictionary = Session.model(config)
		var cost: int = Session.loadout_cost(config)
		if config.enabled: total += cost
		column.get_node("Heading/Name").text = (data.unit.name if config.enabled else "未配属")
		column.get_node("Preview").configure(config)
		column.get_node("Preview").modulate.a = 1.0
		column.get_node("Stats/Cost").text = "⬡ %d  ◷ %d秒" % [cost, cost / 5]
		var names: Array = []
		for raw in data.main_slots: names.append(str(data.weapons[int(raw)].name))
		column.get_node("Stats/Equipment").text = " / ".join(names)
		column.get_node("Actions/Customize").disabled = not config.enabled
		if not config.enabled: column.get_node("Stats/Cost").text = ""; column.get_node("Stats/Equipment").text = "请选择单位配属到此槽位"
		column.get_node("Heading/Role").role = data.unit.get("combatRole", "general")
		column.get_node("Heading/Role").tooltip_text = {"general":"泛用", "raid":"突击", "support":"支援"}.get(data.unit.get("combatRole", "general"), "一般")
	panel.get_node("Header/Summary").text = "编组总费用  %d" % total

func customize(parent: Control) -> void:
	var panel = Registry.create("customize")
	panel.slot = custom_slot; parent.add_child(panel)
	panel.back_requested.connect(func(): menu.show_page("formation"))

func catalog(parent: Control) -> void:
	var browser = Registry.create("catalog"); parent.add_child(browser)
	browser.unit_selected.connect(func(id): inspected_unit = id; unit_detail(parent, id))
	browser.customize_requested.connect(func(id): Session.formation[custom_slot] = Session.default_config(id); _save(); menu.show_section("base"); menu.show_page("customize"))
func unit_detail(parent: Control, id: String) -> void:
	active_page = "unit_detail" # Detail replaces the browser; never retain it as catalog.
	for child in active_nodes: parent.remove_child(child); child.queue_free()
	var previous := parent.get_children()
	var column := scroll(parent); var config: Dictionary = Session.default_config(id); var data: Dictionary = Session.model(config)
	column.add_child(label(data.unit.name + "  " + id, 24)); preview(column, config)
	column.add_child(label(str(data.unit.get("description", ""))))
	column.add_child(label("HP %d · COST %d" % [data.unit.stats.hp, data.cost]))
	column.add_child(label(" / ".join(data.unit.get("unitTags", []))))
	column.add_child(button("返回单位列表", func(): show_page("catalog")))
	active_nodes = parent.get_children().filter(func(child): return child not in previous)
	for index in range(active_nodes.size()): parent.move_child(active_nodes[index], index)
func weapon_catalog(parent: Control) -> void:
	var root := Registry.create("weapons"); parent.add_child(root); parent = root
	var column := scroll(parent)
	select(column, "单位", Catalog.entries.map(func(item): return item.name), Catalog.entries.find(Catalog.index[inspected_unit]), func(index): inspected_unit = Catalog.entries[index].id; show_page("weapons"))
	var data: Dictionary = Session.model(Session.default_config(inspected_unit))
	for w in data.weapons:
		if w.get("disabled", false) or w.id == "none": continue
		var group := card(column, w.name)
		group.add_child(label("伤害 %d · 射程 %.0f · 弹匣 %d · 换弹 %.1fs\n间隔 %.2fs · 副作用/属性 %s" % [w.get("damage", 0), w.get("tuning", {}).get("range", 0), w.get("tuning", {}).get("magazine", 0), w.get("tuning", {}).get("reload", 0), w.get("tuning", {}).get("interval", 0), str(w.get("damageComponents", {}))], 14))
func facilities(parent: Control) -> void:
	parent.add_child(Registry.create("facilities"))
func inventory(parent: Control) -> void:
	var root := Registry.create("warehouse"); parent.add_child(root); parent = root
	var tabs := TabContainer.new(); tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL; parent.add_child(tabs)
	for title in ["零件", "道具", "材料"]:
		var panel := VBoxContainer.new(); panel.name = title; tabs.add_child(panel)
		panel.add_child(label("种类 0 · 持有 0")); panel.add_child(label("库存为空"))
func dorm(parent: Control) -> void:
	var root := Registry.create("dorm"); parent.add_child(root); parent = root
	var column := card(parent, "宿舍 · 驾驶员")
	column.add_child(label(Session.pilot_name, 22)); column.add_child(label("出击编组中的驾驶员由本机玩家控制。"))
	column.add_child(button("出击编组", func(): menu.show_page("formation")))
func _save() -> void:
	Session.save_profile()
	if not Session.room.is_empty(): Session.room.ready = false

func _formation_dialog(panel: Control) -> void:
	Session.remember_formation()
	var dialog := AcceptDialog.new(); dialog.title = "切换编组"; dialog.min_size = Vector2i(500, 300)
	var column := VBoxContainer.new(); dialog.add_child(column)
	for preset in Session.formation_presets:
		var row := HBoxContainer.new(); column.add_child(row)
		var name := LineEdit.new(); name.text = preset.name; name.max_length = 40; name.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(name)
		name.text_changed.connect(func(value): preset.name = value; Session.save_profile())
		var choose := button("当前编组" if preset.id == Session.active_formation else "切换", func(): Session.select_formation(preset.id); custom_slot = 0; _refresh_formation(panel); dialog.queue_free())
		choose.disabled = preset.id == Session.active_formation; row.add_child(choose)
		var remove := button("删除", func():
			var confirm := ConfirmationDialog.new(); confirm.dialog_text = "删除编组「%s」？" % preset.name; confirm.title = "删除编组"
			confirm.confirmed.connect(func():
				if preset.id == Session.active_formation:
					var next = Session.formation_presets.filter(func(item): return item.id != preset.id)[0]; Session.select_formation(next.id)
				Session.formation_presets.erase(preset); Session.save_profile(); _refresh_formation(panel); dialog.queue_free(); confirm.queue_free())
			panel.add_child(confirm); confirm.canceled.connect(confirm.queue_free); confirm.popup_centered())
		remove.disabled = Session.formation_presets.size() <= 1; row.add_child(remove)
	var create := HBoxContainer.new(); column.add_child(create)
	var title := LineEdit.new(); title.placeholder_text = "新编组名称"; title.max_length = 40; title.size_flags_horizontal = Control.SIZE_EXPAND_FILL; create.add_child(title)
	create.add_child(button("新建", func():
		if title.text.strip_edges().is_empty(): return
		Session.add_formation(title.text); custom_slot = 0; _refresh_formation(panel); dialog.queue_free()))
	panel.add_child(dialog); dialog.close_requested.connect(dialog.queue_free); dialog.confirmed.connect(dialog.queue_free); dialog.popup_centered()
