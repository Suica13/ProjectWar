extends RefCounted
const Codec=preload("res://scripts/network/battle_codec.gd")
var delta=preload("res://scripts/network/snapshot_delta.gd").new()
var task:=-1
var result:=""
var encode_usec:=0
var independent_delta:=false
func busy()->bool:return task>=0
func submit(snapshot:Dictionary,full:bool,already_detached:bool=false)->bool:
 if busy():return false
 # Simulation callers detach live arrays once. Server routing already owns an immutable
 # decoded snapshot, so subscribers can read that same value tree without recopying it.
 # Workers never access Nodes and neither path mutates the submitted tree.
 independent_delta=false
 var detached:Dictionary=snapshot if already_detached else snapshot.duplicate(true)
 task=WorkerThreadPool.add_task(_encode.bind(detached,full),false,"Battle snapshot encoding")
 return true
func _encode(snapshot:Dictionary,full:bool):
 var start:=Time.get_ticks_usec()
 if full:
  # Independent UDP full states never need a retained delta baseline.
  delta.reset()
  result=Codec.pack({"full":snapshot})
 else:result=Codec.pack(delta.encode(snapshot,false))
 encode_usec=Time.get_ticks_usec()-start
func poll()->String:
 if task<0 or not WorkerThreadPool.is_task_completed(task):return ""
 WorkerThreadPool.wait_for_task_completion(task);task=-1
 var packet:=result;result=""
 return packet
func reset():
 if task>=0:WorkerThreadPool.wait_for_task_completion(task)
 task=-1;result="";delta.reset();confirmed={};candidate={};retry_at=0;last_full=-1

# A candidate is never used until the receiver acknowledges its sequence.
# Dropped candidates cost one refresh, not a chain of undecodable snapshots.
const REFRESH_FRAMES:=14
const RETRY_MS:=400
var confirmed:Dictionary={}
var candidate:Dictionary={}
var retry_at:=0
# V2 refreshes an acknowledged anchor with a self-contained patch against
# that anchor. Retrying an unacknowledged refresh always sends a full state.
const KEYFRAME_FRAMES:=140
const PATCH_REFRESH:=6
var bootstrap:=false
var last_full:=-1
func submit_stream(snapshot:Dictionary,ack:int,v2:=false)->bool:
 if busy():return false
 if ack>=0 and candidate.get("seq",-1)==ack:
  confirmed=candidate;candidate={}
 elif ack<0 and not confirmed.is_empty():
  confirmed={};candidate={}
 var base_seq:=int(confirmed.get("seq",-1))
 var now:=Time.get_ticks_msec()
 var refresh:bool=(confirmed.is_empty() or int(snapshot.seq)-base_seq>=(PATCH_REFRESH if v2 else REFRESH_FRAMES)) and (candidate.is_empty() or now>=retry_at)
 var full:=confirmed.is_empty() or (refresh and (not v2 or not candidate.is_empty() or last_full<0 or int(snapshot.seq)-last_full>=KEYFRAME_FRAMES))
 if refresh and full:last_full=snapshot.seq
 bootstrap=v2 and refresh and confirmed.is_empty()
 independent_delta=not refresh and not confirmed.is_empty()
 task=WorkerThreadPool.add_task(_encode_stream.bind(snapshot,confirmed,refresh,full,v2),false,"Battle stream encoding")
 if refresh:retry_at=now+RETRY_MS
 return true

func _encode_stream(snapshot:Dictionary,base:Dictionary,refresh:bool,full:bool,v2:bool):
 var start:=Time.get_ticks_usec()
 if v2 and snapshot.has("authority_state"):snapshot=Codec.pool_salvos(snapshot)
 var packet:Dictionary
 if full:
  packet={"full":snapshot}
 else:
  delta.baseline=base
  delta.sequence=int(base.seq)
  packet=delta.encode(snapshot,false,false,v2)
  delta.baseline={};delta.sequence=-1
 if refresh:
  candidate=snapshot
  packet.retain=base.get("seq",-1)
 result=Codec.pack_state(packet,v2 and snapshot.has("authority_state"))
 encode_usec=Time.get_ticks_usec()-start
