extends HBoxContainer
signal back_requested
signal configuration_changed
signal roster_selection_changed(index: int)
const W = preload("res://scripts/ui/menu_widgets.gd")
const SkillGrades = preload("res://scripts/core/skill_grades.gd")
const Stats = preload("res://scripts/ui/unit_statistics.gd")
var slot := 0
var hangar_index := -1
var model: Dictionary = {}
var config: Dictionary = {}
var chosen := 0
var info_tab := 0
var armament_tab := 0
var entries: Array = []
@onready var list = $Main/Equipment/Content/List/Rows/Items
@onready var details = $Main/Equipment/Content/Details/Effect/Scroll/Stats
var kit_ids: Array = []
var selected_tab := 0
var roster_buttons: Dictionary = {}
var roster_stamp := 0
var roster_pool := {}
var selection_card: Button
var era_filter: OptionButton
var terrain_filter: OptionButton
var read_only_config: Dictionary = {}
var preview_tags: HBoxContainer
var sell_button: Button
var paint_button: Button
var paint_lock: ImageTexture
func _ready():
	Session.ensure_hangar()
	for section in [$Main/Performance/Top/RadarFrame, $Main/Performance/Bottom/Performance, $Main/Performance/Bottom/Bonuses]: section.get_node("Column/Title").add_theme_color_override("font_color", Color("b6ecff"))
	$Main/Performance/Summary/Mastery/Column/Experience.tooltip_text = "机体型号共享练度"
	W.mastery_style($Main/Performance/Summary/Mastery/Column/Experience, $Main/Performance/Summary/Mastery/Column/Experience/Text)
	var preview := $Main/Performance/Top/Preview
	preview_tags = HBoxContainer.new(); preview_tags.name = "AffiliationTags"; preview_tags.mouse_filter = Control.MOUSE_FILTER_IGNORE; preview_tags.add_theme_constant_override("separation", 3); preview.add_child(preview_tags)
	preview_tags.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	preview_tags.position = Vector2(6, 6)
	$Main/Header/Era.hide()
	sell_button = $Main/Header/SellUnit
	sell_button.pressed.connect(_confirm_sale)
	var lock_image := Image.new()
	lock_image.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="16" height="18" viewBox="0 0 16 18"><path d="M4 8V6a4 4 0 0 1 8 0v2" fill="none" stroke="#d1e7eb" stroke-width="2"/><rect x="1" y="7" width="14" height="10" rx="2" fill="#d1e7eb"/><path d="M8 10v4" stroke="#163541" stroke-width="2"/></svg>')
	paint_lock = ImageTexture.create_from_image(lock_image)
	paint_button = $Main/Header/PaintUnit
	paint_button.pressed.connect(_open_paint)
	$Main/Equipment/Content/List/Rows/Kit.item_selected.connect(select_kit)
	for i in range(4): $Main/Tabs.get_child(i).pressed.connect(func(): select_tab(i))
	for title in ["全部阵营", "EFSF", "ZEON"]: $Roster/Filters/Faction.add_item(title)
	for title in ["全部属性", "突击", "泛用", "支援", "一般"]: $Roster/Filters/Role.add_item(title)
	$Roster/Search.text_changed.connect(func(_value): refresh_roster())
	$Roster/Filters/Faction.item_selected.connect(func(_value): refresh_roster())
	$Roster/Filters/Role.item_selected.connect(func(_value): refresh_roster())
	era_filter = $Roster/ExtraFilters/Era
	preload("res://scripts/ui/unit_filters.gd").fill_eras(era_filter)
	terrain_filter = $Roster/ExtraFilters/Terrain
	for title in ["全部适性","地面适性","宇宙适性","地宇双适性"]: terrain_filter.add_item(title)
	for picker in [era_filter,terrain_filter]: picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL; picker.item_selected.connect(func(_value): refresh_roster())
	preload("res://scripts/ui/drag_scroll.gd").install($Roster/Scroll)
	$Roster.visible = read_only_config.is_empty()
	var capacity_background := StyleBoxFlat.new(); capacity_background.bg_color = Color("102c37"); capacity_background.border_color = Color("426778"); capacity_background.set_border_width_all(1)
	var capacity_fill := StyleBoxFlat.new(); capacity_fill.bg_color = Color("528c9f")
	$Roster/Capacity.add_theme_stylebox_override("background",capacity_background); $Roster/Capacity.add_theme_stylebox_override("fill",capacity_fill)
	$Roster/Heading/AddUnit.visible = OS.has_feature("editor")
	$Roster/Heading/AddUnit.pressed.connect(add_unit_dialog)
	refresh()
	if read_only_config.is_empty():
		$Roster/Scroll.get_v_scroll_bar().value_changed.connect(_show_roster_rows)
		refresh_roster()
	resized.connect(_compact_width); $Roster/Scroll.resized.connect(_update_roster_columns); _compact_width(); _update_roster_columns()
