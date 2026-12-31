extends RefCounted
# Authority-owned intent, independent of game mode and client camera.
# Each producer owns one replaceable order; priority wins, then newest serial.
const MAX_SOURCES := 4
const NO_ORDER := {}
const MAX_WAYPOINTS := 32
var entries: Dictionary = {}
var serial := 0
func issue(actor_id: int, source: String, value: Dictionary, now: float) -> bool:
	if actor_id < 0 or source.is_empty() or source.length()>64:return false
	var kind := str(value.get("kind", ""))
	if kind not in ["move", "hold", "patrol", "attack"]:return false
	var position = value.get("position", Vector2.ZERO)
	if not position is Vector2 or not position.is_finite():return false
	var raw_points = value.get("waypoints", [])
	if not raw_points is Array:return false
	var points:Array=raw_points
	if points.size()>MAX_WAYPOINTS or kind=="patrol" and points.is_empty():return false
	for point in points:
		if not point is Vector2 or not point.is_finite():return false
	var ttl := float(value.get("ttl", 0))
	var radius := float(value.get("radius", 350))
	if not is_finite(ttl) or not is_finite(radius):return false
	active(actor_id,now) # Expired producers must not occupy the bounded source slots.
	var bucket: Dictionary = entries.get(actor_id, {})
	if bucket.size()>=MAX_SOURCES and not bucket.has(source):return false
	serial+=1
	bucket[source]={"kind":kind,"position":position,"waypoints":points.duplicate(),"target":int(value.get("target",-1)),"radius":clampf(radius,80,5000),"priority":clampi(int(value.get("priority",0)),-100,100),"expires":now+ttl if ttl>0 else -1.0,"serial":serial}
	entries[actor_id]=bucket
	return true
func clear(actor_id: int, source: String = "") -> void:
	if source.is_empty():entries.erase(actor_id);return
	var bucket:Dictionary=entries.get(actor_id,{})
	bucket.erase(source)
	if bucket.is_empty():entries.erase(actor_id)
func active(actor_id: int, now: float) -> Dictionary:
	if not entries.has(actor_id):return NO_ORDER
	var bucket:Dictionary=entries[actor_id]
	var best:Dictionary={}
	for source in bucket.keys():
		var order:Dictionary=bucket[source]
		if order.expires>=0 and now>=order.expires:bucket.erase(source);continue
		if best.is_empty() or order.priority>best.priority or order.priority==best.priority and order.serial>best.serial:best=order
	if bucket.is_empty():entries.erase(actor_id)
	return best
func objective(actor: WarCombatActor, state: Dictionary, fallback: Dictionary, now: float) -> Dictionary:
	var order:=active(actor.actor_id,now)
	state.order=order
	if order.is_empty():return fallback
	var destination:Vector2=order.position
	if order.kind=="attack":
		var world=actor.get_parent()
		var id:=int(order.target)
		if id<0 or id>=world.actors.size() or world.actors[id].team==actor.team or world.actors[id].hp<=0 or world.actors[id].awaiting_deployment:
			state.order={};return fallback
		destination=world.actors[id].position
	if order.kind=="patrol":
		if int(state.get("order_serial",-1))!=int(order.serial):state.patrol_leg=0
		var leg:int=int(state.get("patrol_leg",0))%order.waypoints.size()
		if actor.position.distance_squared_to(order.waypoints[leg])<80.0*80.0:leg=(leg+1)%order.waypoints.size()
		state.patrol_leg=leg;destination=order.waypoints[leg]
	state.order_serial=order.serial
	return {"position":destination,"hq":false,"ordered":true}
func snapshot() -> Dictionary:
	return {"entries":entries.duplicate(true),"serial":serial}
func restore(value: Dictionary) -> void:
	entries=value.get("entries",{}).duplicate(true);serial=int(value.get("serial",0))
