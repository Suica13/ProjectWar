extends SceneTree
func _initialize():
 var image = Image.load_from_file("res://assets/maps/NEWCITY_01/terrain-1-3.webp")
 print("TERRAIN PIXELS ",image.get_size())
 quit()
