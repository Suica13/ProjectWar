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
func send(message: Dictionary) -> void:
 send_frame(encode(message))
static func encode(message:Dictionary)->PackedByteArray:
 return (JSON.stringify(message)+"\n").to_utf8_buffer()
func send_frame(bytes:PackedByteArray)->void:
 if bytes.size()>MAX_FRAME or outgoing.size()+bytes.size()>MAX_QUEUE: failed=true;return
 # Packed arrays are shared by reference. Each connection must own its
 # queue even when all subscribers use the same serialized public frame.
 outgoing.append_array(bytes)
func poll() -> Array:
 socket.poll()
 var packets: Array=[]
 if socket.get_status()!=StreamPeerTCP.STATUS_CONNECTED:return packets
 if not outgoing.is_empty():
  var sent=socket.put_partial_data(outgoing)
  if sent[0]!=OK:failed=true;return packets
  sent_bytes+=int(sent[1])
  outgoing=PackedByteArray() if int(sent[1])==outgoing.size() else outgoing.slice(int(sent[1]))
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
  packets.append(value)
 if incoming.size()>MAX_QUEUE or (incoming.size()>MAX_FRAME and incoming.find(10)<0):failed=true
 return packets
func close() -> void:
 socket.disconnect_from_host();incoming.clear();outgoing.clear()
