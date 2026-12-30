extends Button

const Widgets = preload("res://scripts/ui/menu_widgets.gd")
@onready var portrait: TextureRect = $Margin/Row/Icon
@onready var info = $Margin/Row/Info
@onready var status: Label = $Status
var cost_label: Label
var cooldown_label: Label
var blocked := ""
var last_seconds := -1
var over_budget := false

func _ready() -> void:
	var normal = Widgets.frame("ListPanel")
	var selected = Widgets.frame("SelectedPanel")
	for state in ["normal", "disabled"]: add_theme_stylebox_override(state, normal)
	for state in ["pressed", "hover_pressed"]: add_theme_stylebox_override(state, selected)
	var shade := StyleBoxFlat.new()
	shade.bg_color = Color(0.02, 0.045, 0.08, 0.82)
	status.add_theme_stylebox_override("normal", shade)
	preload("res://scripts/ui/unit_portrait_frame.gd").apply(portrait)
	info.get_node("Equipment").custom_minimum_size.y = 24
	cost_label = Widgets.value_tag(info.get_node("Stats"), "", "COST", 12, "res://assets/ui/resources/unit_cost.svg")
	cooldown_label = Widgets.value_tag(info.get_node("Stats"), "", "CD", 12, "res://assets/ui/resources/respawn_time.svg")

func set_empty() -> void:
	disabled = true
	focus_mode = Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	$Margin.hide()
	status.hide()
	self_modulate.a = 0.42

func configure(config: Dictionary, entry: Dictionary, index: int, fee: int) -> void:
	var model := Session.model(config)
	portrait.texture = load(str(model.unit.materials.icon)) if entry.enabled else null
	info.get_node("Heading/Name").text = model.unit.name if entry.enabled else "未编入"
	info.get_node("Equipment").text = str(model.get("kit_name", model.kit))
	cost_label.text = str(fee)
	cooldown_label.text = tr("%d 秒") % int(entry.get("repair_seconds",int(model.cost) / 5))
	info.get_node("Heading/Number").text = "%02d" % (index + 1 if index < Session.PERSONAL_SLOTS else index + 1 - Session.PERSONAL_SLOTS)
	var reasons: Array[String] = []
	if not entry.allowed:
		for reason in entry.reasons:
			if reason != "formation" or entry.budget_disabled:
				reasons.append(Session.formation_reason_text(reason, entry))
	blocked = " / ".join(reasons) if entry.enabled else tr("未编入")
	$Margin.visible = entry.enabled
	tooltip_text = blocked if not blocked.is_empty() else "%s · %s" % [tr(model.unit.name), tr(info.get_node("Equipment").text)]
	last_seconds = -1

func refresh(selected: bool, locked: bool, remaining: float, lost: bool, unaffordable := false) -> void:
	disabled = unaffordable or locked or not blocked.is_empty() or remaining > 0 or lost
	set_pressed_no_signal(selected)
	var seconds := ceili(maxf(0.0, remaining))
	if seconds == last_seconds and over_budget == unaffordable: return
	last_seconds = seconds
	over_budget = unaffordable
	status.text = tr("已损毁") if lost else blocked if not blocked.is_empty() else tr("再出击 %.0f秒") % seconds if seconds > 0 else tr("预算不足") if over_budget else ""
	status.visible = not status.text.is_empty()
