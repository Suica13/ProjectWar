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
var custom_hangar := 0
var inspected_unit := "RGM_79"
func _init(host): menu = host
func label(text: String, font_size: int = 16) -> Label:
	var node: Label = menu._label(text, font_size)
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return node
func button(text: String, action: Callable) -> Button:
	return menu._button(text, action)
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
		signatures[active_page] = _signature(active_page)
		if active_page == "customize":
			var editor = active_nodes[0]
			signatures[active_page] = str(editor.slot) + ":" + str(editor.hangar_index) + JSON.stringify(Session.hangar_units[editor.hangar_index] if editor.hangar_index >= 0 and editor.hangar_index < Session.hangar_units.size() else Session.formation[editor.slot])
		for child in active_nodes:
			child.hide(); child.process_mode = Node.PROCESS_MODE_DISABLED
	else:
		for child in active_nodes:
			parent.remove_child(child); child.queue_free()
	active_nodes = []
	active_page = id
	menu.content_hint.hide()
	if id == "customize" and retained.has(id) and signatures.get(id,"") != _signature(id):
		var editor = retained[id][0]
		editor.slot = custom_slot
		editor.hangar_index = custom_hangar
		editor.chosen = 0
		editor.refresh()
		signatures[id] = _signature(id)
	if retained.has(id) and signatures.get(id, "") != _signature(id):
		for child in retained[id]: parent.remove_child(child); child.queue_free()
		retained.erase(id)
	if retained.has(id):
		active_nodes = retained[id]; retained.erase(id)
		for index in range(active_nodes.size()):
			var child = active_nodes[index]
			child.show(); child.process_mode = Node.PROCESS_MODE_INHERIT
			parent.move_child(child, index)
		if id == "formation": _refresh_formation(active_nodes[0])
		if id == "lobby": _refresh_squad(active_nodes[0])
		if id == "warehouse": active_nodes[0].refresh()
		if id == "dorm": active_nodes[0].get_node("Panel/Column/Avatar").texture = preload("res://scripts/ui/avatar_picker.gd").portrait()
		if id == "hangar": active_nodes[0].refresh()
		if id == "customize": active_nodes[0].resume_roster()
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
		"development":
			var development = Registry.create("development")
			development.developed.connect(menu._refresh_balances)
			parent.add_child(development)
		"facilities": facilities(parent)
		"warehouse": inventory(parent)
		"tasks", "procurement": contact_page(parent,id)
		"dorm": dorm(parent)
	signatures[id] = _signature(id)
	for child in parent.get_children():
		if child not in previous: active_nodes.append(child)
	for index in range(active_nodes.size()): parent.move_child(active_nodes[index], index)

func _signature(id: String) -> String:
	if id == "customize": return str(custom_slot) + ":" + str(custom_hangar) + JSON.stringify(Session.hangar_units[custom_hangar] if custom_hangar >= 0 and custom_hangar < Session.hangar_units.size() else Session.formation[custom_slot])
	if id == "development": return str(hash([Session.technology,Session.hangar_units]))
	if id == "weapons": return inspected_unit
	if id == "dorm": return Session.pilot_name + ":" + Session.pilot_avatar
	return ""

func lobby(parent: Control) -> void:
	var page := Registry.create("lobby"); parent.add_child(page)
	_refresh_squad(page)
	page.get_node("Brief/Formation/Column/Change").pressed.connect(func(): menu.show_section("base"); menu.show_page("formation"))
	page.get_node("StartPanel/Start").pressed.connect(func(): menu.show_page("create_battle"))
	page.get_node("Training").pressed.connect(func():
		preload("res://scripts/training/training_session.gd").prepare()
		menu.start_battle())

