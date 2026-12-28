extends RefCounted
## The map/legacy catalogue is broader than the player's build menu.
const INTERCEPT_RADIUS := 800.0
const WALL_HP := 60000
const TURRET_HP := 40000
const BASE_TURRET_HP := 80000
const BASE_DEPOT_HP := 200000
# Keep the radar on the right stick's east sector when the sixth option is available.
const BLUEPRINTS := ["mg_a","aa_a","sfs","radar","wall1h","depot"]
const SPACE_BLUEPRINTS := ["mg_a","aa_a","radar","wall1h","depot"]
const STROKE_COST := 20
const BUILD_STROKES := {"mg_a":15,"aa_a":15,"radar":10,"wall1h":5,"wall1v":5,"depot":30,"sfs":30}

static func buildable(kind) -> bool:
	return kind is String and BUILD_STROKES.has(kind)

static func cost(kind: String) -> int:
	return int(BUILD_STROKES.get(kind,0))*STROKE_COST

const RADAR := preload("res://assets/maps/pvp/Radar_1_A.png")
const SIGNAL := preload("res://assets/maps/pvp/Beacon_ACE_1.png")
const SIGNAL_BASE := preload("res://assets/maps/pvp/Beacon_ACE_0.png")
const DEPOT_LIGHT := preload("res://assets/maps/pvp/SupplyDepot_1_Light.png")
const STRUCTURES := {
	"depot":["补给站",100000,preload("res://assets/maps/pvp/SupplyDepot_1.png"),Vector2(160,140),Vector2.ZERO],
	"beacon":["ACE 信标",20000,SIGNAL,Vector2(46,83),Vector2(0,-4.6)],
	"sfs":["SFS 信标",40000,SIGNAL,Vector2(46,83),Vector2(0,-4.6)],
	"radar":["雷达",10000,RADAR,Vector2(77,89.6),Vector2(-0.7,-8.4)],
	"wall1h":["墙壁",WALL_HP,preload("res://assets/maps/pvp/Wall_T1_A.png"),Vector2(150,100),Vector2(0,-14)],
	"wall1v":["墙壁",WALL_HP,preload("res://assets/maps/pvp/Wall_T1_B.png"),Vector2(100,150),Vector2.ZERO],
	"wall2h":["横墙 T2",WALL_HP,preload("res://assets/maps/pvp/Wall_T2_A.png"),Vector2(150,100),Vector2(0,-14)],
	"wall2v":["竖墙 T2",WALL_HP,preload("res://assets/maps/pvp/Wall_T2_B.png"),Vector2(100,150),Vector2.ZERO]
}
# GW_BattleUniverse_Main/Units/Buildings/Turret/TypeA.
# Name, mount, durability, damage, DP, interval, range (MOD units), speed, beam tint.
const TOWERS := {
	"tower":["基地炮台","MG",BASE_TURRET_HP],
	"mg_a":["机枪炮塔","MG",TURRET_HP,550,50,0.15,600,75],
	"aa_a":["反迫击炮炮塔","AA",TURRET_HP,0,0,0.075,INTERCEPT_RADIUS,100],
	"cn_a":["加农","CN",TURRET_HP,10000,450,3.0,750,70],
	"ms_a":["导弹","MS",TURRET_HP,2500,75,0.2,750,50],
	"bm_a":["光束·粉","BM",TURRET_HP,5000,175,1.0,650,80,"Pink"],
	"bm_a_yellow":["光束·黄","BM",TURRET_HP,5000,175,1.0,650,80,"Yellow"],

	"orbit_bm_pink":["光束·粉","Space_BCN",TURRET_HP,5000,175,1.0,650,80,"Pink"],
	"orbit_bm":["光束·黄","Space_BCN",TURRET_HP,5000,175,1.0,650,80,"Yellow"],
	"orbit_mg_a":["机枪","Space_MG",TURRET_HP,800,50,0.15,700,75],
	"orbit_cn_a":["加农","Space_CN",TURRET_HP,10000,500,2.0,800,70],
	"orbit_ms_a":["导弹","Space_MS",TURRET_HP,2500,100,0.2,750,50]
}
# Pad, rotating assembly, barrel tip in forward/lateral pixels, optional top layer.
const ORBIT_PAD := preload("res://assets/maps/pvp/Turret_Space_Common_1.png")
const MOUNTS := {
	"MG":[preload("res://assets/maps/pvp/Turret_MG_1_A.png"),preload("res://assets/maps/pvp/Turret_MG_1_B.png"),Vector2(21.5,4)],
	"AA":[preload("res://assets/maps/pvp/Turret_AA_1_A.png"),preload("res://assets/maps/pvp/Turret_AA_1_B.png"),Vector2(13,5)],
	"BM":[preload("res://assets/maps/pvp/Turret_BM_1_A.png"),preload("res://assets/maps/pvp/Turret_BM_1_B.png"),Vector2(21.5,4)],
	"CN":[preload("res://assets/maps/pvp/Turret_CN_1_A.png"),preload("res://assets/maps/pvp/Turret_CN_1_B.png"),Vector2(28,0),preload("res://assets/maps/pvp/Turret_CN_1_C.png")],
	"MS":[preload("res://assets/maps/pvp/Turret_MS_1_A.png"),preload("res://assets/maps/pvp/Turret_MS_1_B.png"),Vector2(10,7)],
	"Space_BCN":[ORBIT_PAD,preload("res://assets/maps/pvp/Turret_Space_BCN_1.png"),Vector2(15,3.5)],
	"Space_MG":[ORBIT_PAD,preload("res://assets/maps/pvp/Turret_Space_MG_1.png"),Vector2(11,2)],
	"Space_CN":[ORBIT_PAD,preload("res://assets/maps/pvp/Turret_Space_CN_1.png"),Vector2(20,0)],
	"Space_MS":[ORBIT_PAD,preload("res://assets/maps/pvp/Turret_Space_MS_1.png"),Vector2(5,11)]
}

