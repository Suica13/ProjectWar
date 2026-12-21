extends VBoxContainer
signal view_unit(id: String)
signal purchased
var selected_unit := ""
var buy: Button
var purchase_hint: Label
const W = preload("res://scripts/ui/menu_widgets.gd")
@export_enum("tasks", "procurement", "supply") var mode := "tasks"
var faction := "EFSF"
var category := 0
var task_index := 0
var task_filter := 0
var pool_index := 0
var pool_list: VBoxContainer
var contacts: HBoxContainer
var contact_buttons: Dictionary = {}
var query: LineEdit
var sorting: OptionButton
var grid: GridContainer
var status: Label
var task_filters: HBoxContainer
var task_list: VBoxContainer
var task_detail: VBoxContainer
const CONTACTS = [
 {"id":"EFSF","name":"地球联邦军","icon":"res://assets/ui/contact_efsf.svg"},
 {"id":"ZEON","name":"吉翁公国军","icon":"res://assets/ui/contact_zeon.svg"},
 {"id":"AEUG","name":"阿纳海姆电子公司","icon":"res://assets/ui/contact_anaheim.svg"}
]
const TaskCatalog = preload("res://scripts/core/task_catalog.gd")
var trust_bars: Dictionary = {}
var trust_labels: Dictionary = {}
var trust_values: Dictionary = {}
const OFFERS = {}
func _ready() -> void:
	add_theme_constant_override("separation", 8)
	contacts = HBoxContainer.new(); contacts.name = "Contacts"; contacts.add_theme_constant_override("separation", 6); add_child(contacts)
	for person in CONTACTS:
		var button := Button.new(); button.name = str(person.id); button.size_flags_horizontal = Control.SIZE_EXPAND_FILL; button.custom_minimum_size = Vector2(148,76); contacts.add_child(button)
		var row := HBoxContainer.new(); row.mouse_filter = Control.MOUSE_FILTER_IGNORE; button.add_child(row); row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); row.offset_left = 7; row.offset_right = -7; row.offset_top = 7; row.offset_bottom = -7
		var frame := PanelContainer.new(); frame.custom_minimum_size = Vector2(50,50); frame.add_theme_stylebox_override("panel",W.style("102d39","527786")); row.add_child(frame)
		var avatar: TextureRect = W.icon(str(person.icon),Vector2(46,46)); frame.add_child(avatar)
		var details := VBoxContainer.new(); details.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(details)
		var name_label := Label.new(); name_label.text = str(person.name); name_label.add_theme_font_size_override("font_size",14); details.add_child(name_label)
		var trust_label := Label.new(); trust_label.add_theme_font_size_override("font_size",11); details.add_child(trust_label); trust_labels[person.id] = trust_label
		var trust_bar := ProgressBar.new(); trust_bar.custom_minimum_size.y = 12; trust_bar.show_percentage = false; details.add_child(trust_bar); trust_bars[person.id] = trust_bar
		var value_label := Label.new(); value_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE; value_label.add_theme_font_size_override("font_size",10); trust_bar.add_child(value_label); trust_values[person.id] = value_label
		contact_buttons[person.id] = button
		button.pressed.connect(func(): faction = str(person.id); refresh())
	add_child(HSeparator.new())
	if mode == "tasks": _build_tasks()
	else: _build_market()
	refresh()
