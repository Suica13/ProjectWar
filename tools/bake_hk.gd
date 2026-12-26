extends SceneTree
## Offline native-resolution terrain bake. The 2px halo avoids seams at fractional zoom.
func _initialize():
	var m=JSON.parse_string(FileAccess.get_file_as_string("res://data/maps/NEWCITY_01.json"))
	var sheet:=Image.load_from_file("res://maps/HK_CITY/HK_CITY_legacy.png")
	assert(sheet.get_size()==Vector2i(200,200))
	sheet.convert(Image.FORMAT_RGBA8)
	var ground:=Image.create(2400,1500,false,Image.FORMAT_RGBA8)
	for layer in m.layers:
		for i in layer.tiles.size():
			var tile:=int(layer.tiles[i])-1
			if tile<0:continue
			ground.blit_rect(sheet,Rect2i(tile%20*10,tile/20*10,10,10),Vector2i(i%240*10,i/240*10))
	var directory:="res://assets/maps/HK_CITY/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	assert(sheet.save_png(directory+"HK_CITY_legacy.png")==OK)
	for chunk in m.terrainChunks:
		var page:=Image.create(1204,754,false,Image.FORMAT_RGBA8)
		page.blit_rect(ground,Rect2i(chunk.x/4-2,chunk.y/4-2,1204,754),Vector2i.ZERO)
		assert(page.save_png("res://assets/"+chunk.file)==OK)
	print("HK 4 PAGES READY")
	quit()

