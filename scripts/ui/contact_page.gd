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
var task_filters: GridContainer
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
	contacts = $Contacts
	for person in CONTACTS:
		var button := Button.new(); button.toggle_mode = true; button.name = str(person.id); button.size_flags_horizontal = Control.SIZE_EXPAND_FILL; button.custom_minimum_size = Vector2(148,76); contacts.add_child(button)
		var row := HBoxContainer.new(); row.mouse_filter = Control.MOUSE_FILTER_IGNORE; button.add_child(row); row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); row.offset_left = 7; row.offset_right = -7; row.offset_top = 7; row.offset_bottom = -7
		var frame := PanelContainer.new(); frame.custom_minimum_size = Vector2(50,50); frame.theme_type_variation = &"InsetPanel"; row.add_child(frame)
		var avatar: TextureRect = W.icon(str(person.icon),Vector2(46,46)); frame.add_child(avatar)
		var details := VBoxContainer.new(); details.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(details)
		var name_label := Label.new(); name_label.text = str(person.name); name_label.add_theme_font_size_override("font_size",14); details.add_child(name_label)
		var trust_label := Label.new(); trust_label.add_theme_font_size_override("font_size",11); details.add_child(trust_label); trust_labels[person.id] = trust_label
		var trust_bar := ProgressBar.new(); trust_bar.custom_minimum_size.y = 12; trust_bar.show_percentage = false; details.add_child(trust_bar); trust_bars[person.id] = trust_bar
		var value_label := Label.new(); value_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE; value_label.add_theme_font_size_override("font_size",10); trust_bar.add_child(value_label); trust_values[person.id] = value_label
		contact_buttons[person.id] = button
		button.pressed.connect(func(): faction = str(person.id); refresh())
	if mode == "tasks": _build_tasks()
	else: _build_market()
	refresh()
func _build_market() -> void:
	for i in 4:
		$Categories.get_child(i).pressed.connect(func(): category = i; refresh())
	query = $Filters/Search
	query.text_changed.connect(func(_text): refresh())
	sorting = $Filters/Sort
	for title in ["默认排序", "COST 从低到高", "COST 从高到低", "名称"]: sorting.add_item(title)
	sorting.item_selected.connect(func(_index): refresh())
	var area := $MarketArea
	var scroll := $MarketArea/Scroll
	preload("res://scripts/ui/drag_scroll.gd").install(scroll)
	if mode == "supply":
		var pools := PanelContainer.new(); pools.name = "Pools"; pools.custom_minimum_size.x = 190; pools.add_theme_stylebox_override("panel",W.style("102c37","456878")); area.add_child(pools)
		pool_list = VBoxContainer.new(); pool_list.name = "PoolList"; pools.add_child(pool_list)
		var footer := HBoxContainer.new(); footer.name = "DrawFooter"; add_child(footer)
		var hint := Label.new(); hint.text = "补给池预览 · 概率与价格待定"; hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL; footer.add_child(hint)
		for caption in ["补给 ×1","补给 ×10"]:
			var draw := Button.new(); draw.text = caption; draw.disabled = true; draw.tooltip_text = "抽取规则待定"; footer.add_child(draw)
	grid = $MarketArea/Scroll/Content/Grid
	scroll.resized.connect(func(): grid.columns = clampi(int((scroll.size.x - 26) / 265.0), 1, 4))
	buy = $BuyRow/Buy
	buy.pressed.connect(_confirm_purchase)
	purchase_hint = $BuyRow/Hint
	Session.ensure_hangar()
func refresh() -> void:
	for key in contact_buttons:
		contact_buttons[key].set_pressed_no_signal(key == faction)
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
	task_filters = $Body/List/Sidebar/Filters
	for i in 4:
		task_filters.get_child(i).pressed.connect(func(): task_filter = i; task_index = 0; _refresh_tasks())
	task_list = $Body/List/Sidebar/Scroll/TaskList
	task_detail = $Body/Report/Scroll/TaskDetail
	for scroll in [$Body/List/Sidebar/Scroll, $Body/Report/Scroll]:
		preload("res://scripts/ui/drag_scroll.gd").install(scroll)

func _refresh_tasks() -> void:
	W.clear(task_list); W.clear(task_detail)
	for i in 4: task_filters.get_child(i).set_pressed_no_signal(i == task_filter)
	$Body/Report/Scroll.scroll_vertical = 0
	var entries: Array = TaskCatalog.all().filter(func(task): return str(task.get("faction","EFSF")) == faction)
	var wanted: String = ["","available","accepted","completed"][task_filter]
	if not wanted.is_empty(): entries = entries.filter(func(task): return Session.task_state(str(task.id)) == wanted)
	if entries.is_empty():
		task_detail.add_child(_text("当前筛选下没有任务",16)); return
	task_index = clampi(task_index,0,entries.size()-1)
	for i in range(entries.size()):
		var task: Dictionary = entries[i]
		var state := _task_state_label(Session.task_state(str(task.id)))
		var button := Button.new()
		button.text = str(task.title) + "     " + state
		button.tooltip_text = button.text
		button.clip_text = true
		button.custom_minimum_size.y = 54
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.toggle_mode = true
		button.set_pressed_no_signal(i == task_index)
		task_list.add_child(button)
		button.pressed.connect(func(): task_index = i; _refresh_tasks())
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
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"StripPanel" if body.is_empty() else &"ListPanel"
	task_detail.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	panel.add_child(column)
	var heading := _text(title,size)
	heading.add_theme_color_override("font_color", Color("99e5ff") if not body.is_empty() else Color.WHITE)
	column.add_child(heading)
	if not body.is_empty(): column.add_child(_text(body,14))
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
