extends RefCounted
# Quantized view subscriptions share the same selection work across nearby peers.
const FIELDS=preload("res://scripts/network/snapshot_schema.gd").ACTOR_FIELDS
static var clash_field:=FIELDS.find("clash")
static var hp_index:=FIELDS.find("hp")
static var exploded_index:=FIELDS.find("exploded")
static var facing_index:=FIELDS.find("facing")
const VISUAL_FIELDS:=["id","category","projectile","mortar","parameters","airBomb","tuning"]
const Replica=preload("res://scripts/network/replica_codec.gd")
const CELL:=192.0
# unit_render_rect grows the viewport by 150 before its 1.25x zoom margin.
const MARGIN:=288.0
var views:Dictionary={}
var groups:Dictionary={}
func view(peer:int,value)->void:
 if not value is Rect2 or not value.position.is_finite() or not value.size.is_finite():return
 var size:Vector2=value.size.clamp(Vector2(640,360),Vector2(6000,4000))
 views[peer]=Rect2(value.position,size)
func select(snapshot:Dictionary,peer:int,coarse:bool,compact:bool=false,reduced:=false)->Dictionary:
 var actors:Array=snapshot.actors
 var own:=-1;var partner:=-1;var center:=Vector2.ZERO
 var owners:Array=snapshot.get("active_owners",[])
 if not groups.has("owners"):
  var by_peer:Dictionary={}
  for item in actors:
   var slot:=int(item[0])
   if slot<0 or slot>=owners.size():continue
   var owner:=int(owners[slot])
   if owner>0 and not by_peer.has(owner):by_peer[owner]=item
  groups.owners=by_peer
  groups.visuals={}
 if groups.owners.has(peer):
  var row:Array=groups.owners[peer]
  own=int(row[0]);center=row[1]
  if row[3].size()>clash_field and row[3][clash_field] is Dictionary and row[3][clash_field].has("record"):
   var pair:Dictionary=row[3][clash_field].record
   partner=int(pair.b) if int(pair.a)==own else int(pair.a)
 var area:Rect2=views.get(peer,Rect2(center-Vector2(1400,900),Vector2(2800,1800)))
 area = Rect2(area.get_center() - area.size * 0.625, area.size * 1.25)
 compact=compact and snapshot.phase=="playing"
 reduced=reduced and compact
 # Keep the entire warm presentation band, plus the cell rounding margin.
 var pad:=Vector2.ONE*(208.0 if reduced else MARGIN)
 var low:=Vector2i(((area.position-pad)/CELL).floor())
 var high:=Vector2i(((area.end+pad)/CELL).floor())
 var key:=[low,high,compact,reduced]
 if not groups.has(key):
  var rect:=Rect2(Vector2(low)*CELL,Vector2(high-low+Vector2i.ONE)*CELL)
  var near:Array=[];var selected:Array=[];var near_ids:Dictionary={};var shots:Array=[];var weapons:Dictionary={};var events:Array=[]
  # All peers in this camera group consume identical replica rows except
  # their own. Keep the slot index so that correction is constant time.
  for row in actors:
   if not rect.has_point(row[1]):continue
   var id:=int(row[0])
   near_ids[id]=near.size()
   near.append(id)
   if compact:
    if not groups.has(id):groups[id]=Replica.actor(row)
    selected.append(groups[id])
   else:selected.append(row)
  var all_shots:Array=snapshot.get("shots",[])
  for index in all_shots.size():
   var shot:Array=all_shots[index]
   # Keep the warning ring visible before a distant mortar enters the view.
   if rect.has_point(shot[2]) or (shot[8] and rect.has_point(shot[9]) and snapshot.render_weapons[shot[11]].has("mortar")):
    if compact:
     var cache_key:=-1-index if not reduced else -100000-index
     if not groups.has(cache_key):groups[cache_key]=Replica.shot(shot,snapshot.render_weapons[shot[11]],reduced)
     shots.append(groups[cache_key])
    else:shots.append(shot)
    if not weapons.has(shot[11]):
     if not groups.visuals.has(shot[11]):
      var visual:Dictionary={}
      var spec:Dictionary=snapshot.render_weapons[shot[11]]
      for field in VISUAL_FIELDS:
       if spec.has(field):visual[field]=spec[field]
      if preload("res://scripts/core/throw_rules.gd").item(spec):visual.delivery={"kind":spec.delivery.kind}
      groups.visuals[shot[11]]=visual
     weapons[shot[11]]=groups.visuals[shot[11]]
  for event in snapshot.get("events",[]):
   if event[0]=="effect" and not rect.has_point(event[2]):continue
   if event[0]=="event" and not near_ids.has(int(event[1])) and event[2] in ["fire","landing","evasion","meleeHit"]:continue
   events.append(event)
  groups[key]={"near":near,"indices":near_ids,"actors":selected,"shots":shots,"render_weapons":weapons,"events":events}
 var group:Dictionary=groups[key]
 var result:Dictionary=snapshot.duplicate()
 result.erase("authority_state")
 var routes:Dictionary=snapshot.get("reinforcements",{})
 if not routes.is_empty():result.reinforcements={own:routes[own]} if routes.has(own) else {}
 var near:Array=group.near
 var indices:Dictionary=group.indices
 result.actors=actors if snapshot.phase!="playing" else group.actors
 if compact:
  result.actors=group.actors.duplicate()
  if indices.has(own):result.actors[indices[own]]=groups.owners[peer]
 # A camera offset or delayed view subscription must not split an active pair.
 if snapshot.phase=="playing" and ((own>=0 and not indices.has(own)) or (partner>=0 and not indices.has(partner))):
  near=near.duplicate()
  indices=indices.duplicate()
  if not compact:result.actors=group.actors.duplicate()
  for row in actors:
   var id:=int(row[0])
   if (id==own or id==partner) and not indices.has(id):
    if compact and id!=own:
     if not groups.has(id):groups[id]=Replica.actor(row)
     result.actors.append(groups[id])
    else:result.actors.append(row)
    indices[id]=near.size()
    near.append(id)
 elif own>=0 and not indices.has(own):
  near=near.duplicate()
  near.append(own)
 if coarse and not groups.has("map_actors"):
  groups["map_actors"]=actors.map(func(row):return [row[0],row[1],row[3][hp_index],row[3][exploded_index],row[3][facing_index]])
 result.map_actors=groups.get("map_actors",[]) if coarse else []
 if not coarse and result.has("radar_contacts"):result.radar_contacts=PackedVector3Array()
 for field in ["owner_actions","owner_event_ack","live_owner_shots"]:
  var own_data:Dictionary={}
  if snapshot.get(field,{}).has(own):own_data[own]=snapshot[field][own]
  result[field]=own_data
 result.interest=near
 if snapshot.has("i_fields") and snapshot.phase=="playing":
  var fields:Dictionary={}
  for id in snapshot.i_fields:
   if indices.has(id):fields[id]=snapshot.i_fields[id]
  if fields.is_empty():result.erase("i_fields")
  else:result.i_fields=fields
 result.shots=group.shots;result.render_weapons=group.render_weapons;result.events=group.events
 for category in ["flames","tethers"]:
  var entries:Array=snapshot.get(category,[])
  result[category]=entries if entries.is_empty() else entries.filter(func(row):return indices.has(int(row[0])) or int(row[0])==own)
 return result
