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

func configure(size: Vector2) -> void:
 columns = maxi(1, ceili(size.x/CELL_SIZE))
 rows = maxi(1, ceili(size.y/CELL_SIZE))
 heads.resize(columns*rows); heads.fill(-1)

func rebuild(source: Array) -> void:
 if columns == 0: configure(Vector2(Session.city.width, Session.city.height))
 # Roster contents can change at constant size (pilot swaps and respawns).
 if actors != source: actors.assign(source)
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
 var cell := cell_index(actor.position)
 var previous := actor_cells[index]
 if cell == previous: return
 if previous >= 0:
  var entry := heads[previous]
  if entry == index: heads[previous] = next_actor[index]
  else:
   while entry >= 0 and next_actor[entry] != index: entry = next_actor[entry]
   if entry >= 0: next_actor[entry] = next_actor[index]
 next_actor[index] = heads[cell]; heads[cell] = index; actor_cells[index] = cell

func cell_index(point: Vector2) -> int:
 return clampi(floori(point.y/CELL_SIZE),0,rows-1)*columns+clampi(floori(point.x/CELL_SIZE),0,columns-1)

func nearby_damage(point: Vector2, radius: float) -> Array[WarCombatActor]:
 return nearby(point,radius,true)

func nearby(point: Vector2, radius: float, include_wrecks: bool = false) -> Array[WarCombatActor]:
 var result: Array[WarCombatActor] = []
 query_into(result,point,radius,include_wrecks)
 return result

func query_into(result: Array[WarCombatActor], point: Vector2, radius: float, include_wrecks: bool = false) -> void:
 result.clear()
 if columns == 0: return
 var x0 := clampi(floori((point.x-radius)/CELL_SIZE),0,columns-1)
 var y0 := clampi(floori((point.y-radius)/CELL_SIZE),0,rows-1)
 var x1 := clampi(floori((point.x+radius)/CELL_SIZE),0,columns-1)
 var y1 := clampi(floori((point.y+radius)/CELL_SIZE),0,rows-1)
 var radius_squared := radius*radius
 if (x1-x0+1)*(y1-y0+1)>living.size():
  # A respawn can occur after rebuild; read live actor flags here.
  for actor in actors:
   if point.distance_squared_to(actor.position)>radius_squared: continue
   if not actor.exploded and (include_wrecks or actor.hp>0): result.append(actor)
  return
 # Keep x/y visitation order stable for equal-priority target ties.
 for x in range(x0,x1+1):
  for y in range(y0,y1+1):
   var index := heads[y*columns+x]
   while index>=0:
    var actor := actors[index]
    if point.distance_squared_to(actor.position)<=radius_squared and not actor.exploded and (include_wrecks or actor.hp>0): result.append(actor)
    index = next_actor[index]
