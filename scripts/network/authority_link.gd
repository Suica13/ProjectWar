extends RefCounted
# Only the host uploads a stream of complete-world snapshots. Feedback is
# cumulative, so a dropped receipt doesn't look like a dropped world update.
const REPORT_MS := 250
const NORMAL := 0.05
const MAX_INTERVAL := 0.125
const WINDOW := 128
const TAG := 0xd7
const REPORT_BYTES := 17

class Receiver:
 var newest := 0
 var received := 0
 var complete := 0
 var next_report := 0

 func observe(serial:int, size:int, assembled:bool, now:int)->PackedByteArray:
  received=(received+size)&0xffffffff
  if assembled:complete+=1
  if serial<=newest:return PackedByteArray()
  newest=serial
  if now<next_report:return PackedByteArray()
  next_report=now+REPORT_MS
  var msg:=PackedByteArray()
  msg.resize(REPORT_BYTES)
  msg[0]=TAG
  msg.encode_u32(1,serial)
  msg.encode_u32(5,received)
  msg.encode_u32(9,complete)
  msg.encode_u32(13,now&0xffffffff)
  return msg

var history:=PackedInt64Array()
var sizes:=PackedInt32Array()
var received_ratio:=1.0
var newest:=0
var last:=0
var received:=0
var delivered:=0
var last_remote_ms:=0
var last_report_ms:=-1
var floor_ms:=INF
var rtt_ms:=0.0
var limit:=0.0
var congestion:=0
var healthy:=0
var mean_size:=0.0
var receipt_count:=0
var protect_until:=0

# A spare fragment costs a whole extra datagram even when packets never
# drop. Keep it for refreshes, cold starts and at least five seconds after
# signs of loss. Ordinary deltas never form a decoding dependency chain.
func needs_parity(now:int)->bool:
 return receipt_count<10 or now<protect_until or now-last_report_ms>650 or limit>0

func _init():
 history.resize(WINDOW)
 sizes.resize(WINDOW)

func sent(serial:int, size:int, now:int)->void:
 newest=serial
 history[serial%WINDOW]=now
 sizes[serial%WINDOW]=size
 # Keep one exceptionally large keyframe from throttling the next second.
 mean_size=lerpf(mean_size,minf(size,mean_size*2.0),0.22) if mean_size>0 else float(size)
 if last_report_ms<0:last_report_ms=now

func receipt(msg:PackedByteArray,now:int)->void:
 if msg.size()!=REPORT_BYTES or msg[0]!=TAG:return
 var number:=msg.decode_u32(1)
 if number<=last or number>newest or number<=newest-WINDOW:return
 var remote:=msg.decode_u32(13)
 var span:=(remote-last_remote_ms)&0xffffffff
 var count:=number-last
 var bytes:=msg.decode_u32(5)
 var good:=msg.decode_u32(9)
 var landed:=good-delivered
 var volume:=(bytes-received)&0xffffffff
 var throughput:=float(volume)*1000.0/maxi(1,span)
 var offered:=0
 if count<WINDOW:
  for n in range(last,number):offered+=sizes[n%WINDOW]
 var delay:=float(now-history[number%WINDOW])
 rtt_ms=lerpf(rtt_ms,delay,0.25) if last>0 else delay
 # A minimum of single packets is biased by reordering on jittery links.
 # Track the best smoothed round trip, not the fastest individual fragment.
 floor_ms=rtt_ms if receipt_count<4 else minf(rtt_ms,floor_ms+0.4)
 receipt_count+=1
 last=number;received=bytes;delivered=good
 last_remote_ms=remote;last_report_ms=now
 if receipt_count==1 or span<120 or span>2000 or count<=1:return
 if offered>0:received_ratio=lerpf(received_ratio,clampf(float(volume)/offered,0.0,1.25),0.38)
 # Use the *rise* above the connection's own baseline, not high RTT alone.
 # Incomplete frames and a growing queue mean we must stop feeding the queue.
 var behind:=rtt_ms-floor_ms
 var missing:=maxi(0,count-landed)
 if missing>0 or received_ratio<0.97 or behind>50:protect_until=now+5000
 var queued:=behind>75 and (received_ratio<0.94 or delay-floor_ms>90)
 var starved:=missing*3>=count and missing>=2 and (received_ratio<0.77 or behind>50)
 if queued or starved:
  congestion+=1;healthy=0
  if congestion>=2 or (delay-floor_ms>115 and missing>=2):
   var target:=clampf(throughput*0.91,24000.0,2000000.0)
   if limit<=0:limit=target
   else:limit=maxf(limit*0.82,minf(target,limit*0.96))
   congestion=0
 else:
  congestion=0
  if limit<=0:return
  if behind<55 and received_ratio>0.82:healthy+=1
  else:healthy=0
  if healthy>=5:
   limit=limit*1.07+1000.0
   if limit>mean_size/NORMAL*1.2:limit=0
   healthy=0

func interval(now:int)->float:
 if last_report_ms>=0 and now-last_report_ms>maxf(950,rtt_ms*3.0+450.0):return MAX_INTERVAL
 return clampf(mean_size/limit,NORMAL,MAX_INTERVAL) if limit>0 else NORMAL

func retry_ms()->int:
 return clampi(ceili(rtt_ms*2.0+250.0),600,1800)
