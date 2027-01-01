extends RefCounted

# Scene adapter for the single simulation roster and its spatial index.
const CELL_SIZE := 320.0
var living: Array[WarCombatActor] = []
var hittable: Array[WarCombatActor] = []
var actors: Array[WarCombatActor] = []
var columns := 0
var rows := 0
var native_grid := preload("res://scripts/core/battle_backend.gd").required("WarBattleGrid")
var decisions: RefCounted

func configure(size: Vector2) -> void:
 columns = maxi(1, ceili(size.x/CELL_SIZE))
 rows = maxi(1, ceili(size.y/CELL_SIZE))
 native_grid.configure(columns,rows,CELL_SIZE)

func rebuild(source: Array, snapshot_ai := false) -> void:
 if columns == 0: configure(Vector2(Session.city.width, Session.city.height))
 # Roster contents can change at constant size (pilot swaps and respawns).
 if actors != source:
  actors.assign(source)
  native_grid.bind_roster(actors)
 decisions = native_grid if native_grid.rebuild(living,hittable,snapshot_ai) else null

# For external position changes (network correction or melee displacement).
# Regular turns are committed directly inside WarBattleSimulation.
func relocate(index: int) -> void:
 if index < 0 or index >= actors.size(): return
 var actor := actors[index]
 if not actor.exploded: native_grid.relocate(index,actor.position)

func finish_decisions() -> void:
 if decisions != null:
  decisions.finish_decisions()
  decisions = null

func nearby_damage(point: Vector2, radius: float) -> Array[WarCombatActor]:
 return nearby(point,radius,true)

func nearby(point: Vector2, radius: float, include_wrecks: bool = false) -> Array[WarCombatActor]:
 var result: Array[WarCombatActor] = []
 query_into(result,point,radius,include_wrecks)
 return result

func query_into(result: Array[WarCombatActor], point: Vector2, radius: float, include_wrecks: bool = false) -> void:
 if columns == 0:
  result.clear()
  return
 native_grid.query_into(result,point,radius,include_wrecks)

# Find the normal missile lock in one pass. A dense aiming circle can contain
# most of a squad. Keep the original cell order for ties, but do not materialize
# the entire circle or compute a distance twice per actor. The caller handles
# occlusion and special weapons.
func nearest_lock(shooter: WarCombatActor, point: Vector2, radius: float, reach: float) -> WarCombatActor:
 if columns == 0: return null
 return native_grid.nearest_lock(shooter.position, shooter.team, shooter.is_player, point, radius, reach)