func select_tab(index: int):
	selected_tab = index
	$Main/Performance.visible = index == 0
	$Main/Equipment.visible = index > 0
	for i in range(4): $Main/Tabs.get_child(i).button_pressed = i == index
	if index > 0: armament_tab = index - 1; chosen = 0; refresh_list()
# Retaining this page preserves filters and selection. Another page can add
# a second copy of the selected model without changing its existing config.
func _roster_stamp() -> int:
	return hash([Session.hangar_units, Session.inventory_capacity(), Session.formation, Session.unit_experience, Session.pilot_avatar])

func resume_roster() -> void:
	if roster_stamp != _roster_stamp(): refresh_roster()

func refresh_roster():
	roster_stamp = _roster_stamp()
	roster_buttons.clear()
	for i in roster_pool.keys():
		if i >= Session.hangar_units.size():
			roster_pool[i].hide()
			roster_pool[i].queue_free()
			roster_pool.erase(i)
	var query: String = $Roster/Search.text.to_lower().strip_edges()
	var faction: String = "" if $Roster/Filters/Faction.selected == 0 else $Roster/Filters/Faction.get_item_text($Roster/Filters/Faction.selected)
	var roles := ["", "raid", "general", "support", "normal"]
	var role_filter: String = roles[$Roster/Filters/Role.selected]
	for index in range(Session.hangar_units.size()):
		var item: Dictionary = Session.hangar_units[index]
		var entry: Dictionary = Catalog.index.get(str(item.unit), {})
		var matches := preload("res://scripts/ui/unit_filters.gd").matches_era(entry,era_filter)
		if matches and (terrain_filter.selected > 0 or not role_filter.is_empty()):
			var unit: Dictionary = preload("res://scripts/ui/inventory_unit_card.gd").summary(item).unit
			matches = preload("res://scripts/ui/unit_filters.gd").matches_terrain(unit.stats.get("adaptability",{}),terrain_filter.selected)
			if not role_filter.is_empty() and unit.get("combatRole","normal") != role_filter: matches = false
		if not query.is_empty() and not (str(entry.get("name", "")) + tr(str(entry.get("name", ""))) + str(item.unit) + "#%03d" % (index + 1)).to_lower().contains(query): matches = false
		if not faction.is_empty() and not faction in entry.get("tags", []): matches = false
		var button = roster_pool.get(index)
		if not matches:
			if button != null: button.hide()
			continue
		if button == null:
			button = preload("res://scripts/ui/inventory_unit_card.gd").new()
			button.inventory_index = index
			button.lazy = true
			var grid = $Roster/Scroll/CenteredRows/Rows
			grid.add_child(button)
			roster_pool[index] = button
			button.pressed.connect(_choose_hangar.bind(index))
		else:
			button.show()
		roster_buttons[index] = button
	$Roster/Count.text = "测试存档 · %d / %d 台 · 剩余 %d 空位" % [Session.hangar_units.size(), Session.inventory_capacity(), Session.inventory_capacity() - Session.hangar_units.size()]
	$Roster/Capacity.max_value = Session.inventory_capacity(); $Roster/Capacity.value = Session.hangar_units.size()
	_show_roster_rows($Roster/Scroll.scroll_vertical,true)
	highlight_roster()

