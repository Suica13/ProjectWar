extends RefCounted
const Codec=preload("res://scripts/network/battle_codec.gd")
var delta=preload("res://scripts/network/snapshot_delta.gd").new()
var task:=-1
var encoded_bytes:=PackedByteArray()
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
  encoded_bytes=Codec.pack_bytes({"full":snapshot})
 else:encoded_bytes=Codec.pack_bytes(delta.encode(snapshot,false))
 encode_usec=Time.get_ticks_usec()-start
func poll()->String:
 var bytes:=poll_bytes()
 return "" if bytes.is_empty() else Marshalls.raw_to_base64(bytes)
func poll_bytes()->PackedByteArray:
 if task<0 or not WorkerThreadPool.is_task_completed(task):return PackedByteArray()
 WorkerThreadPool.wait_for_task_completion(task);task=-1
 var packet:=encoded_bytes
 encoded_bytes=PackedByteArray()
 return packet
func reset():
 if task>=0:WorkerThreadPool.wait_for_task_completion(task)
 adaptive_retry_ms=0;patch_retry=false;constrained=false;bootstrap=false
 task=-1;encoded_bytes=PackedByteArray();delta.reset();confirmed={};candidate={};retry_at=0;last_full=-1

# A candidate is never used until the receiver acknowledges its sequence.
# Dropped candidates cost one refresh, not a chain of undecodable snapshots.
const REFRESH_FRAMES:=14
const RETRY_MS:=400
var confirmed:Dictionary={}
var candidate:Dictionary={}
var retry_at:=0
var adaptive_retry_ms:=0
var constrained:=false
var patch_retry:=false
# V2 refreshes an acknowledged anchor with a self-contained patch against
# that anchor. Retrying an unacknowledged refresh always sends a full state.
const KEYFRAME_FRAMES:=140
const PATCH_REFRESH:=6
var bootstrap:=false
var last_full:=-1
# A room otherwise sends its largest packets to every client on the same
# tick. Vary the first periodic refresh only; retries and bootstrap stay urgent.
var first_advance:=0
func submit_stream(snapshot:Dictionary,ack:int,v2:=false,v3:=false,v4:=false,shared_rows=null)->bool:
 if busy():return false
 if ack>=0 and candidate.get("seq",-1)==ack:
  confirmed=candidate;candidate={}
 elif ack<0 and not confirmed.is_empty():
  confirmed={};candidate={}
 var base_seq:=int(confirmed.get("seq",-1))
 var now:=Time.get_ticks_msec()
 var refresh:bool=(confirmed.is_empty() or int(snapshot.seq)-base_seq>=(PATCH_REFRESH if v2 else REFRESH_FRAMES)) and (candidate.is_empty() or now>=retry_at)
 # Retain the first active volley sooner instead of sending every new
 # weapon definition in six successive patches. Never chain unacked data.
 if v4 and v3 and v2 and not refresh and candidate.is_empty() and snapshot.has("authority_state") and int(snapshot.seq)-base_seq>=2:
  var tables:Array=delta.resources.anchors.get(base_seq,[])
  if not tables.is_empty():
   for key in snapshot.get("render_weapons",{}):
    if not tables[0].has(key):
     refresh=true
     break
 var adaptive:=adaptive_retry_ms>0 and v3
 # A lost refresh doesn't invalidate the confirmed base. Retry a small
 # independent patch once, then recover with a full state if still needed.
 var retry:=refresh and not candidate.is_empty()
 var full:bool=confirmed.is_empty() or (refresh and (not v2 or (v3 and not delta.resources.anchors.has(base_seq)) or (retry and (not adaptive or patch_retry)) or last_full<0 or int(snapshot.seq)-last_full>=KEYFRAME_FRAMES*(4 if adaptive else 1)))
 if refresh:patch_retry=retry and not full
 if refresh and full:
  last_full=snapshot.seq
  if v3 and confirmed.is_empty():last_full-=first_advance
 # On an impaired host, two lost anchors can make patches grow beyond
 # the entire uplink queue. Use the isolated reliable lane for recovery.
 bootstrap=v2 and refresh and (confirmed.is_empty() or (adaptive and constrained and retry and full))
 independent_delta=not refresh and not confirmed.is_empty()
 task=WorkerThreadPool.add_task(_encode_stream.bind(snapshot,confirmed,refresh,full,v2,v3,v4,shared_rows),false,"Battle stream encoding")
 if refresh:retry_at=now+maxi(1100 if adaptive and bootstrap and retry else RETRY_MS,adaptive_retry_ms)
 return true

func _encode_stream(snapshot:Dictionary,base:Dictionary,refresh:bool,full:bool,v2:bool,v3:=false,v4:=false,shared_rows=null):
 var start:=Time.get_ticks_usec()
 if v2 and snapshot.has("authority_state"):snapshot=Codec.pool_salvos(snapshot)
 if v3 and v2 and snapshot.has("authority_state") and not snapshot.authority_state.has("salvos") and snapshot.authority_state.has("actions"):
  # A stable dictionary path allows later bursts to reuse the same definition.
  snapshot=snapshot.duplicate()
  snapshot.authority_state=snapshot.authority_state.duplicate()
  snapshot.authority_state.salvos={}
 var packet:Dictionary
 if full:
  packet={"full":snapshot}
 else:
  delta.baseline=base
  delta.sequence=int(base.seq)
  packet=delta.encode(snapshot,false,false,v2,v3,shared_rows)
  delta.baseline={};delta.sequence=-1
 if refresh:
  candidate=snapshot
  packet.retain=base.get("seq",-1)
 if v3 and v2 and (full or delta.resources.anchors.has(packet.base)):
  packet.v3=true
  if not full:
   if v4:preload("res://scripts/network/snapshot_columns.gd").pack(packet)
   delta.resources.references(packet,true,true,v4)
  if refresh:delta.resources.remember(snapshot,packet.retain,full)
 encoded_bytes=Codec.pack_bytes(packet,v2 and snapshot.has("authority_state"))
 encode_usec=Time.get_ticks_usec()-start
