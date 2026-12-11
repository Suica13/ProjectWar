extends RefCounted
static func fill_eras(picker: OptionButton):
	picker.add_item("全部年代"); picker.set_item_metadata(0, "")
	var values: Array = []
	for entry in Catalog.entries:
		for tag in entry.get("tags", []):
			if (str(tag).begins_with("00") or str(tag).begins_with("UC")) and not tag in values: values.append(tag)
	values.sort()
	for value in values: picker.add_item(str(value)); picker.set_item_metadata(picker.item_count - 1, str(value))
static func matches_era(entry: Dictionary, picker: OptionButton) -> bool:
	return picker.selected == 0 or str(picker.get_selected_metadata()) in entry.get("tags", [])
static func matches_terrain(adaptability: Dictionary, index: int) -> bool:
	var ground := float(adaptability.get("ground",0)) >= 90 or float(adaptability.get("air",0)) >= 90
	var space := float(adaptability.get("space",0)) >= 90
	return index == 0 or index == 1 and ground or index == 2 and space or index == 3 and ground and space
