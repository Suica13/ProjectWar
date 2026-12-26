extends Node2D
## Abandoned City. Pixel coordinates refer to the intact 128px art.
## A strip is [first x, y, columns, pitch, pane width, pane height].
const WINDOWS := {
	"apartments":[[11,93,8,14,7,3],[11,102,8,14,7,3],[11,112,3,14,7,3],[82,112,3,14,7,3]],
	"tower":[[14,97,4,9,6,6],[82,97,4,9,6,6],[14,110,4,9,6,5],[82,110,4,9,6,5]],
	"commerce":[[12,89,16,6.5,5,4],[12,99,16,6.5,5,4],[22,51,11,8,6,5],[22,59,11,8,6,5]],
	"office_pair":[[12,95,8,6.5,5,4],[12,104,8,6.5,5,4],[75,99,6,7,5,5],[75,109,6,7,5,5],[80,45,5,6,4,6]],
	"courts":[[19,88,4,6.5,5,5],[83,88,4,6.5,5,5],[19,100,4,6.5,5,4],[83,100,4,6.5,5,4],[53,89,4,6.5,4,4],[19,111,4,6.5,5,4],[83,111,4,6.5,5,4]],
	"glass_tower":[[15,95,15,6.5,5,4],[15,104,15,6.5,5,4],[38,36,6,8,6,6],[38,51,6,8,6,6]],
	"telecom":[[15,92,12,8,6,4],[15,101,12,8,6,4],[15,110,4,8,6,4],[83,110,4,8,6,4]],
	"plaza":[[16,110,3,8,6,5],[51,111,4,7,5,5],[89,110,3,8,6,5]],
	"clinic":[[11,72,8,6.5,5,4],[11,81,8,6.5,5,4],[72,104,7,6.5,5,4],[72,113,7,6.5,5,4]],
	"warehouse":[[23,21,12,7,5,5],[23,64,12,7,5,5],[13,95,13,8,6,5]],
	"works":[[68,105,3,13,9,3]],
	"foundry":[[46,111,3,4,3,3],[100,111,3,4,3,3]],
	"station":[[55,24,1,0,6,10],[55,52,1,0,6,10],[65,65,1,0,6,10]]
}
# Incandescent service lamps on entrances and machinery. Non-residential
# sites without a glazed front only get these pools of emergency lighting.
const LAMPS := {
	"apartments":[64,107], "tower":[64,108], "commerce":[64,106],
	"office_pair":[37,109], "courts":[64,107], "glass_tower":[64,111],
	"telecom":[64,110], "plaza":[64,105], "clinic":[36,87],
	"warehouse":[76,103], "foundry":[80,108], "works":[30,103],
	"station":[56,100,72,100], "arena":[37,103,63,111,90,103],
	"hangar":[30,105,98,105], "bunker":[63,104],
	"radar":[64,87,98,33], "substation":[31,85,83,85], "storage":[53,92,74,92]
}

enum Power { OFF, STABLE, FAULT }
var fixtures:={}
var faults:={}

static func power(id:String) -> Power:
	var n:=posmod(hash(id),100)
	if n<44:return Power.OFF
	return Power.FAULT if n<64 else Power.STABLE

func setup(street,buildings:Array):
	use_parent_material=true
	for b in buildings:
		var id:String=b.buildingId
		var kind:String=b.file.get_file().get_basename()
		var state:=power(id)
		if state==Power.OFF or not LAMPS.has(kind):continue
		var lamp:=Node2D.new()
		lamp.use_parent_material=true
		lamp.position=Vector2(b.x,b.y)-Vector2(b.width,b.height)*0.5
		lamp.scale=Vector2(b.width,b.height)/128.0
		add_child(lamp)
		fixtures[id]=lamp
		var panes:=lit_windows(kind,hash("window/"+id))
		var sockets:Array[Vector2]=[]
		var points:Array=LAMPS[kind]
		for i in range(0,points.size(),2):
			sockets.append(Vector2(points[i],points[i+1]))
		if state==Power.FAULT:
			# Separate only the affected panes or service lights. The rest stay batched.
			var rng:=RandomNumberGenerator.new()
			rng.seed=hash("grid/"+id)
			var count:=clampi((panes.size()+sockets.size())/6,1,3)
			var period:=rng.randi_range(38,67)
			var phase:=rng.randi_range(0,period-1)
			faults[id]=[]
			for i in count:
				var bulb:=Node2D.new()
				bulb.use_parent_material=true
				lamp.add_child(bulb)
				if not panes.is_empty():
					connect_lights(street,bulb,kind,[panes.pop_at(rng.randi_range(0,panes.size()-1))],[])
				else:
					connect_lights(street,bulb,kind,[],[sockets.pop_at(rng.randi_range(0,sockets.size()-1))])
				# Offset the faults within a facade so two windows never dip together.
				faults[id].append({"bulb":bulb,"phase":phase+i*period/count,"period":period,"duration":rng.randi_range(5,10)})
		connect_lights(street,lamp,kind,panes,sockets)

func connect_lights(street,layer:Node2D,kind:String,panes:Array,sockets:Array):
	layer.draw.connect(paint.bind(street,layer,kind,panes,sockets))
	if not sockets.is_empty():
		var wash:Node2D=street.spill_layer(layer)
		wash.draw.connect(reflection.bind(street,wash,sockets))

func destroy(id:String):
	faults.erase(id)
	if fixtures.has(id):
		fixtures[id].free()
		fixtures.erase(id)

# Only change the cached light and its own glow. Never dim the whole facade.
func tick(elapsed:float):
	var step:=floori(elapsed*5.0)
	for group in faults.values():
		for channel in group:
			var t:=posmod(step+channel.phase,channel.period)
			var strength:=1.0
			if t==0 or t==3:strength=0.12
			elif t==1:strength=0.61
			elif t>=4 and t<channel.duration:strength=0.0
			var bulb:Node2D=channel.bulb
			if not is_equal_approx(bulb.modulate.a,strength):bulb.modulate.a=strength

func lit_windows(kind:String,window_seed:int) -> Array:
	var panes:=[]
	var rng:=RandomNumberGenerator.new()
	rng.seed=window_seed
	var warm:=rng.randf()<0.62
	for strip in WINDOWS.get(kind,[]):
		var lit:=false
		for i in int(strip[2]):
			# Adjacent panes often belong to the same room.
			if not lit or rng.randf()<0.68:lit=rng.randf()<0.28
			if not lit:continue
			var c:=Color("ffd28b") if warm!= (rng.randf()<0.18) else Color("a8d6ee")
			var rect:=Rect2(roundf(strip[0]+strip[3]*i),strip[1],strip[4],strip[5])
			var intensity:=rng.randf_range(0.38,0.78)
			panes.append({"rect":rect,"color":Color(c,intensity)})
	return panes

func paint(street,layer:Node2D,kind:String,panes:Array,sockets:Array):
	for pane in panes:
		street.solid(layer,pane.rect,pane.color)
		layer.draw_texture_rect(street.halo,pane.rect.grow(8),false,Color(pane.color,0.18*pane.color.a))
	for p in sockets:
		var color:=Color("ff9651") if kind in ["storage","radar","substation"] else Color("ffcf89")
		street.glow(layer,p,color,17,0.85,2.5)
		street.solid(layer,Rect2(p-Vector2(3,1),Vector2(6,2)),Color(color,0.76))

func reflection(street,layer:Node2D,sockets:Array):
	for p in sockets:
		layer.draw_texture_rect(street.halo,Rect2(p-Vector2(37,24),Vector2(74,62)),false,Color("ffb76d",0.12))
