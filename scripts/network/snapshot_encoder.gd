extends RefCounted
const Codec=preload("res://scripts/network/battle_codec.gd")
var delta=preload("res://scripts/network/snapshot_delta.gd").new()
var task:=-1
var result:=""
var encode_usec:=0
func busy()->bool:return task>=0
func submit(snapshot:Dictionary,full:bool,already_detached:bool=false)->bool:
 if busy():return false
 # Simulation callers detach live arrays once. Server routing already owns an immutable
 # decoded snapshot, so subscribers can read that same value tree without recopying it.
 # Workers never access Nodes and neither path mutates the submitted tree.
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
 task=-1;result="";delta.reset()
