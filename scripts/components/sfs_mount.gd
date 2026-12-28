extends Sprite2D
## Attached to the rider, below its rig. The same motion and fog interpolation
## applies to the two layers without a second replicated moving actor.
var rider:WarCombatActor

func _ready() -> void:
	rider = get_parent()
	var unit := rider.sfs_unit
	var body:Dictionary = unit.layers[0]
	texture = load(unit.materials.textures[body.texture])
	texture_filter = TEXTURE_FILTER_NEAREST
	z_index = rider.UnitEnvironment.SFS_DECK_Z
	_process(0)

# The MS is the simulation origin. Invert the attachment in the aircraft's
# forward/right frame, before rotating the nose-up texture. Height is screen Y.
static func platform_frame(actor:WarCombatActor) -> Transform2D:
	var seat:Dictionary = actor.sfs_unit.hangars[0].offset
	var frame := Transform2D(actor.facing,actor.visual.scale,0.0,actor.visual.position + Vector2.DOWN * float(seat.height))
	frame.origin = frame * Vector2(-float(seat.y),-float(seat.x))
	return frame

func _process(_delta:float) -> void:
	visible = not rider.sfs_unit.is_empty() and rider.hp > 0 and not rider.fog_hidden and rider.visual.visible
	if not visible: return
	transform = platform_frame(rider) * Transform2D(PI/2,Vector2.ONE * float(rider.sfs_unit.layers[0].scale),0,Vector2.ZERO)
	modulate = rider.visual.modulate