# The grid keeps full-size buttons for stable focus, scrolling and index
# lookups. Only populate the visible rows and one extra row on each side.
func _show_roster_rows(top: float, changed := false) -> void:
	var grid: GridContainer = $Roster/Scroll/CenteredRows/Rows
	var step := 100 + grid.get_theme_constant("v_separation")
	var first := maxi(0, floori(top/step)-1)*grid.columns
	var end := (ceili((top+maxf(360,$Roster/Scroll.size.y))/step)+1)*grid.columns
	var offset := 0
	for button in roster_buttons.values():
		if offset >= first and offset < end:
			button.refresh_data()
		elif changed and button.content != null:
			button.refresh_data()
		offset += 1

func _choose_hangar(index: int) -> void:
	if hangar_index == index: return
	hangar_index = index
	roster_selection_changed.emit(index)
	chosen = 0
	refresh()

func _inventory_index() -> int:
	if not read_only_config.is_empty() or Session.hangar_units.is_empty(): return -1
	if hangar_index >= 0: return hangar_index
	return Session.hangar_number(Session.formation[slot]) - 1

func highlight_roster():
	var selected := _inventory_index()
	if is_instance_valid(selection_card) and selection_card != roster_buttons.get(selected):
		W.select_card(selection_card, false)
		selection_card.set_meta("selected_unit", false)
	selection_card = roster_buttons.get(selected)
	if selection_card != null:
		W.select_card(selection_card, true)
		selection_card.refresh_data()
		selection_card.set_meta("selected_unit", true)
		call_deferred("_scroll_selected", selected)
func add_unit_dialog():
	if not OS.has_feature("editor"): return
	var dialog := ConfirmationDialog.new(); dialog.borderless = true; dialog.title = "添加已持有单位"; add_child(dialog)
	var skin: Theme = preload("res://assets/ui/themes/project_war.tres").duplicate(); skin.set_stylebox("panel", "AcceptDialog", W.frame("SettingsPanel")); dialog.theme = skin
	var overlay := CanvasLayer.new(); overlay.layer = 90; add_child(overlay)
	var shade := ColorRect.new(); shade.color = Color(0,0,0,0.62); overlay.add_child(shade); shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dialog.tree_exiting.connect(overlay.queue_free)
	var picker = preload("res://scripts/ui/inventory_picker.gd").new(); picker.catalog_mode = true; dialog.add_child(picker)
	dialog.get_ok_button().hide(); dialog.get_cancel_button().hide()
	picker.confirm_requested.connect(func():
		if picker.selected < 0: return
		Session.add_hangar_unit(str(picker.configs[picker.selected].unit)); hangar_index = Session.hangar_units.size() - 1; roster_selection_changed.emit(hangar_index); refresh(); refresh_roster(); dialog.queue_free())
	picker.cancel_requested.connect(dialog.queue_free); dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered(Vector2i(get_viewport_rect().size * Vector2(0.94,0.85)))