func _build_market() -> void:
	var categories := HBoxContainer.new(); categories.name = "Categories"; add_child(categories)
	for i in range(4):
		var button := Button.new(); button.text = ["单位","零件","道具","材料"][i]; button.name = "Category%d" % i; button.size_flags_horizontal = Control.SIZE_EXPAND_FILL; button.toggle_mode = true; categories.add_child(button)
		button.pressed.connect(func(): category = i; refresh())
	var search_row := HBoxContainer.new(); add_child(search_row)
	query = LineEdit.new(); query.name = "Search"; query.clear_button_enabled = true; query.size_flags_horizontal = Control.SIZE_EXPAND_FILL; search_row.add_child(query); query.text_changed.connect(func(_text): refresh())
	sorting = OptionButton.new(); sorting.name = "Sort"
	for title in ["默认排序", "COST 从低到高", "COST 从高到低", "名称"]: sorting.add_item(title)
	search_row.add_child(sorting); sorting.item_selected.connect(func(_index): refresh())
	var area := HBoxContainer.new(); area.name = "MarketArea"; area.size_flags_vertical = Control.SIZE_EXPAND_FILL; add_child(area)
	var scroll := ScrollContainer.new(); scroll.name = "Scroll"; scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL; scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL; area.add_child(scroll); preload("res://scripts/ui/drag_scroll.gd").install(scroll)
	if mode == "supply":
		var pools := PanelContainer.new(); pools.name = "Pools"; pools.custom_minimum_size.x = 190; pools.add_theme_stylebox_override("panel",W.style("102c37","456878")); area.add_child(pools)
		pool_list = VBoxContainer.new(); pool_list.name = "PoolList"; pools.add_child(pool_list)
		var footer := HBoxContainer.new(); footer.name = "DrawFooter"; add_child(footer)
		var hint := Label.new(); hint.text = "补给池预览 · 概率与价格待定"; hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL; footer.add_child(hint)
		for caption in ["补给 ×1","补给 ×10"]:
			var draw := Button.new(); draw.text = caption; draw.disabled = true; draw.tooltip_text = "抽取规则待定"; footer.add_child(draw)
	grid = GridContainer.new(); grid.name = "Grid"; grid.columns = 3; grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL; grid.add_theme_constant_override("h_separation",6); grid.add_theme_constant_override("v_separation",6)
	var content := MarginContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("margin_right", 12)
	scroll.add_child(content)
	content.add_child(grid)
	scroll.resized.connect(func(): grid.columns = clampi(int((scroll.size.x - 26) / 265.0), 1, 3))
	var buy_row := HBoxContainer.new(); buy_row.name = "BuyRow"; buy_row.alignment = BoxContainer.ALIGNMENT_CENTER; add_child(buy_row)
	buy = Button.new(); buy.name = "Buy"; buy.text = "购买"; buy.custom_minimum_size = Vector2(180, 40); buy.disabled = true; buy_row.add_child(buy)
	buy.pressed.connect(_confirm_purchase)
	purchase_hint = _text("", 13)
	purchase_hint.modulate = Color("ffcc88")
	purchase_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	purchase_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	purchase_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	purchase_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	buy_row.add_child(purchase_hint)
	buy_row.move_child(buy, 1)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buy_row.add_child(spacer)
	Session.ensure_hangar()
func refresh() -> void:
	for key in contact_buttons:
		contact_buttons[key].add_theme_stylebox_override("normal",W.style("0a4b61" if key == faction else "1b3b48","76c9e3" if key == faction else "456878"))
		var progress: Dictionary = Session.trust_progress(str(key))
		trust_labels[key].text = "信赖度 Lv.%d" % progress.level
		trust_values[key].text = "MAX" if int(progress.level) >= 3 else "%d/%d" % [progress.current,progress.required]
		trust_bars[key].value = float(progress.fraction) * 100.0
	if mode == "tasks": _refresh_tasks(); return
	for i in range(4): get_node("Categories/Category%d" % i).set_pressed_no_signal(i == category)
	query.placeholder_text = ["搜索单位名称 / 编号","搜索零件名称","搜索道具名称","搜索材料名称"][category]
	W.clear(grid)
	selected_unit = ""
	buy.disabled = true
	purchase_hint.text = ""
	purchase_hint.tooltip_text = ""
	if mode == "supply": _refresh_pools()
	if category != 0:
		for offer in OFFERS.get(category, []):
			if query.text.is_empty() or str(offer[0]).contains(query.text): _offer_card(offer)
		return
	var units: Array = []
	if mode == "procurement":
		var locked: Array = []
		for entry in Catalog.entries:
			if entry.get("wip",false) or faction not in entry.tags: continue
			if entry.id in Session.technology.unlocked_units: units.append(entry.id)
			else: locked.append(entry.id)
		units.append_array(locked)
	else:
		for entry in Catalog.entries:
			if faction in entry.get("tags",[]) and not entry.get("wip",false) and units.size() < 12: units.append(str(entry.id))
	units = units.filter(func(id): return query.text.is_empty() or (str(Catalog.index[id].name) + tr(str(Catalog.index[id].name)) + id).to_lower().contains(query.text.to_lower()))
	if sorting.selected == 1: units.sort_custom(func(a,b): return int(Catalog.index[a].cost) < int(Catalog.index[b].cost))
	elif sorting.selected == 2: units.sort_custom(func(a,b): return int(Catalog.index[a].cost) > int(Catalog.index[b].cost))
	elif sorting.selected == 3: units.sort_custom(func(a,b): return tr(str(Catalog.index[a].name)) < tr(str(Catalog.index[b].name)))
	for id in units:
		var card = preload("res://scripts/ui/contact_unit_card.gd").new(); card.unit_id = id; card.supply_preview = mode == "supply"; grid.add_child(card); card.view_requested.connect(func(unit_id): view_unit.emit(unit_id))
		card.selected.connect(_select_unit)

func _select_unit(id: String) -> void:
	selected_unit = id
	for card in grid.get_children(): card.highlight(card.unit_id == id)
	var reason := Session.purchase_blocker(id, faction)
	buy.disabled = not reason.is_empty()
	purchase_hint.text = reason if not reason.is_empty() else tr(str(Catalog.index[id].name))
	purchase_hint.tooltip_text = purchase_hint.text