func _refresh_squad(page: Control) -> void:
	var panel := page.get_node("Brief/Formation/Column")
	var total := 0
	for row in panel.get_node("Units").get_children():
		var index: int = row.get_index()
		var config: Dictionary = Session.formation[index] if index < Session.formation.size() else {}
		var enabled := bool(config.get("enabled", false))
		var cost: int = Session.loadout_cost(config) if enabled else 0
		total += cost
		row.get_node("Content/Number").text = "%02d" % (index + 1)
		row.get_node("Content/Unit").text = str(Session.model(config).unit.name) if enabled else "未配属"
		row.get_node("Content/Cost").text = str(cost) if enabled else "—"
		var path := str(Catalog.index.get(config.get("unit", ""), {}).get("icon", ""))
		row.get_node("Content/Portrait").texture = preload("res://scripts/rendering/unit_texture_atlas.gd").texture(path) if enabled and not path.is_empty() else null
		row.modulate.a = 1.0 if enabled else 0.5
	panel.get_node("Header/Cost").text = "COST   %d" % total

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
	if id=="room_browser": panel.formation_requested.connect(func():menu.show_section("base");menu.show_page("formation"))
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
	var back := button("返回房间列表",func():menu.show_section("lobby");menu.show_page("room_browser"))
	back.name = "RoomList"
	panel.get_node("Header").add_child(back)
	panel.get_node("Header/Switch").pressed.connect(func(): _formation_dialog(panel))
	for index in range(4):
		var card = preload("res://scripts/ui/unit_roster_card.gd").new(); card.name = "Slot%d" % index
		panel.get_node("Body/Cards").add_child(card)
		card.kit_requested.connect(func(): _choose_formation_kit(panel, index))
		card.customize_requested.connect(func(): custom_hangar = -1; custom_slot = index; menu.show_page("customize"))
		card.replace_requested.connect(func(): _pick_hangar(panel, index))
	_refresh_formation(panel)

func _pick_hangar(panel: Control, slot: int) -> void:
	var dialog: ConfirmationDialog = panel.get_node_or_null("HangarDialog")
	if dialog == null:
		dialog = _hangar_dialog(panel)
	elif dialog.visible:
		return
	else:
		dialog.get_node("InventoryPicker").reopen()
	dialog.set_meta("slot",slot)
	dialog.get_node("InventoryPicker").remove_button.disabled = not Session.formation[slot].get("enabled",false)
	var overlay := CanvasLayer.new()
	overlay.name = "FormationPickerBackdrop"
	overlay.layer = 90
	panel.add_child(overlay)
	var shade := ColorRect.new()
	shade.color = Color(0,0,0,0.62)
	overlay.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dialog.popup_centered(Vector2i(menu.get_viewport_rect().size * Vector2(0.94,0.85)))

func _hangar_dialog(panel: Control) -> ConfirmationDialog:
	var dialog := ConfirmationDialog.new()
	dialog.name = "HangarDialog"
	dialog.title = "更换编组单位"
	dialog.borderless = true
	panel.add_child(dialog)
	var skin: Theme = preload("res://assets/ui/themes/project_war.tres").duplicate()
	skin.set_stylebox("panel","AcceptDialog",preload("res://scripts/ui/menu_widgets.gd").frame("SettingsPanel"))
	dialog.theme = skin
	var picker = preload("res://scripts/ui/inventory_picker.gd").new()
	picker.name = "InventoryPicker"
	dialog.add_child(picker)
	dialog.get_ok_button().disabled = true
	dialog.get_ok_button().hide()
	dialog.get_cancel_button().hide()
	picker.selection_changed.connect(func(index): dialog.get_ok_button().disabled = index < 0)
	picker.confirm_requested.connect(func(): dialog.confirmed.emit())
	picker.cancel_requested.connect(func(): dialog.canceled.emit())
	picker.remove_requested.connect(func(): dialog.custom_action.emit("remove"))
	dialog.visibility_changed.connect(func():
		var overlay = panel.get_node_or_null("FormationPickerBackdrop")
		if not dialog.visible and overlay: overlay.queue_free())
	dialog.confirmed.connect(func():
		if picker.selected < 0 or picker.selected >= Session.hangar_units.size(): return
		var slot: int = dialog.get_meta("slot")
		GameAudio.cue("squad")
		Session.formation[slot] = Session.hangar_units[picker.selected].duplicate(true)
		Session.formation[slot].enabled = true
		Session.formation[slot].hangar_index = picker.selected
		_save()
		_refresh_formation(panel)
		dialog.hide())
	dialog.custom_action.connect(func(action):
		if action != "remove": return
		Session.formation[dialog.get_meta("slot")].enabled = false
		_save()
		_refresh_formation(panel)
		dialog.hide())
	dialog.canceled.connect(dialog.hide)
	return dialog

