extends RefCounted
# Bounded newline-delimited JSON control channel. Combat snapshots use a separate adapter.
const MAX_FRAME := 131072
const MAX_QUEUE := 524288
var socket := StreamPeerTCP.new()
var incoming := PackedByteArray()
var outgoing := PackedByteArray()
var failed := false
var sent_bytes:=0
var received_bytes:=0
# A client probe runs only once every three seconds. Observe the byte count
# while the render loop sleeps, without consuming data or touching the scene.
# Keep end offsets so an unrelated packet or partial line can't end a probe.
var _watch:Thread
var _guard:Mutex
var _arrivals:Dictionary={}
var _deadline:=0
var reply_ms:=-1
var _stamp:=-1

func send_probe(message:Dictionary)->void:
 send(message)
 flush()
 reply_ms=-1
 # A partial write should include queue time in its RTT. Use the normal
 # main-thread timestamp if the request hasn't reached the socket yet.
 if _watch!=null:_stop_watch()
 if failed or not outgoing.is_empty():return
 _stamp=int(message.get("stamp",-1))
 _deadline=Time.get_ticks_msec()+200
 _guard=Mutex.new()
 _watch=Thread.new()
 if _watch.start(_observe)!=OK:_watch=null

func _observe()->void:
 var last:=-1
 while true:
  _guard.lock()
  if Time.get_ticks_msec()>=_deadline or socket.get_status()!=StreamPeerTCP.STATUS_CONNECTED:
   _guard.unlock()
   return
  var available:=socket.get_available_bytes()
  if available>0 and received_bytes+available>last:
   last=received_bytes+available
   _arrivals[last]=Time.get_ticks_msec()
  _guard.unlock()
  OS.delay_msec(1)

func _stop_watch()->void:
 _guard.lock()
 _deadline=0
 _guard.unlock()
 _watch.wait_to_finish()
 _watch=null
 _arrivals.clear()

func send(message: Dictionary) -> void:
 send_frame(encode(message))
static func encode(message:Dictionary)->PackedByteArray:
 return (JSON.stringify(message)+"\n").to_utf8_buffer()
func send_frame(bytes:PackedByteArray)->void:
 if bytes.size()>MAX_FRAME or outgoing.size()+bytes.size()>MAX_QUEUE: failed=true;return
 # Packed arrays are shared by reference. Each connection must own its
 # queue even when all subscribers use the same serialized public frame.
 outgoing.append_array(bytes)
func flush()->void:
 if outgoing.is_empty() or failed:return
 if _watch!=null:_guard.lock()
 _write()
 if _watch!=null:_guard.unlock()

func _write()->void:
 if outgoing.is_empty() or failed or socket.get_status()!=StreamPeerTCP.STATUS_CONNECTED:return
 var sent=socket.put_partial_data(outgoing)
 if sent[0]!=OK:failed=true;return
 sent_bytes+=int(sent[1])
 outgoing=PackedByteArray() if int(sent[1])==outgoing.size() else outgoing.slice(int(sent[1]))

func poll() -> Array:
 if _watch==null:return _poll()
 _guard.lock()
 var packets:=_poll()
 var done:=Time.get_ticks_msec()>=_deadline
 _guard.unlock()
 if done and not _watch.is_alive():_stop_watch()
 return packets

func _poll()->Array:
 socket.poll()
 var packets: Array=[]
 if socket.get_status()!=StreamPeerTCP.STATUS_CONNECTED:return packets
 _write()
 var available:=socket.get_available_bytes()
 if available==0 and incoming.is_empty():return packets
 if available>0:
  var result=socket.get_partial_data(mini(available,65536))
  if result[0]!=OK:failed=true;return packets
  received_bytes+=result[1].size()
  incoming.append_array(result[1])
 for i in range(32):
  var end:=incoming.find(10)
  if end<0:break
  if end>MAX_FRAME:failed=true;break
  var value=JSON.parse_string(incoming.slice(0,end).get_string_from_utf8())
  incoming=incoming.slice(end+1)
  if not value is Dictionary:failed=true;break
  if _watch!=null and ((value.get("type")=="status" and _stamp==-1) or (value.get("type")=="pong" and value.get("stamp")==_stamp)):
   reply_ms=Time.get_ticks_msec()
   for offset in _arrivals:
    if offset>=received_bytes-incoming.size():
     reply_ms=_arrivals[offset]
     break
   _deadline=0
  packets.append(value)
 if incoming.size()>MAX_QUEUE or (incoming.size()>MAX_FRAME and incoming.find(10)<0):failed=true
 return packets
func close() -> void:
 if _watch!=null:_stop_watch()
 socket.disconnect_from_host();incoming.clear();outgoing.clear()
