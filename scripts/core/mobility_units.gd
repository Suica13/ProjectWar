extends RefCounted
# Original MOD BattleUnitCore UI multiplies base speed/turn values by 100.
const PANEL_POINTS_PER_SOURCE_UNIT := 100.0
# Preserve this game's spatial/time conversion; these are not balance bonuses.
const WORLD_SPEED_PER_SOURCE_UNIT := 240.0
const RADIANS_PER_SOURCE_TURN_UNIT := 1.0
static func panel(unit: Dictionary) -> bool:
 return unit.get("mobility", {}).get("units", "") == "mod_panel"
static func speed_scale(unit: Dictionary) -> float:
 return WORLD_SPEED_PER_SOURCE_UNIT / PANEL_POINTS_PER_SOURCE_UNIT if panel(unit) else float(unit.get("mobility", {}).get("worldScale", WORLD_SPEED_PER_SOURCE_UNIT))
static func speed(unit: Dictionary, prefix: String) -> float:
 var fallback := float(unit.get("sourceStats", {}).get("walkSpeed" if prefix == "move" else "boostSpeed", 0.65 if prefix == "move" else 1.4))
 if panel(unit): fallback *= PANEL_POINTS_PER_SOURCE_UNIT
 return float(unit.get("mobility", {}).get(prefix + "Speed", fallback)) * speed_scale(unit)
static func turn_degrees(unit: Dictionary, prefix: String) -> float:
 var fallback := float(unit.get("sourceStats", {}).get("turnSpeed", 1.0))
 if panel(unit):
  return rad_to_deg(float(unit.mobility.get(prefix + "RotateSpeed", fallback * PANEL_POINTS_PER_SOURCE_UNIT)) / PANEL_POINTS_PER_SOURCE_UNIT * RADIANS_PER_SOURCE_TURN_UNIT)
 return float(unit.get("mobility", {}).get(prefix + "RotateSpeed", rad_to_deg(fallback)))
static func panel_speed(world_speed: float) -> float:
 return world_speed / WORLD_SPEED_PER_SOURCE_UNIT * PANEL_POINTS_PER_SOURCE_UNIT
static func panel_turn(degrees: float) -> float:
 return deg_to_rad(degrees) / RADIANS_PER_SOURCE_TURN_UNIT * PANEL_POINTS_PER_SOURCE_UNIT

# Equipment modifiers are authored in the same panel points as base attributes.
static func equipment_speed_delta(unit:Dictionary)->float:
 return float(unit.get("equipmentBoostSpeedPenalty",0)) * WORLD_SPEED_PER_SOURCE_UNIT / PANEL_POINTS_PER_SOURCE_UNIT
static func equipment_turn_delta(unit:Dictionary)->float:
 return rad_to_deg(float(unit.get("equipmentTurnSpeedPenalty",0)) / PANEL_POINTS_PER_SOURCE_UNIT * RADIANS_PER_SOURCE_TURN_UNIT)