func _choose_formation_kit(panel:Control,index:int)->void:
	var config:Dictionary=Session.formation[index]
	if not config.enabled:return
	var variants:Array=Catalog.definition(str(config.unit)).data.variants.duplicate()
	variants.sort_custom(func(a,b): return str(a.id) == Session.default_kit_id(str(config.unit)) and str(b.id) != Session.default_kit_id(str(config.unit)))
	var popup=PopupMenu.new();panel.add_child(popup)
	for i in range(variants.size()):
		var kit:Dictionary=variants[i]
		popup.add_radio_check_item(str(kit.get("name",kit.id))+"  · COST "+str(int(kit.unit.stats.cost)+int(kit.get("cost",0))),i)
		popup.set_item_checked(i,str(kit.id)==str(Session.model(config).kit))
		popup.set_item_disabled(i,Session.mastery_level(str(config.unit)) < 2 and str(kit.id) != Session.default_kit_id(str(config.unit)))
	popup.id_pressed.connect(func(i):
		if popup.is_item_disabled(i): return
		GameAudio.cue("kit")
		config.kit=str(variants[i].id)
		for key in ["main_slots","secondary_slots","shield_id","shield","ai_preset"]:config.erase(key)
		_save();_refresh_formation(panel))
	popup.popup_hide.connect(popup.queue_free)
	var anchor=panel.get_node("Body/Cards/Slot%d"%index).kit
	popup.position=Vector2i(anchor.get_screen_position()+Vector2(0,anchor.size.y));popup.popup()

func _refresh_formation(panel: Control) -> void:
	panel.get_node("Header/RoomList").visible = LobbyClient.state == "connected" and LobbyClient.room.is_empty()
	formation_snapshot = JSON.stringify(Session.formation)
	var legality: Dictionary = Session.formation_eligibility(Session.formation, Session.room, int(Session.room.get("player_team", 0)))
	var total := 0
	for index in range(4):
		var config: Dictionary = Session.formation[index]
		var card = panel.get_node("Body/Cards/Slot%d" % index)
		card.configure(config)
		if config.enabled: total += Session.loadout_cost(config)
		var entry: Dictionary = legality.entries[index]
		var reasons: Array[String] = []
		if config.enabled:
			for reason in entry.reasons: reasons.append(Session.formation_reason_text(reason, entry))
		card.set_reasons(reasons)
	panel.get_node("Header/Summary").text = "编组总费用 %d" % total
	panel.get_node("Header/Summary").modulate = Color("ff8e99") if legality.over_budget else Color.WHITE

func customize(parent: Control) -> void:
	var panel = Registry.create("customize")
	panel.slot = custom_slot; panel.hangar_index = custom_hangar
	panel.roster_selection_changed.connect(func(index): custom_hangar = index)
	parent.add_child(panel)
	var return_page := "formation"
	panel.back_requested.connect(func(): menu.show_page(return_page))

func catalog(parent: Control) -> void:
	var browser = Registry.create("catalog"); parent.add_child(browser)
	browser.unit_selected.connect(func(id): inspected_unit = id; unit_detail(parent, id))
func unit_detail(parent: Control, id: String, return_page := "catalog") -> void:
	active_page = "unit_detail" # Detail replaces the browser; never retain it as catalog.
	for child in active_nodes: parent.remove_child(child); child.queue_free()
	var previous := parent.get_children()
	var panel = Registry.create("customize"); panel.read_only_config = Session.default_config(id).duplicate(true); parent.add_child(panel)
	panel.back_requested.connect(func(): menu.show_page(return_page))
	active_nodes = parent.get_children().filter(func(child): return child not in previous)
	for index in range(active_nodes.size()): parent.move_child(active_nodes[index], index)
