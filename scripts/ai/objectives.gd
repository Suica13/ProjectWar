extends RefCounted
const Perception = preload("res://scripts/ai/perception.gd")

static func choose(world, actor: WarCombatActor) -> Dictionary:
	return Perception.director.objective(actor.state_kernel, actor.spawn_index, Vector2(Session.city.width, Session.city.height),
		world.city, Session.city.bases, world.control_points)
