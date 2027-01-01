extends WarCombatActor
## Optional instrumentation for --probe only. Delegate to the production methods;
## leave the two team prototypes unchanged. All meters are inclusive.
var meters: Dictionary

class RigDisplay extends "res://scripts/gm_visual.gd":
	var meters: Dictionary
	func _commit_pose(advanced: bool) -> void:
		var start := Time.get_ticks_usec()
		super._commit_pose(advanced)
		meters.pose_submit += Time.get_ticks_usec() - start

func _swap(old: Node, measured) -> void:
	var slot_name := old.name
	var order := old.get_index()
	old.free()
	measured.name = slot_name
	measured.meters = meters
	measured.actor = self
	add_child(measured)
	move_child(measured, order)

# configure() is called after the components have entered the scene, before
# the first loadout is initialized. Reuse the actor's normal configuration.
func configure(loadout: Dictionary, draft: Dictionary = {}) -> void:
	if not (visual is RigDisplay):
		state_kernel.probe = true
		var display := RigDisplay.new()
		display.model = visual.model
		_swap(visual, display)
		visual = display
	super.configure(loadout, draft)

func _refresh_plate(health_changed: bool) -> void:
	var start := Time.get_ticks_usec()
	super._refresh_plate(health_changed)
	meters.plates += Time.get_ticks_usec() - start
