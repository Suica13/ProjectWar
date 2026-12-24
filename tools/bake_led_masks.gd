extends SceneTree
const Detector = preload("res://scripts/developer/led_detector.gd")
const Paints = preload("res://scripts/network/unit_paints.gd")
func _initialize():
	call_deferred("run")

func run():
	var paths := {}
	for unit in root.get_node("Catalog").index:
		paths.merge(Paints.unit_art(unit))
	var masks := {}
	for path in paths:
		if not Detector.eligible(path): continue
		var image := Paints.original(path)
		var points := Detector.detect(path,image)
		if points.is_empty(): continue
		masks[path] = [image.get_width(),image.get_height(),points]
		print("MASK ",path," ",points)
	print("LED ",masks.size()," / ",paths.size())
	var store = preload("res://scripts/rendering/led_masks.gd")
	var status := store.write(store.BAKED,masks)
	if status != OK: push_error(error_string(status))
	quit(status)
