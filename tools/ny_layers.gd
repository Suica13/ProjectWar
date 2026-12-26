extends SceneTree
## Extract the independent sheets. Never rewrite the legacy canal or the live TMX.
const SRC := "res://maps/PVP_NY_1/"
const OUT := SRC+"layers/PVP_NY_1_"
const BLOCKS := [22,1,0,23, 16,17,18,2, 21,3,19,20, 4,5,4,5]
var failed := false

func require(ok:bool, label:String):
	if not ok and not failed:
		push_error(label)
		failed=true

func publish(sheet:Image, role:String):
	var file:=OUT+role+".png"
	if "--write" in OS.get_cmdline_user_args():
		require(sheet.save_png(file)==OK,file)
	else:
		var existing:=Image.load_from_file(file)
		require(existing!=null and existing.get_data()==sheet.get_data(),file+" stale")

func water_tiles(src:Image) -> Image:
	var water:=Image.create(384,128,false,Image.FORMAT_RGBA8)
	var sea:=src.get_region(Rect2i(0,384,128,128))
	# Use offset ripples in the interior only. All nine combinations share edges.
	for i in 3:
		for y in 128:
			for x in 128:
				var c:=sea.get_pixel(x,y)
				if i>0:
					var edge:=mini(mini(x,127-x),mini(y,127-y))
					c=c.lerp(sea.get_pixel((x+43*i)%128,(y+31*i)%128),smoothstep(2,14,edge))
				water.set_pixel(128*i+x,y,c)
	return water

func banks(src:Image) -> Image:
	# Crop the retaining wall, leaving pavement and water to the underlying layers.
	var result:=Image.create(128,128,false,Image.FORMAT_RGBA8)
	for i in 16:
		var block:int=BLOCKS[i]
		var origin:=Vector2i(block%4,block/4)*128
		for y in 32:
			for x in 32:
				var u:=roundi((x-15.5)*1.25+63.5)
				var v:=roundi((y-15.5)*1.25+63.5)
				# Align the last wall pixel with the wet tile edge on the land side.
				var east:=i in [1,6,7,8,9]
				var west:=i in [3,4,5,10,11]
				var north:=i in [0,5,6,8,11]
				var south:=i in [2,4,7,9,10]
				if east:u=80-roundi((31-x)*1.25)
				if west:u=47+roundi(x*1.25)
				if north:v=47+roundi(y*1.25)
				if south:v=80-roundi((31-y)*1.25)
				var dx:=u-64 if i%4<2 else 63-u
				var dy:=63-v if i%4 in [0,3] else v-64
				var depth:int
				if i<4:depth=[63-v,u-64,v-64,63-u][i]
				elif i<8:depth=maxi(-1-dx,-1-dy)
				elif i<12:depth=mini(dx,dy)
				else:
					u=x+48
					v=y+48 if i<14 else 79-y
					depth=u-v if block==4 else 127-u-v
					if depth < -10 or depth > 3:continue
				if depth < -11 or depth>16:continue
				var color:=src.get_pixelv(origin+Vector2i(u,v))
				if color.b-color.r>0.055:continue
				result.set_pixel(i%4*32+x,i/4*32+y,color)
	return result

func rails(src:Image) -> Image:
	var sheet:=Image.create(384,256,false,Image.FORMAT_RGBA8)
	for part in 3:
		var start:int=[128,0,256][part]
		for x in 128:
			var top:=37
			var bottom:=87
			while top>22 and src.get_pixel(start+x,256+top).a<0.5:top-=1
			while bottom<116 and src.get_pixel(start+x,256+bottom).a<0.5:bottom+=1
			require(top>=23 and bottom<=115,"missing railing")
			# Move the two rails just outside the standard 64px passage.
			for y in range(23,116):
				if y>top and y<bottom:continue
				var dst:=31+y-top if y<=top else 96+y-bottom
				var color:=src.get_pixel(start+x,256+y)
				sheet.set_pixel(part*128+x,dst,color)
				sheet.set_pixel(part*128+dst,128+x,color)
	# Use the repeat's first column at the structural joints.
	for i in 128:
		for col in [127,255,256]:
			sheet.set_pixel(col,i,sheet.get_pixel(128,i))
			sheet.set_pixel(col/128*128+i,128+col%128,sheet.get_pixel(128+i,128))
	return sheet

func _initialize():
	var canal:=Image.load_from_file(SRC+"canal.png")
	var roads:=Image.load_from_file(SRC+"roads.png")
	canal.convert(Image.FORMAT_RGBA8)
	roads.convert(Image.FORMAT_RGBA8)
	var deck:=Image.create(256,128,false,Image.FORMAT_RGBA8)
	deck.blit_rect(roads,Rect2i(0,32,128,64),Vector2i(0,32))
	deck.blit_rect(roads,Rect2i(160,0,64,128),Vector2i(160,0))
	var water:=water_tiles(canal)
	var shore:=banks(canal)
	var bridges:=rails(canal)
	for i in 128:
		for n in 3:
			var x:=128*n
			require(water.get_pixel(x,i)==water.get_pixel(127,i) and water.get_pixel(x+127,i)==water.get_pixel(0,i),"water column")
			require(water.get_pixel(x+i,0)==water.get_pixel(i,127) and water.get_pixel(x+i,127)==water.get_pixel(i,0),"water row")
			for j in [31,96]:
				require(bridges.get_pixel(x+i,j).a>0.3 and bridges.get_pixel(x+j,i+128).a>0.3,"rail gap")
			for j in range(32,96):
				require(bridges.get_pixel(x+i,j).a==0 and bridges.get_pixel(x+j,i+128).a==0,"blocked deck")
				require(deck.get_pixel(i,j).a==1 and deck.get_pixel(128+j,i).a==1,"transparent deck")
	if not failed:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SRC+"layers"))
		publish(water,"water")
		publish(shore,"shore")
		publish(bridges,"bridges")
		publish(deck,"deck")
	print("NY layers ", "FAIL" if failed else "OK")
	quit(int(failed))
