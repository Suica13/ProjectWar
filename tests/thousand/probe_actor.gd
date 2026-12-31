extends WarCombatActor
## Optional instrumentation for --probe only. Delegate to the production methods;
## leave the two team prototypes unchanged. All meters are inclusive.
var meters: Dictionary

class Drive extends "res://scripts/components/unit_motor.gd":
	var meters: Dictionary
	func step(delta: float) -> void:
		var start := Time.get_ticks_usec()
		super.step(delta)
		meters.motor += Time.get_ticks_usec() - start

class Guns extends "res://scripts/components/weapon_controller.gd":
	var meters: Dictionary
	func step(delta: float) -> void:
		var start := Time.get_ticks_usec()
		super.step(delta)
		meters.weapons += Time.get_ticks_usec() - start

class Actions extends "res://scripts/components/unit_abilities.gd":
	var meters: Dictionary
	func step(delta: float) -> void:
		var start := Time.get_ticks_usec()
		super.step(delta)
		meters.abilities += Time.get_ticks_usec() - start

class RigDisplay extends "res://scripts/gm_visual.gd":
	var meters: Dictionary
	func advance_animation(delta: float) -> void:
		var start := Time.get_ticks_usec()
		super.advance_animation(delta)
		meters.animation_clock += Time.get_ticks_usec() - start
	func _process(delta: float) -> void:
		var start := Time.get_ticks_usec()
		super._process(delta)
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
	if not (motor is Drive):
		var drive := Drive.new()
		_swap(motor, drive)
		motor = drive
		var guns := Guns.new()
		_swap(arsenal, guns)
		arsenal = guns
		var actions := Actions.new()
		_swap(abilities, actions)
		abilities = actions
		var display := RigDisplay.new()
		display.model = visual.model
		_swap(visual, display)
		visual = display
	super.configure(loadout, draft)

func _process(delta: float) -> void:
	var start := Time.get_ticks_usec()
	super._process(delta)
	meters.plates += Time.get_ticks_usec() - start