func _confirm_purchase() -> void:
	if selected_unit.is_empty() or buy.disabled: return
	var id := selected_unit
	var seller := faction
	var dialog := ConfirmationDialog.new()
	dialog.name = "ConfirmPurchase"
	dialog.title = "确认购买"
	dialog.dialog_text = "%s × 1\n%s %d   ·   %s %d" % [tr(str(Catalog.index[id].name)),tr("资金"),Session.unit_purchase_price(id),tr("物资"),Catalog.index[id].get("purchaseMaterials",0)]
	dialog.ok_button_text = "购买"
	dialog.cancel_button_text = "取消"
	add_child(dialog)
	dialog.confirmed.connect(func():
		var result := Session.purchase_unit(id, seller)
		if result.ok:
			purchased.emit()
			buy.disabled = true
			purchase_hint.text = tr("已入库") + " · " + tr(str(Catalog.index[id].name))
			selected_unit = ""
			for card in grid.get_children(): card.highlight(false)
		else:
			_select_unit(id)
			purchase_hint.text = str(result.message)
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered(Vector2i(360,155))

func _build_tasks() -> void:
	var body := HBoxContainer.new(); body.size_flags_vertical = Control.SIZE_EXPAND_FILL; add_child(body)
	var left := PanelContainer.new(); left.custom_minimum_size.x = 205; left.add_theme_stylebox_override("panel",W.style("102c37","456878")); body.add_child(left)
	var sidebar := VBoxContainer.new(); left.add_child(sidebar)
	task_filters = HBoxContainer.new(); task_filters.name = "Filters"; sidebar.add_child(task_filters)
	for i in range(4):
		var filter := Button.new(); filter.name = "Filter%d" % i; filter.text = ["全部","可接取","进行中","已完成"][i]; filter.add_theme_font_size_override("font_size",10); filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL; task_filters.add_child(filter)
		filter.pressed.connect(func(): task_filter = i; _refresh_tasks())
	task_list = VBoxContainer.new(); task_list.name = "TaskList"; sidebar.add_child(task_list)
	var right := PanelContainer.new(); right.size_flags_horizontal = Control.SIZE_EXPAND_FILL; right.add_theme_stylebox_override("panel",W.style("102c37","456878")); body.add_child(right)
	var scroll := ScrollContainer.new(); scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; right.add_child(scroll)
	task_detail = VBoxContainer.new(); task_detail.name = "TaskDetail"; task_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL; task_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL; scroll.add_child(task_detail)
func _refresh_tasks() -> void:
	W.clear(task_list); W.clear(task_detail)
	for i in range(4): task_filters.get_node("Filter%d" % i).add_theme_stylebox_override("normal",W.style("0b5067" if i == task_filter else "1b3b48","6fb8cd" if i == task_filter else "456878"))
	var entries: Array = TaskCatalog.all().filter(func(task): return str(task.get("faction","EFSF")) == faction)
	var wanted: String = ["","available","accepted","completed"][task_filter]
	if not wanted.is_empty(): entries = entries.filter(func(task): return Session.task_state(str(task.id)) == wanted)
	if entries.is_empty():
		task_detail.add_child(_text("当前筛选下没有任务",16)); return
	task_index = clampi(task_index,0,entries.size()-1)
	for i in range(entries.size()):
		var task: Dictionary = entries[i]
		var state := _task_state_label(Session.task_state(str(task.id)))
		var button := Button.new(); button.text = str(task.title) + "     " + state; button.custom_minimum_size.y = 58; button.alignment = HORIZONTAL_ALIGNMENT_LEFT; button.add_theme_stylebox_override("normal",W.style("0b5067" if i == task_index else "1b3b48","6fb8cd" if i == task_index else "456878")); task_list.add_child(button); button.pressed.connect(func(): task_index = i; _refresh_tasks())
	var task: Dictionary = entries[task_index]
	var id := str(task.id)
	_task_section(str(task.title) + "  (" + _task_state_label(Session.task_state(id)) + ")", "", 18)
	_task_section("任务描述",str(task.get("description","")))
	var requirements := "信赖度 Lv.%d / %d" % [Session.trust_level(str(task.get("faction","EFSF"))),int(task.get("trust_level",1))]
	for prerequisite in task.get("requires",[]):
		var required_task: Dictionary = TaskCatalog.by_id(str(prerequisite))
		requirements += "\n" + ("✓ " if Session.task_state(str(prerequisite))=="completed" else "□ ") + str(required_task.get("title",prerequisite))
	_task_section("接取条件",requirements)
	_task_section("作战条件",TaskCatalog.conditions_text(task))
	var objectives := ""
	for i in range(task.get("objectives",[]).size()):
		var objective: Dictionary = task.objectives[i]
		var progress := Session.task_objective_progress(id,i)
		var total := int(objective.get("amount",1))
		objectives += ("✓ " if progress >= total else "□ ") + TaskCatalog.objective_text(objective) + "  %d/%d\n" % [progress,total]
	_task_section("任务目标",objectives.strip_edges())
	var accept_rewards := ""
	for reward in task.get("accept_rewards",[]): accept_rewards += TaskCatalog.reward_text(reward) + "\n"
	if not accept_rewards.is_empty(): _task_section("接取任务奖励",accept_rewards.strip_edges())
	var rewards := ""
	for reward in task.get("rewards",[]): rewards += TaskCatalog.reward_text(reward) + "\n"
	_task_section("任务奖励",rewards.strip_edges())
	var spacer := Control.new(); spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL; task_detail.add_child(spacer)
	var action := Button.new(); action.custom_minimum_size.y = 42; task_detail.add_child(action)
	var state := Session.task_state(id)
	action.text = "接取任务" if state == "available" else "完成任务" if state == "accepted" else "前置条件未满足" if state == "locked" else "已完成"
	action.disabled = state == "locked" or state == "completed" or state == "accepted" and not Session.task_ready(id)
	var ready := state == "available" or state == "accepted" and Session.task_ready(id)
	action.add_theme_stylebox_override("normal",W.style("256a50" if state == "available" else "8b6a24","8de6b2" if state == "available" else "f3d26e"))
	if ready:
		var tween := action.create_tween().set_loops(); tween.tween_property(action,"modulate",Color(1,1,1,0.62),0.7); tween.tween_property(action,"modulate",Color.WHITE,0.7)
	action.pressed.connect(func():
		var success := Session.accept_task(id) if state == "available" else Session.complete_task(id)
		_refresh_tasks()
		if not success and not Session.save_error.is_empty():
			_task_section("任务奖励",Session.save_error))
func _task_section(title: String, body: String, size: int = 15) -> void:
	var panel := PanelContainer.new(); panel.add_theme_stylebox_override("panel",W.style("122f3d","456878")); task_detail.add_child(panel)
	var column := VBoxContainer.new(); panel.add_child(column)
	column.add_child(_text(title,size))
	if not body.is_empty(): column.add_child(_text(body,13))
func _task_state_label(state: String) -> String:
	return {"locked":"未解锁","available":"可接取","accepted":"进行中","completed":"已完成"}.get(state,state)
func _text(value: String, font_size: int) -> Label:
	var node := Label.new(); node.text = value; node.add_theme_font_size_override("font_size",font_size); node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; return node
func _refresh_pools() -> void:
	if pool_list == null: return
	W.clear(pool_list)
	pool_list.add_child(_text("补给池列表",15))
	for i in range(4):
		var button := Button.new(); button.text = ["联邦军常规补给","吉翁军常规补给","试验机补给","地面作战补给"][i]; button.custom_minimum_size.y = 58; button.add_theme_stylebox_override("normal",W.style("0b5067" if i == pool_index else "1b3b48","6fb8cd" if i == pool_index else "456878")); pool_list.add_child(button)
		button.pressed.connect(func(): pool_index = i; _refresh_pools())
func _offer_card(offer: Array) -> void:
	var panel := PanelContainer.new(); panel.custom_minimum_size = Vector2(220,145); panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL; panel.add_theme_stylebox_override("panel",W.style("102d39","527786")); grid.add_child(panel)
	var column := VBoxContainer.new(); panel.add_child(column)
	column.add_child(_text(str(offer[0]),14))
	var body := HBoxContainer.new(); body.size_flags_vertical = Control.SIZE_EXPAND_FILL; column.add_child(body)
	var symbol := Label.new(); symbol.text = str(offer[3]); symbol.custom_minimum_size = Vector2(58,58); symbol.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; symbol.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; symbol.add_theme_font_size_override("font_size",28); symbol.add_theme_color_override("font_color",Color("9acbd7")); symbol.add_theme_stylebox_override("normal",W.style("0b2631","527786")); body.add_child(symbol)
	var description := _text(str(offer[1]) + "\n" + str(offer[2]),12); description.size_flags_horizontal = Control.SIZE_EXPAND_FILL; body.add_child(description)
	var footer := HBoxContainer.new(); column.add_child(footer)
	var price := _text("◉ " + str(offer[4]),12); price.size_flags_horizontal = Control.SIZE_EXPAND_FILL; footer.add_child(price)
	var purchase := Button.new(); purchase.text = "购买"; purchase.disabled = true; purchase.tooltip_text = "商品规则待接入"; footer.add_child(purchase)
