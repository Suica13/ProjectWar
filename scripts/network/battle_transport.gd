class_name BattleTransport
extends Node
## Replace this adapter for an online match; it never owns combat simulation.
signal command_received(actor_id: int, sequence: int, command: Dictionary)
signal snapshot_received(snapshot: Dictionary)
signal disconnected(reason: String)
func submit_command(_actor_id: int, _command: Dictionary) -> bool:
	return false
func request_snapshot() -> void:
	pass