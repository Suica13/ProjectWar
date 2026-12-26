extends RefCounted
## Source-space anchors for the broken side and the foot of the surviving facade.
## Keep scattered pieces below actors and out of the collision / navigation layers.
const DUST := preload("res://shaders/combat_falloff.tres")
const CHIPS := preload("res://assets/maps/PVP_NY_1/PVP_NY_1_debris.png")
const PREFIX := "maps/PVP_NY_1/"
const BREACH := {
	"apartments":Vector2(11,74), "office_pair":Vector2(11,89),
	"commerce":Vector2(117,57), "courts":Vector2(117,92),
	"tower":Vector2(117,83), "glass_tower":Vector2(117,51),
	"telecom":Vector2(32,32), "plaza":Vector2(11,77),
	"clinic":Vector2(112,89), "warehouse":Vector2(109,54),
	"station":Vector2(100,68), "hangar":Vector2(92,51),
	"foundry":Vector2(116,68), "works":Vector2(116,78),
	"bunker":Vector2(112,55), "arena":Vector2(110,52),
	"radar":Vector2(110,52), "storage":Vector2(108,62),
	"substation":Vector2(110,52)
}

static func dress(sprite:Sprite2D, file:String, id:String) -> bool:
	if not file.begins_with(PREFIX):return false
	var kind:=file.get_file().trim_suffix("-ruin.png")
	if not BREACH.has(kind):return false
	# A light coating of dust tones down bright surviving roofs. The additional
	# commands share the sprite's snow material and cached draw list.
	sprite.self_modulate=Color(0.91,0.90,0.88,0.96)
	sprite.draw.connect(draw.bind(sprite,kind,hash(id)))
	sprite.queue_redraw()
	return true

static func pile(sprite:Sprite2D, base:Vector2, width:float, angle:float, row:int, flip:bool):
	var ratio:=width/128.0
	sprite.draw_set_transform(base-Vector2(64,64),angle,Vector2(-ratio if flip else ratio,ratio))
	var uv:=Rect2(0,row*32,128,32)
	var dest:=Rect2(-64,-27,128,32)
	sprite.draw_texture_rect_region(CHIPS,Rect2(dest.position+Vector2(1,3),dest.size),uv,Color(0.09,0.07,0.06,0.42))
	sprite.draw_texture_rect_region(CHIPS,dest,uv)

static func dust(sprite:Sprite2D, center:Vector2, size:Vector2, strength:float):
	sprite.draw_texture_rect(DUST,Rect2(center-Vector2(64,64)-size*0.5,size),false,Color(0.14,0.115,0.095,strength))

static func draw(sprite:Sprite2D, kind:String, seed_value:int):
	var rng:=RandomNumberGenerator.new()
	rng.seed=seed_value
	var gap:Vector2=BREACH[kind]
	var side:float=-1.0 if gap.x<64 else 1.0
	var bottom:=112 if kind=="storage" else 121
	var low:=kind in ["arena","radar","bunker","storage","substation"]
	# Split the straight base line with a broken sill and loose stones.
	var x:=64.0+side*rng.randf_range(9,19)
	dust(sprite,Vector2(64,bottom-4),Vector2(148,39),0.36)
	dust(sprite,Vector2(x,bottom-6),Vector2(92,59),0.24)
	dust(sprite,gap,Vector2(52,82),0.39)
	pile(sprite,Vector2(64-side*24,bottom+1),78,-side*0.055,3,rng.randf()<0.5)
	pile(sprite,Vector2(x,bottom+1),rng.randf_range(58,74) if low else rng.randf_range(93,107),rng.randf_range(-0.05,0.05),rng.randi_range(0,2),side<0)
	# Most masonry falls at the fracture. Avoid repeating a border on all sides.
	var angle:float=-0.5*PI*side
	if kind=="telecom":angle=PI
	if low:angle-=0.28*side
	angle+=rng.randf_range(-0.28,0.28)
	pile(sprite,gap+Vector2(0,4).rotated(angle),rng.randf_range(54,73),angle,0,rng.randf()<0.5)
	pile(sprite,Vector2(x+side*7,bottom+7),61,side*0.11,3,false)
	sprite.draw_set_transform(Vector2.ZERO)