func refresh():
	if read_only_config.is_empty() and Session.hangar_units.is_empty(): $Main.hide(); return
	if read_only_config.is_empty() and (hangar_index >= Session.hangar_units.size() or _inventory_index() < 0):
		hangar_index = 0
		roster_selection_changed.emit(hangar_index)
	$Main.show()
	config = read_only_config if not read_only_config.is_empty() else Session.hangar_units[hangar_index] if hangar_index >= 0 else Session.formation[slot]; model = Session.model(config)
	var picker = $Main/Equipment/Content/List/Rows/Kit
	picker.clear(); kit_ids.clear()
	var variants: Array = Catalog.definition(str(config.unit)).data.variants.duplicate()
	variants.sort_custom(func(a,b): return str(a.id) == Session.default_kit_id(str(config.unit)) and str(b.id) != Session.default_kit_id(str(config.unit)))
	for variant in variants:
		kit_ids.append(str(variant.id)); picker.add_item(str(variant.get("name", variant.id)))
		picker.set_item_disabled(kit_ids.size() - 1, Session.mastery_level(str(config.unit)) < 2 and str(variant.id) != Session.default_kit_id(str(config.unit)))
	picker.select(maxi(0, kit_ids.find(str(model.kit))))
	$Main/Header/Title.text = str(model.unit.name)
	$Main/Header/Role.role = model.unit.get("combatRole", "normal")
	W.affiliation_tags(preview_tags, Array(model.unit.get("tags", [])))
	sell_button.visible = _inventory_index() >= 0
	paint_button.visible = sell_button.visible
	paint_button.disabled = Session.mastery_level(str(config.unit)) < 5
	paint_button.icon = paint_lock if paint_button.disabled else null
	paint_button.tooltip_text = "机体练度达到 5 级后解锁涂装" if paint_button.disabled else ""
	_refresh_mastery()
	$Main/Performance/Summary/Costs/Cost/Column/Value.text = str(model.cost)
	$Main/Performance/Summary/Costs/Cooldown/Column/Value.text = "%d秒" % (int(model.cost) / 5)
	$Main/Performance/Top/Preview.configure(config)
	$Main/Performance/Top/RadarFrame/Column/Radar.values = Stats.ratings(model.unit); $Main/Performance/Top/RadarFrame/Column/Radar.queue_redraw()
	var baseline := {"unit":model.unit.duplicate(), "cost":model.cost}
	baseline.unit.equipmentBoostSpeedPenalty = 0
	baseline.unit.equipmentTurnSpeedPenalty = 0
	_stat_rows($Main/Performance/Bottom/Performance/Column/Scroll/Rows, Stats.performance(model), Stats.performance(baseline))
	_stat_rows($Main/Performance/Bottom/Bonuses/Column/Scroll/Rows, Stats.bonuses(model.unit))
	select_tab(selected_tab)
	highlight_roster()
func _stat_rows(parent, rows: Array, baseline: Array = []):
	# Most rows keep the same position across loadouts. Reuse the labels
	# and bars, including clearing the previous unit's comparison colours.
	while parent.get_child_count() > rows.size():
		var extra = parent.get_child(-1)
		parent.remove_child(extra)
		extra.queue_free()
	for index in rows.size():
		var values: Array = rows[index]
		var line: HBoxContainer
		if index < parent.get_child_count():
			line = parent.get_child(index)
		else:
			line = HBoxContainer.new()
			line.add_child(W.label("", 13))
			var label = W.label("", 13)
			label.name = "Value"
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			line.add_child(label)
			var gauge := ProgressBar.new()
			gauge.custom_minimum_size = Vector2(44, 5)
			gauge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			gauge.show_percentage = false
			line.add_child(gauge)
			parent.add_child(line)
		line.set_meta("attribute", str(values[0]))
		line.get_child(0).text = values[0]
		var value_label: Label = line.get_child(1)
		value_label.text = W.number(values[1]) + values[3]
		var difference := 0.0
		if index < baseline.size() and baseline[index][0] == values[0]:
			difference = float(values[1]) - float(baseline[index][1])
		line.set_meta("change", difference)
		if is_zero_approx(difference):
			value_label.remove_theme_color_override("font_color")
			value_label.tooltip_text = ""
		else:
			value_label.add_theme_color_override("font_color", Color("7ce4a0") if difference > 0 else Color("ff9292"))
			value_label.tooltip_text = "基础值 %s → 当前 %s" % [W.number(baseline[index][1]), W.number(values[1])]
		var bar: ProgressBar = line.get_child(2)
		bar.max_value = float(values[2])
		bar.value = float(values[1])

