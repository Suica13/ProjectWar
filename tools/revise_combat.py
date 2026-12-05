from pathlib import Path
def edit(f,a,b):
 p=Path(f);s=p.read_text(encoding='utf-8-sig');assert a in s,(f,a[:60]);p.write_text(s.replace(a,b),encoding='utf-8')
edit('scripts/combat_actor.gd','render_accumulator >= 1.0 / (20.0 if Session.settings.graphicsQuality == "performance" else 30.0)','render_accumulator >= 1.0 / 60.0 - 0.00001')
edit('scripts/components/unit_health.gd','if actor.dp >= maximum:', 'if actor.dp >= maximum and not knocked_down and protection <= 0:')
edit('scripts/components/unit_health.gd','if float(weapon.get("statusStun", 0)) > 0:', 'if float(weapon.get("statusStun", 0)) > 0 and actor.stun_remaining <= 0 and protection <= 0:')
edit('scripts/components/unit_health.gd','if was_stunned and actor.stun_remaining == 0:\n\t\tactor.visual.state_clip = ""','if was_stunned and actor.stun_remaining == 0:\n\t\tactor.dp = 0; dp_delay = 0; knocked_down = false\n\t\tactor.visual.state_clip = ""')
edit('scripts/components/unit_health.gd','if dp_delay == 0:', 'if dp_delay == 0 and actor.stun_remaining <= 0:')
edit('scripts/components/unit_motor.gd','and capacity > 0 and actor.stun_remaining <= 0:', 'and capacity > 0 and not tank and actor.stun_remaining <= 0 and not actor.arsenal.action_locked():')
edit('scripts/components/unit_motor.gd','if not actor.order_boost or actor.stun_remaining > 0:', 'if not actor.order_boost or actor.stun_remaining > 0 or actor.arsenal.action_locked():')
edit('scripts/components/unit_motor.gd','if actor.arsenal.channel_remaining > 0:', 'if actor.arsenal.action_locked():')
edit('scripts/components/unit_motor.gd','var acceleration := speed / maxf(0.05, float(vehicle.get("inertia", mobility.get("moveAccelerationTime", 0.1))))\n\tactor.velocity = actor.velocity.move_toward(target_velocity, maxf(500, acceleration) * delta)', '''var driving := direction.length_squared() > 0.001 or actor.boosting
	var tau := float(vehicle.get("inertia", (0.38 if driving else 0.65) if hover else (0.12 if driving else 0.18)))
	if vehicle.get("type", "") == "aircraft": tau *= 1.5
	elif actor.abilities.flying and vehicle.get("type", "") != "ship": tau *= 1.25
	actor.velocity = actor.velocity.lerp(target_velocity, 1 - exp(-delta / maxf(0.025, tau)))
	if actor.arsenal.action_locked(): actor.velocity = Vector2.ZERO
	if not driving and actor.velocity.length() < 0.5: actor.velocity = Vector2.ZERO''')
edit('scripts/components/unit_motor.gd','else:\n\t\tfoot_clock = 0\n\t\tif previous and not actor.boosting: actor.feedback.emit(actor, "landing", {})','else:\n\t\tfoot_clock = 0\n\tif previous and not actor.boosting: actor.feedback.emit(actor, "landing", {})')
edit('scripts/components/weapon_controller.gd','func switch_to(index: int) -> void:\n', 'func action_locked() -> bool:\n\treturn channel_remaining > 0 or not special_stage.is_empty() or not actor.clash.is_empty()\nfunc switch_to(index: int) -> void:\n\tif action_locked() or actor.stun_remaining > 0: return\n')
edit('scripts/components/weapon_controller.gd','func reload_weapon(index: int = -1) -> void:\n','func reload_weapon(index: int = -1) -> void:\n\tif action_locked(): return\n')
edit('scripts/components/weapon_controller.gd','func cycle_secondary() -> void:\n','func cycle_secondary() -> void:\n\tif action_locked() or actor.stun_remaining > 0: return\n')
# Block commands at the authoritative boundary, while allowing clash taps.
edit('scripts/battle_world.gd','var movement: Vector2 = command.get("move", Vector2.ZERO)','''if actor.arsenal.action_locked():
		actor.order_move = Vector2.ZERO; actor.order_boost = false; actor.order_guard = false
		actor.order_secondary = false; actor.order_system = false; actor.order_flight = false; actor.order_transform = false
		actor.order_fire = command.get("fire", false) if not actor.clash.is_empty() else false
		return
	var movement: Vector2 = command.get("move", Vector2.ZERO)''')
edit('scripts/battle_world.gd','var offset := Vector2((index % 5) * 140 - 280, (index / 5) * 140 - 630)\n\tvar cell: Vector2i = city.open_cell(spawn_origins[team] + offset)', '''var bases: Array = Session.city.bases.filter(func(base): return int(base.owner) == team)
	var ordinal := maxi(0, index - (1 if team == int(Session.room.get("player_team", 0)) else 0))
	var base: Dictionary = bases[ordinal % bases.size()]
	var rank := ordinal / bases.size()
	var offset := Vector2(280 if team == 0 else -280, (rank % 7) * 90 - 270)
	offset.x += (rank / 7) * (90 if team == 0 else -90)
	var cell: Vector2i = city.open_cell(Vector2(base.x, base.y) + offset)''')
edit('scripts/battle_world.gd','gauge[team] = maxf(0, float(gauge[team]) - float(damage)); score_changed.emit()', 'gauge[team] = maxf(0, float(gauge[team]) - float(damage)); score_changed.emit()\n\t\tcombat_event.emit(_attacker, "baseScore", {"score": damage})')
edit('scripts/battle_world.gd','kills += 1','kills += 1\n\tcombat_event.emit(_attacker, "killScore", {"score": Session.loadout_cost(actor.config), "name": actor.model.unit.name})')
# a single static atlas is shared by every map view; sprites must be rendered as well as terrain.
edit('scripts/city_map.gd','sprite.region_rect = Rect2(padding, padding, chunk.width, chunk.height)','sprite.region_rect = Rect2(padding, padding, chunk.width, chunk.height)\n\t\tsprite.region_filter_clip_enabled = true')
