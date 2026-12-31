extends SceneTree
# Exercise overlapping views with independent acknowledgements and a moving
# camera. Verify each worker's bytes against the unshared encoding path.
const Encoder = preload("res://scripts/network/snapshot_encoder.gd")
const Interest = preload("res://scripts/network/battle_interest.gd")
const Schema = preload("res://scripts/network/snapshot_schema.gd")
const Delta = preload("res://scripts/network/snapshot_delta.gd")
const Codec = preload("res://scripts/network/battle_codec.gd")
var failures := 0
var checks := 0

func _initialize(): call_deferred("run")

func check(ok:bool, reason:String):
 checks += 1
 if not ok:
  failures += 1
  if failures < 6: push_error(reason)

func frame(seq:int, count:int, recipients:int) -> Dictionary:
 var actors := []
 var owners := []
 for id in count:
  owners.append(id+1)
  # Exercise removal/reentry without deleting a recipient's own actor.
  # IDs are zero-based, while network owners start at one.
  if id>=maxi(30,recipients) and (id+seq)%117==0:continue
  var pos := Vector2(600+id%12*93+seq*2,600+id/12.0*61)
  var state := []
  state.resize(Schema.ACTOR_FIELDS.size())
  state.fill(0)
  state[2]=Vector2(seq%45,10);state[3]=id+seq*0.05
  state[4]=25000-150*posmod(id+seq,24);state[8]=float(seq%100)
  state[12]=[8,(id+seq)%32,6,8,2]
  state[32]=pos+Vector2(350,0);state[33]=Vector2.RIGHT
  var visual := []
  visual.resize(Schema.VISUAL_FIELDS.size())
  visual.fill(0)
  visual[0]=(seq+id)*0.05
  visual[1]="Attack" if (seq+id)%5==0 else "Move"
  visual[2]=seq*0.05
  var stats := [[0,0.02*seq,0,0],[],[],[24,32,6,8],[],[],[false,false,false,false]]
  actors.append([id,pos,{"unit":"test","kit":0},state,stats,visual,[0,seq*0.2],false,0,{}])
 return {"actors":actors,"seq":seq,"phase":"playing","active_owners":owners,"events":[],"shots":[],"render_weapons":{},"flames":[[45,1]],"tethers":[[34,1]],"i_fields":{42:5.0},"owner_actions":{0:seq,1:seq+1}}

func run():
 var bench := "--bench" in OS.get_cmdline_user_args()
 var enable := "--private" not in OS.get_cmdline_user_args()
 var repeat := 300 if bench else 22
 var players := 12 if bench else 6
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with("--repeat="): repeat=clampi(arg.get_slice("=",1).to_int(),8,2000)
  if arg.begins_with("--receivers="): players=clampi(arg.get_slice("=",1).to_int(),1,36)
 var links := []
 var views := Interest.new()
 for _i in players: links.append({"test":Encoder.new(),"direct":Encoder.new(),"ack":-1,"decoder":Delta.new()})
 var fanout_us:=0
 var work:=0
 var bytes:=0
 var elapsed:=0
 var sequence_hash:=0
 var trace:FileAccess
 for arg in OS.get_cmdline_user_args():
  if arg=="--trace-relay":
   trace=FileAccess.open("user://relay.bin",FileAccess.WRITE)
 for seq in range(1,repeat+1):
  var source:=frame(seq,100,players)
  var clock:=Time.get_ticks_usec()
  var shared:=Delta.Fields.SharedRows.new() if enable else null
  views.groups.clear()
  var submitted:=[]
  for i in players:
   var link:Dictionary=links[i]
   var offset:=2200 if i%6==4 and seq%11<3 else 0
   views.view(i+1,Rect2(240+offset,320,1600,900))
   var state:=views.select(source,i+1,seq%20==1,true,true)
   submitted.append(state)
  fanout_us+=Time.get_ticks_usec()-clock
  for i in players:
   var link:Dictionary=links[i]
   # Simulate 20 Hz even on a fast test machine. Both encoders must see
   # the same 400 ms retransmission boundary when an ACK is withheld.
   var retry:=0 if seq-int(link.test.candidate.get("seq",seq))>=8 else 1<<45
   link.test.retry_at=retry
   link.direct.retry_at=retry
   check(link.test.submit_stream(submitted[i],link.ack,true,true,true,shared),"worker busy")
  var payloads:=[]
  for link in links:
   var encoder=link.test
   WorkerThreadPool.wait_for_task_completion(encoder.task)
   encoder.task=-1
   payloads.append(encoder.encoded_bytes)
   work+=encoder.encode_usec
  elapsed+=Time.get_ticks_usec()-clock
  for i in players:
   var link:Dictionary=links[i]
   var wire:PackedByteArray=payloads[i]
   if trace:
    trace.store_32(wire.size())
    trace.store_buffer(wire)
   bytes+=wire.size()
   sequence_hash=(sequence_hash*31+hash(wire))&0x7fffffff
   if not bench:
    check(link.direct.submit_stream(submitted[i],link.ack,true,true,true),"uncached control")
    WorkerThreadPool.wait_for_task_completion(link.direct.task)
    link.direct.task=-1
    check(wire==link.direct.encoded_bytes,"peer %d sequence %d changed"%( [i,seq] ))
    var packet:=Codec.unpack(wire)
    if (seq+3*i)%9==0 and not packet.has("retain"): continue
    var decoded:Dictionary=link.decoder.receive_stream(packet)
    check(decoded.get("seq",-1)==seq,"cannot reconstruct frame")
    var mine:=false
    for row in decoded.get("actors",[]):
     if row[0]==i:mine=true
     check((row[1] is Vector2)==(row[0]==i),"full-precision owner mixed with replica")
    check(mine,"own correction missing for actor %d at sequence %d"%[i,seq])
   # Stagger one subscriber's confirmation without losing the retained anchor.
   if not link.test.independent_delta and (i%3!=2 or seq%4!=3):link.ack=seq
  if seq%30==0:await process_frame
 for link in links:
  link.test.reset()
  link.direct.reset()
 print("RELAY shared=%s peers=%d frames=%d bytes=%d hash=%d route_us=%d workers_us=%d total_us=%d checks=%d failures=%d"%[enable,players,repeat,bytes,sequence_hash,fanout_us,work,elapsed,checks,failures])
 quit(1 if failures else 0)