static func known(kind) -> bool:
	return kind is String and (STRUCTURES.has(kind) or TOWERS.has(kind))

# Battle COST is separate from the wrench resource price and build score.
static func combat_cost(kind:String) -> int:
	if kind == "tower": return 300
	if TOWERS.has(kind): return 200
	if kind.begins_with("wall"): return 50
	if kind == "radar": return 100
	if kind == "depot": return 500
	return 0

static func label(kind:String) -> String:
	return STRUCTURES[kind][0] if STRUCTURES.has(kind) else TOWERS[kind][0]

static func hp(kind:String) -> float:
	return STRUCTURES[kind][1] if STRUCTURES.has(kind) else TOWERS[kind][2]

static func footprint(kind:String) -> Vector2:
	match kind:
		# Inset the collision box slightly from the edge of the service platform.
		"depot": return Vector2(150,134)
		"wall1h","wall2h": return Vector2(125,72)
		"wall1v","wall2v": return Vector2(50,125)
		# The mast and dish occupy x=21..35, y=18..58 of the 55x64 sprite.
		# Keep antenna tips and transparent margins outside the solid footprint.
		"radar": return Vector2(19.6,56)
		"beacon","sfs": return Vector2(46,76)
		"cn_a": return Vector2(135,135)
	if kind.begins_with("orbit_"): return Vector2(115,79)
	return Vector2(84,84)

static func pad_ratio(model:String) -> float:
	return 1.0 if model.begins_with("Space_") else 2.0

static func pad_offset(model:String) -> Vector2:
	if model.begins_with("Space_"): return Vector2(0,-4.5)
	return Vector2.ZERO if model=="CN" else Vector2(0,0.5)

static func radar_base_offset() -> Vector2:
	# Pixel centre of the circular pedestal cap in Radar_1_A, before scaling.
	const BASE_CENTER := Vector2(30,41)
	var size: Vector2 = STRUCTURES.radar[3]
	var offset: Vector2 = STRUCTURES.radar[4]
	return offset + (BASE_CENTER / RADAR.get_size() - Vector2(0.5,0.5)) * size

static func draw_structure(canvas:CanvasItem, kind:String, point:Vector2, tint:Color, factor:float, online:=true):
	var spec:Array = STRUCTURES[kind]
	var size:Vector2 = spec[3]*factor
	var texture:Texture2D = SIGNAL_BASE if kind in ["beacon","sfs"] and not online else spec[2]
	var rect := Rect2(point+spec[4]*factor-size/2,size)
	canvas.draw_texture_rect(texture,rect,false,tint)
	if kind == "depot" and online: canvas.draw_texture_rect(DEPOT_LIGHT,rect,false,tint)