func refresh_list():
	$Main/Equipment/Content/List/Rows/Kit.visible = armament_tab == 0
	W.clear(list); entries.clear()
	if armament_tab == 0:
		for key in ["main_slots", "secondary_slots"]:
			var slots: Array = model.get("edit_" + key, model[key])
			for place in range(slots.size()):
				var index := int(slots[place]); var weapon: Dictionary = model.weapons[index]
				if weapon.get("disabled", false) and not weapon.get("placeholder", false) and not weapon.get("shieldLocked", false): continue
				entries.append({"kind": "weapon", "key": key, "place": place, "index": index, "data": weapon})
		if not model.get("shields", {}).is_empty(): entries.append({"kind": "shield", "data": model.shields.get(model.get("shield_id", ""), {})})
	elif armament_tab == 1:
		for ability in model.unit.get("abilities", []):
			var skill: Dictionary = ability.duplicate(true)
			if skill.get("id", "") == "emergency_evasion": skill.icon = "res://assets/ui/abilities/EmergencyEvasionController.png"
			entries.append({"kind": "skill", "data": skill})
	else:
		for i in range(4):
			var unlocked: bool = Session.part_slot_unlocked(str(config.unit), i)
			entries.append({"kind": "part", "data": {"name": "零件槽 %d" % (i + 1), "description": "未装备 · 库存中没有可用零件" if unlocked else "机体练度 Lv.%d 解锁" % (i + 1)}})
	for i in range(entries.size()):
		var entry: Dictionary = entries[i]; var d: Dictionary = entry.data; var summary := str(d.get("description", "")); var badge := ""
		if entry.kind == "weapon":
			summary = "伤害 %s · DP %s" % [W.number(d.get("damage", 0)), W.number(d.get("nativePayload", {}).get("DpDamage", 0))]
			badge = "Q" if entry.key == "secondary_slots" else str(entry.place + 1)
		elif entry.kind == "skill" and SkillGrades.descriptions.has(d.id):
			badge = "Lv.%d" % int(d.get("level", 1))
		elif entry.kind == "shield": summary = "耐久 %s" % d.get("hp", 0); badge = "盾牌"
		var title := ("盾牌" if not d.is_empty() else "未装备盾牌") if entry.kind == "shield" else str(d.get("name", ""))
		var card = W.equipment_card(title, summary, str(d.get("icon", d.get("art", ""))), badge, func(): select_equipment(i))
		if entry.kind == "weapon":
			var ammo=W.weapon_ammo_text(d)
			var extra=card.get_node("Margin/Row/Column/Extra")
			extra.text=ammo;extra.visible=not ammo.is_empty();extra.horizontal_alignment=HORIZONTAL_ALIGNMENT_LEFT
			card.tooltip_text+="\n"+ammo if not ammo.is_empty() else ""
		list.add_child(card)
	if entries.is_empty():
		W.clear(details); details.add_child(W.label("暂无技能")); return
	chosen = clampi(chosen, 0, entries.size() - 1); select_equipment(chosen)
