extends "res://scripts/battle_screen.gd"
var process_usec := 0
func _input(_event: InputEvent) -> void:
 pass
func _process(delta: float) -> void:
 # Godot calls inherited _notification methods too. Resume focus pauses here.
 if world != null and not world.ended and intro_remaining<=0 and (not deploying or not first_deployment):
  world.suspended=false
  message_panel.hide()
 var begin := Time.get_ticks_usec()
 super._process(delta)
 process_usec = Time.get_ticks_usec()-begin

# A live cursor changes the player aim, facing and camera even with _input
# disabled. Keep benchmark inputs deterministic without moving the OS cursor.
func _aim_world_position() -> Vector2:
 return world.player.position + Vector2.RIGHT * 600.0

func aim_screen_position() -> Vector2:
 return get_viewport_rect().size * 0.5
