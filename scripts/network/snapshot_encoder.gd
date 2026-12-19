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
 task=-1;result="";delta.reset();confirmed={};candidate={};retry_at=0

# A candidate is never used until the receiver acknowledges its sequence.
# Dropped candidates cost one refresh, not a chain of undecodable snapshots.
const REFRESH_FRAMES:=14
const RETRY_MS:=400
var confirmed:Dictionary={}
var candidate:Dictionary={}
var retry_at:=0
func submit_stream(snapshot:Dictionary,ack:int)->bool:
 if busy():return false
 if ack>=0 and candidate.get("seq",-1)==ack:
  confirmed=candidate;candidate={}
 elif ack<0 and not confirmed.is_empty():
  confirmed={};candidate={}
 var base_seq:=int(confirmed.get("seq",-1))
 var now:=Time.get_ticks_msec()
 var refresh:bool=(confirmed.is_empty() or int(snapshot.seq)-base_seq>=REFRESH_FRAMES) and (candidate.is_empty() or now>=retry_at)
 if refresh:
  candidate=snapshot
  retry_at=now+RETRY_MS
 independent_delta=not refresh and not confirmed.is_empty()
 task=WorkerThreadPool.add_task(_encode_stream.bind(snapshot,confirmed,refresh),false,"Battle stream encoding")
 return true

func _encode_stream(snapshot:Dictionary,base:Dictionary,refresh:bool):
 var start:=Time.get_ticks_usec()
 if refresh:
  result=Codec.pack({"full":snapshot,"retain":base.get("seq",-1)})
 elif base.is_empty():
  result=Codec.pack({"full":snapshot})
 else:
  delta.baseline=base
  delta.sequence=int(base.seq)
  result=Codec.pack(delta.encode(snapshot,false,false))
  delta.baseline={};delta.sequence=-1
 encode_usec=Time.get_ticks_usec()-start