func select_equipment(index: int):
	chosen = index; W.clear(details)
	for i in range(list.get_child_count()):
		list.get_child(i).add_theme_stylebox_override("normal", W.frame("SelectedPanel" if i == index else "ListPanel"))
	var entry: Dictionary = entries[index]; var d: Dictionary = entry.data
	var art = W.icon(str(d.get("icon", d.get("art", ""))), Vector2(0, 94)); art.size_flags_horizontal = Control.SIZE_EXPAND_FILL; var frame := PanelContainer.new(); frame.add_theme_stylebox_override("panel", W.frame("InsetPanel")); frame.add_child(art); details.add_child(frame)
	details.add_child(W.marquee(("盾牌" if not d.is_empty() else "未装备盾牌") if entry.kind == "shield" else str(d.get("name", "")), 20))
	var grid := GridContainer.new(); grid.columns = 2; details.add_child(grid)
	if entry.kind == "weapon":
		_weapon_stats(grid, d, entry)
	elif entry.kind == "shield":
		W.stat(grid, "耐久", d.get("hp", 0))
		W.stat(grid, "推进速度修正", d.get("boostSpeedPenalty", 0)); W.stat(grid, "转向修正", str(d.get("turnSpeedPenalty", 0)))
		var defense_names={"beam":"光束抗性","shell":"实弹抗性","melee":"格斗抗性","dp":"DP 抗性","sp":"SP 抗性"}
		for key in d.get("defenses", {}):
			var defense:Dictionary=d.defenses[key]
			W.stat(grid, defense_names.get(key,"其他抗性"), "固定减免 %s\n比例减免 %s%%" % [W.number(defense.get("flat",0)),W.number(defense.get("percent",0))])
	elif entry.kind == "skill":
		var description: Label = W.label(str(d.get("description", "")))
		description.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		details.add_child(description)
		if SkillGrades.descriptions.has(d.id):
			W.stat(grid, "技能等级", int(d.get("level", 1)))
		W.stat(grid, "类型", d.get("type", "被动")); W.stat(grid, "操作", "紧急回避" if d.get("id", "") == "emergency_evasion" else d.get("key", "被动" if d.get("type", "") == "passive" else "F / T"))
		for key in ["duration", "cooldown", "hpCost", "chargeTime"]:
			if d.has(key): W.stat(grid, {"duration":"持续时间", "cooldown":"冷却", "energyCost":"EN 消耗", "hpCost":"耐久消耗", "chargeTime":"准备时间"}[key], d[key])
	else: details.add_child(W.label(str(d.description)))
	for card in grid.get_children():
		for field in ["Column/Title", "Column/Value"]:
			var text: Label = card.get_node(field); text.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY; text.size_flags_horizontal = Control.SIZE_EXPAND_FILL; text.tooltip_text = text.text

func _binding_name(value) -> String:
	if value is Dictionary:
		var names: Array[String] = []
		for key in value:
			var ref := str(value[key])
			if key == "shield": names.append(str(model.get("shields", {}).get(ref, {}).get("name", "盾牌")))
			else: names.append(ref)
		return " / ".join(names)
	if value is Array: return " / ".join(value.map(func(v): return str(v)))
	var references := str(value).split(" / ")
	if references.size() > 1 and Array(references).all(func(ref): return "Shield" in str(ref)): return "盾牌限定（%d 种型号）" % references.size()
	var names: Array[String] = []
	for ref in references:
		var shield: Dictionary = model.get("shields", {}).get(ref,{})
		var name := str(shield.get("name", "盾牌")) if not shield.is_empty() else str(ref)
		if not name in names: names.append(name)
	return " / ".join(names)
