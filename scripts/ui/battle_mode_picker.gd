extends GridContainer

signal selection_changed
const Modes := preload("res://scripts/core/battle_modes.gd")

var selected_path: Array = Modes.DEFAULT.duplicate()
var active_path: Array = []
var supports_breakthrough := true
@onready var selectors: Array[OptionButton] = [$Primary, $Secondary, $Submode]

func _ready() -> void:
	for level in selectors.size():
		selectors[level].item_selected.connect(_select.bind(level))
	project({}, true)

func project(rules: Dictionary, editable: bool, supports := true) -> void:
	var path := Modes.from_room(rules)
	# Routine lobby refreshes must not close an open list or reset a preview.
	if supports != supports_breakthrough or path != active_path or (not editable and selected_path != path):
		supports_breakthrough = supports
		active_path = path
		selected_path = path.duplicate()
		_rebuild(0)
	for button in selectors:
		button.disabled = not editable

func available() -> bool:
	return selected_path[1] == "battlefield" and selected_path[2] in Modes.PLAYABLE and (selected_path[2] != "breakthrough" or supports_breakthrough)

func _select(index: int, level: int) -> void:
	var button := selectors[level]
	if button.disabled or index < 0 or index >= button.item_count or button.is_item_disabled(index): return
	var key: String = button.get_item_metadata(index)
	if selected_path[level] == key: return
	selected_path[level] = key
	_rebuild(level + 1)
	selection_changed.emit()

func _rebuild(start: int) -> void:
	for level in range(start, selectors.size()):
		var options: Array
		match level:
			0: options = Modes.TREE.keys()
			1: options = Modes.TREE[selected_path[0]].keys()
			2: options = Modes.TREE[selected_path[0]][selected_path[1]]
		if selected_path[level] not in options: selected_path[level] = options[0]
		var button := selectors[level]
		button.clear()
		for key in options:
			var caption: String = Modes.LABELS[key]
			if key in ["mission", "frontline"]: caption = tr("%s（预留）") % tr(caption)
			button.add_item(caption)
			button.set_item_metadata(button.item_count - 1, key)
			if key == "breakthrough" and not supports_breakthrough:
				button.set_item_text(button.item_count-1, tr("战线推进（需更新服务端）"))
				button.set_item_disabled(button.item_count-1, true)
		button.select(options.find(selected_path[level]))