func weapon_catalog(parent: Control) -> void:
	var root := Registry.create("weapons"); parent.add_child(root)
	var selector: OptionButton = root.get_node("Picker/Unit")
	for item in Catalog.entries: selector.add_item(item.name)
	selector.select(Catalog.entries.find(Catalog.index[inspected_unit]))
	selector.item_selected.connect(func(index):
		inspected_unit = Catalog.entries[index].id
		_refresh_weapons(root))
	preload("res://scripts/ui/drag_scroll.gd").install(root.get_node("Scroll"))
	_refresh_weapons(root)

func _refresh_weapons(page: Control) -> void:
	var grid: GridContainer = page.get_node("Scroll/Content/Items")
	var widgets = preload("res://scripts/ui/menu_widgets.gd")
	widgets.clear(grid)
	page.get_node("Scroll").scroll_vertical = 0
	var data: Dictionary = Session.model(Session.default_config(inspected_unit))
	for w in data.weapons:
		if w.get("disabled", false) or w.id == "none": continue
		var card := preload("res://scenes/main_menu/components/weapon_summary.tscn").instantiate()
		grid.add_child(card)
		card.get_node("Column/Title").text = w.name
		card.get_node("Column/Title").tooltip_text = w.name
		var art := str(w.get("icon", w.get("art", "")))
		if not art.is_empty():
			card.get_node("Column/Row/Art").texture = preload("res://scripts/rendering/unit_texture_atlas.gd").texture(art)
		var tuning: Dictionary = w.get("tuning", {})
		var capacity := preload("res://scripts/components/weapon_controller.gd").magazine_capacity(w)
		var stats := {
			"Damage": w.get("damage", 0), "DP": w.get("nativePayload", {}).get("DpDamage", 0),
			"Range": tuning.get("range", "—"), "Interval": "%.3f s" % tuning.get("interval", 0),
			"Magazine": str(capacity) if capacity > 0 else "—",
			"Reload": "%.1f s" % tuning.reload if tuning.get("reload", 0) > 0 else "—",
		}
		for key in stats:
			card.get_node("Column/Row/Stats/" + key + "/Value").text = widgets.number(stats[key])
		var components := PackedStringArray()
		for key in w.get("damageComponents", {}):
			components.append("%s  %s" % [tr(widgets.DAMAGE_TYPES.get(key, key)), widgets.number(w.damageComponents[key])])
		card.get_node("Column/Types").text = "     /     ".join(components)

func facilities(parent: Control) -> void:
	parent.add_child(Registry.create("facilities"))
func inventory(parent: Control) -> void:
	var warehouse = Registry.create("warehouse"); parent.add_child(warehouse)
	warehouse.maintenance_requested.connect(func(index): custom_hangar = index; menu.show_page("customize"))
func dorm(parent: Control) -> void:
	var page := Registry.create("dorm"); parent.add_child(page)
	page.get_node("Panel/Column/Pilot").text = Session.pilot_name
	page.get_node("Panel/Column/Avatar").texture = preload("res://scripts/ui/avatar_picker.gd").portrait()
	page.get_node("Panel/Column/Formation").pressed.connect(func(): menu.show_page("formation"))

func _save() -> void:
	Session.save_profile()
	if not Session.room.is_empty():
		Session.room.ready = false
		if LobbyClient.state == "connected" and not LobbyClient.room.is_empty(): LobbyClient.update_formation()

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

func contact_page(parent: Control, id: String) -> void:
	var page = Registry.create(id); parent.add_child(page)
	page.view_unit.connect(func(unit_id): inspected_unit = unit_id; unit_detail(parent,unit_id,id))
	page.purchased.connect(menu._refresh_balances)