func _weapon_stats(grid, w: Dictionary, entry: Dictionary):
	W.stat(grid, "伤害", w.get("damage", 0)); W.stat(grid, "DP", w.get("nativePayload", {}).get("DpDamage", 0))
	W.stat(grid, "绑定装备", _binding_name(Stats.menu_data().units.get(config.unit,{}).get("bindings", {}).get(w.id, "无")))
	W.stat(grid, "副武器同时开火", "主武器开火时禁止" if w.get("blockWhilePrimaryFiring", false) else "允许")
	W.stat(grid, "装备槽位", ("副武器 Q / C" if entry.key == "secondary_slots" else "主武器 %d" % (entry.place + 1)))
	var tuning: Dictionary = w.get("tuning", {})
	var melee: bool = not w.get("combos", []).is_empty()
	var speed := float(w.get("meleeSpeed" if melee else "shootingSpeed", 1.0))
	if melee: speed *= preload("res://scripts/core/unit_balance.gd").melee_speed_multiplier(model.unit)
	W.stat(grid, "格斗速度系数" if melee else "射击速度系数", W.number(speed) + "×")
	for pair in [["interval", "射击间隔"], ["range", "射程"], ["speed", "弹速"], ["reload", "换弹时间"]]:
		if tuning.has(pair[0]): W.stat(grid, pair[1], tuning[pair[0]])
	if w.get("energyMode", "") in ["heat","hybrid"]:
		for pair in [["perShot", "单发过热"], ["recovery", "过热恢复 / 秒"]]:
			if w.get("heat", {}).has(pair[0]): W.stat(grid, pair[1], str(w.heat[pair[0]]) + "%")
		var charged_heat = w.get("fullCharge", {}).get("heat", {}).get("perShot", w.get("heat", {}).get("fullCharge"))
		if charged_heat != null: W.stat(grid, "满蓄力过热", str(charged_heat) + "%")
	var capacity := preload("res://scripts/components/weapon_controller.gd").magazine_capacity(w)
	if capacity > 0:
		W.stat(grid, "弹匣容量", capacity); W.stat(grid, "备用弹药", preload("res://scripts/components/weapon_controller.gd").initial_reserve(w))
	var types := W.DAMAGE_TYPES
	for key in w.get("damageComponents", {}):
		if float(w.damageComponents[key]) > 0: W.stat(grid, "命中 · " + str(types.get(key, key)), w.damageComponents[key])
	for group in ["area", "charged"]:
		var damage: Dictionary = w.get("damageProfile", {}).get(group, {})
		var prefix := "范围" if group == "area" else "满蓄力"
		if damage.has("dp"): W.stat(grid, prefix + " DP", damage.dp)
		for key in damage.get("components", {}): W.stat(grid, prefix + " · " + str(types.get(key, key)), damage.components[key])
	var payload: Dictionary = w.get("nativePayload", {})
	if preload("res://scripts/core/weapon_distances.gd").outer(w) > 0: W.stat(grid, "爆炸范围", preload("res://scripts/core/weapon_distances.gd").outer(w))
	for pair in [["chargeSeconds", "蓄力时间"], ["lockSeconds", "锁定时间"], ["partBreakModifier", "部位破坏倍率"]]:
		if w.has(pair[0]): W.stat(grid, pair[1], w[pair[0]])
	if w.get("category", "") == "missile": W.stat(grid, "导弹耐久", w.get("projectile", {}).get("hp", 100))
	if w.get("type", "") == "melee":
		W.stat(grid, "格斗段数", maxi(1, w.get("combos", []).size()))
		W.stat(grid, "首段推进格斗提速", "+%s%%" % W.number(w.get("boostLungeSpeedPercent", 112.5 if w.has("meleeCharge") else 75)))
		W.stat(grid, "首段额外热量", w.get("boostLungeHeat", 25))
	for pair in [["lungeDistance", "突进距离"], ["lungeDuration", "突进时间"], ["halfAngleDegrees", "攻击半角"]]:
		if w.get("meleeMotion", {}).has(pair[0]): W.stat(grid, pair[1], w.meleeMotion[pair[0]])
	if w.get("counter", {}).get("enabled", false):
		W.stat(grid, "反击分支", w.counter.get("branch", "")); W.stat(grid, "反击伤害倍率", w.counter.get("damageMultiplier", 1))
		W.stat(grid, "反击架势", "左键发动 / 再次左键取消"); W.stat(grid, "受格斗伤害 / DP", "25% / 25%")
func select_kit(index: int):
	if index < 0 or index >= kit_ids.size(): return
	if Session.mastery_level(str(config.unit)) < 2 and kit_ids[index] != Session.default_kit_id(str(config.unit)): return
	if config.kit != kit_ids[index]: GameAudio.cue("kit")
	config.kit = kit_ids[index]
	for key in ["main_slots", "secondary_slots", "shield_id", "shield", "ai_preset"]: config.erase(key)
	chosen = 0; _save(); refresh(); refresh_roster()
func _refresh_mastery() -> void:
	var progress: Dictionary = Session.mastery_progress(str(config.unit))
	var bar: ProgressBar = $Main/Performance/Summary/Mastery/Column/Experience
	bar.max_value = 100
	bar.value = float(progress.fraction) * 100
	$Main/Performance/Summary/Mastery/Column/Title.text = "机体练度 Lv.%d" % progress.level
	$Main/Performance/Summary/Mastery/Column/Experience/Text.text = "MAX" if progress.level >= 5 else "%d / %d EXP" % [progress.current, progress.required]

