extends RefCounted

# Dense, reusable bucket heads and linked actor indices. No per-tick Dictionary
# buckets or short-lived cell Arrays; the map bounds determine a fixed capacity.
const CELL_SIZE := 320.0
var living: Array[WarCombatActor] = []
var hittable: Array[WarCombatActor] = []
var actors: Array[WarCombatActor] = []
var heads := PackedInt32Array()
var next_actor := PackedInt32Array()
var actor_cells := PackedInt32Array()
var columns := 0
var rows := 0
var native_grid := preload("res://scripts/core/battle_backend.gd").create("WarBattleGrid", "--script-grid")
var _included := PackedByteArray()
var _weights := PackedFloat64Array()
var decisions: RefCounted
var _managed_ai := not "--script-steering" in OS.get_cmdline_user_args()

func configure(size: Vector2) -> void:
 columns = maxi(1, ceili(size.x/CELL_SIZE))
 rows = maxi(1, ceili(size.y/CELL_SIZE))
 if native_grid != null:
  native_grid.configure(columns,rows,CELL_SIZE)
 else:
  heads.resize(columns*rows); heads.fill(-1)

func rebuild(source: Array, snapshot_ai := false) -> void:
 if columns == 0: configure(Vector2(Session.city.width, Session.city.height))
 # Roster contents can change at constant size (pilot swaps and respawns).
 if actors != source:
  actors.assign(source)
  if native_grid != null:
   native_grid.bind_roster(actors)
   _included.resize(actors.size())
   _weights.resize(actors.size())
 if native_grid != null:
  snapshot_ai = snapshot_ai and _managed_ai
  living.clear(); hittable.clear()
  for i in actors.size():
   var current := actors[i]
   _included[i] = 0
   if current.exploded: continue
   hittable.append(current)
   var alive := current.hp > 0
   if alive: living.append(current)
   _included[i] = 3 if alive else 1
   if snapshot_ai:
    # Formation scoring uses actor_id for both pressure and equal-position ties.
    if current.actor_id != i or current.team < 0 or current.team > 31:
     snapshot_ai = false
     continue
    _included[i] |= (current.team << 3) | (4 if current.awaiting_deployment else 0)
    if alive: _weights[i] = 0.7 + current.hp / maxf(1,current.attributes.hp)
  decisions = native_grid if snapshot_ai else null
  actor_cells = native_grid.rebuild(_included,living.size(),_weights,snapshot_ai)
  return
 if next_actor.size() != actors.size():
  next_actor.resize(actors.size()); actor_cells.resize(actors.size())
 heads.fill(-1); living.clear(); hittable.clear()
 # Reverse insertion preserves source order inside each bucket.
 for i in range(actors.size()-1, -1, -1):
  var actor := actors[i]
  actor_cells[i] = -1
  if actor.exploded: continue
  var cell := cell_index(actor.position)
  actor_cells[i] = cell
  next_actor[i] = heads[cell]; heads[cell] = i
 for actor in actors:
  if actor.exploded: continue
  hittable.append(actor)
  if actor.hp > 0: living.append(actor)

# Refresh crossed cells after movement so this tick's projectiles query current
# positions. The linked lists change only when an actor actually crosses a cell.
func relocate(index: int) -> void:
 if index < 0 or index >= actors.size(): return
 var actor := actors[index]
 if actor.exploded: return
 var position := actor.position
 var cell := cell_index(position)
 var previous := actor_cells[index]
 if cell == previous: return
 if native_grid != null:
  native_grid.relocate(index,position)
  actor_cells[index] = cell
  return
 if previous >= 0:
  var entry := heads[previous]
  if entry == index: heads[previous] = next_actor[index]
  else:
   while entry >= 0 and next_actor[entry] != index: entry = next_actor[entry]
   if entry >= 0: next_actor[entry] = next_actor[index]
 next_actor[index] = heads[cell]; heads[cell] = index; actor_cells[index] = cell

func finish_decisions() -> void:
 if decisions != null:
  decisions.finish_decisions()
  decisions = null

func cell_index(point: Vector2) -> int:
 return clampi(floori(point.y/CELL_SIZE),0,rows-1)*columns+clampi(floori(point.x/CELL_SIZE),0,columns-1)

func nearby_damage(point: Vector2, radius: float) -> Array[WarCombatActor]:
 return nearby(point,radius,true)

func nearby(point: Vector2, radius: float, include_wrecks: bool = false) -> Array[WarCombatActor]:
 var result: Array[WarCombatActor] = []
 query_into(result,point,radius,include_wrecks)
 return result

func query_cells(point: Vector2, radius: float) -> Rect2i:
 var x0 := clampi(floori((point.x-radius)/CELL_SIZE),0,columns-1)
 var y0 := clampi(floori((point.y-radius)/CELL_SIZE),0,rows-1)
 var x1 := clampi(floori((point.x+radius)/CELL_SIZE),0,columns-1)
 var y1 := clampi(floori((point.y+radius)/CELL_SIZE),0,rows-1)
 return Rect2i(x0, y0, x1-x0+1, y1-y0+1)

func query_into(result: Array[WarCombatActor], point: Vector2, radius: float, include_wrecks: bool = false) -> void:
 if native_grid != null and columns != 0:
  native_grid.query_into(result,point,radius,include_wrecks)
  return
 result.clear()
 if columns == 0: return
 var cells := query_cells(point, radius)
 var radius_squared := radius*radius
 if cells.get_area()>living.size():
  # A respawn can occur after rebuild; read live actor flags here.
  for actor in actors:
   if point.distance_squared_to(actor.position)>radius_squared: continue
   if not actor.exploded and (include_wrecks or actor.hp>0): result.append(actor)
  return
 # Keep x/y visitation order stable for equal-priority target ties.
 for x in range(cells.position.x,cells.end.x):
  for y in range(cells.position.y,cells.end.y):
   var index := heads[y*columns+x]
   while index>=0:
    var actor := actors[index]
    if point.distance_squared_to(actor.position)<=radius_squared and not actor.exploded and (include_wrecks or actor.hp>0): result.append(actor)
    index = next_actor[index]

# Find the normal missile lock in one pass. A dense aiming circle can contain
# most of a squad. Keep the original cell order for ties, but do not materialize
# the entire circle or compute a distance twice per actor. The caller handles
# occlusion and special weapons.
func nearest_lock(shooter: WarCombatActor, point: Vector2, radius: float, reach: float) -> WarCombatActor:
 if columns == 0: return null
 if native_grid != null:
  return native_grid.nearest_lock(shooter.position, shooter.team, shooter.is_player, point, radius, reach)
 var cells := query_cells(point, radius)
 var radius_squared := radius*radius
 var origin := shooter.position
 var team := shooter.team
 var local := shooter.is_player
 var best := INF
 var target: WarCombatActor
 # query_into visits the roster in insertion order for this case.
 var sequential := cells.get_area() > living.size()
 if sequential: cells.size = Vector2i.ONE
 var count := actors.size()
 for x in range(cells.position.x, cells.end.x):
  for y in range(cells.position.y, cells.end.y):
   var index := 0 if sequential else heads[y*columns+x]
   while index>=0 and index<count:
    var other := actors[index]
    index = index+1 if sequential else next_actor[index]
    if other.team==team or other.exploded or other.hp<=0 or other.awaiting_deployment or (local and other.fog_hidden): continue
    var pos := other.position
    var distance := point.distance_squared_to(pos)
    if distance>=best or distance>radius_squared or (reach!=INF and origin.distance_to(pos)>reach): continue
    target=other
    best=distance
    if best==0.0: return target
 return target