func _open_paint() -> void:
	if config.is_empty() or not read_only_config.is_empty() or Session.mastery_level(str(config.unit)) < 5: return
	var layer := CanvasLayer.new()
	layer.layer = 90
	get_tree().root.add_child(layer)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.70)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(shade)
	var editor = preload("res://scripts/ui/paint_editor.gd").new()
	editor.config = config.duplicate(true)
	editor.hangar_index = _inventory_index()
	editor.paint_saved.connect(func():
		refresh()
		$Main/Performance/Top/Preview._apply_saved_paint())
	editor.switch_unit.connect(func(index):
		hangar_index = index
		roster_selection_changed.emit(index)
		chosen = 0
		refresh()
		highlight_roster()
		_open_paint())
	shade.add_child(editor)
	editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
func _confirm_sale() -> void:
	var index := _inventory_index()
	if index < 0 or index >= Session.hangar_units.size(): return
	var id := str(Session.hangar_units[index].unit)
	var price := Session.unit_purchase_price(id) / 4
	var dialog := ConfirmationDialog.new()
	dialog.name = "SellConfirmation"
	dialog.title = "确认出售单位"
	dialog.dialog_text = "出售 %s？
可获得 %d 资金。此操作会解除对应的编组配置。" % [str(Catalog.index.get(id, {}).get("name", id)), price]
	dialog.ok_button_text = "确认出售"
	dialog.cancel_button_text = "取消"
	add_child(dialog)
	dialog.confirmed.connect(func():
		var result: Dictionary = Session.sell_hangar_unit(index)
		if result.ok:
			hangar_index = mini(index, Session.hangar_units.size() - 1)
			roster_selection_changed.emit(hangar_index)
			refresh_roster()
			refresh()
			var credits = get_tree().root.find_child("Resource_credits", true, false)
			if credits: credits.text = str(Session.technology.resources.credits)
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()

func _save():
	if not read_only_config.is_empty(): return
	Session.save_profile()
	if LobbyClient.state == "connected" and not LobbyClient.room.is_empty(): LobbyClient.update_formation()
	if not Session.room.is_empty(): Session.room.ready = false
	configuration_changed.emit()

func _roster_label(text: String, font_size: int) -> Label:
	var label := Label.new(); label.text = text; label.tooltip_text = text; label.add_theme_font_size_override("font_size", font_size)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL; label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS; label.mouse_filter = Control.MOUSE_FILTER_IGNORE; return label
func _compact_width() -> void:
	if not read_only_config.is_empty(): $Main.custom_minimum_size.x = maxf(600,size.x); return
	# Keep details against the right edge; the inventory list receives the released width.
	$Main.custom_minimum_size.x = maxf(360, floorf((size.x - $Roster.custom_minimum_size.x - 8) * 0.74))

func _update_roster_columns() -> void:
	var rows: GridContainer = $Roster/Scroll/CenteredRows/Rows
	var width := 2 * preload("res://scripts/ui/inventory_unit_card.gd").CARD_WIDTH + rows.get_theme_constant("h_separation")
	var margins: float = $Roster/Scroll/CenteredRows/LeftSpace.custom_minimum_size.x + $Roster/Scroll/CenteredRows/RightSpace.custom_minimum_size.x
	rows.columns = 2 if $Roster/Scroll.size.x >= width + $Roster/Scroll.get_v_scroll_bar().get_combined_minimum_size().x + margins else 1
	_show_roster_rows($Roster/Scroll.scroll_vertical)

func _scroll_selected(index: int) -> void:
	var card = roster_buttons.get(index)
	if is_instance_valid(card) and card.get_meta("selected_unit", false) and $Roster/Scroll.is_ancestor_of(card):
		$Roster/Scroll.ensure_control_visible(card)
