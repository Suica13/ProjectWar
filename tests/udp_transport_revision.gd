extends SceneTree
var failures:=0
var checks:=0
func check(ok:bool,title:String)->void:
 checks+=1
 if not ok:failures+=1
 print("PASS: " if ok else "FAIL: ",title)
func _initialize()->void:call_deferred("run")
func frames(number:int,data:Dictionary)->Array:
 var bytes:=var_to_bytes(data);var count:=int(ceil(float(bytes.size())/1000));var result:Array=[]
 for i in range(count):result.append(["state",number,count,bytes.size(),i,bytes.slice(i*1000,mini(bytes.size(),(i+1)*1000))])
 return result
func run()->void:
 var transport=load("res://scripts/network/udp_battle_transport.gd").new()
 var data:={"type":"battle_snapshot","data":"abcdef".repeat(900)}
 var packets:=frames(1,data)
 var result
 for i in range(packets.size()-1,-1,-1):result=transport.assemble(4,packets[i])
 check(result==data,"out of order MTU fragments reconstruct complete snapshot")
 check(var_to_bytes(packets[0]).size()<1200,"wire fragments stay under conservative MTU")
 check(transport.assemble(4,packets[0])==null,"duplicate old snapshot ignored")
 var incomplete:=frames(2,data)
 transport.assemble(4,incomplete[0])
 var next:=frames(3,{"type":"battle_snapshot","data":"latest"})
 check(transport.assemble(4,next[0]).data=="latest","missing old fragment cannot block next full state")
 check(transport.assemble(4,incomplete[1])==null,"late fragments cannot rewind state")
 check(transport.assemble(4,["state",4,9999,99999999,0,PackedByteArray()])==null,"oversized fragments rejected without allocation")
 for seq in range(4,14):transport.assemble(4,frames(seq,data)[0])
 check(transport.partial[4].size()<=4,"incomplete states have bounded retention")
 check(transport.assemble(5,frames(1,{"data":"other"})[0]).data=="other","peer sequence spaces are independent")
 transport.server_mode=true;transport.connections={1:1};transport.snapshot_budget_bytes=1
 check(transport.allow_snapshot(1,131072) and not transport.allow_snapshot(1,131072),"snapshot bandwidth budget skips excess state")
 check(load("res://scripts/network/battle_events.gd").critical(["death",1,2]),"death stays on reliable event channel")
 check(not load("res://scripts/network/battle_events.gd").critical(["effect","spark",Vector2.ZERO,0,0]),"cosmetic effects may expire with snapshots")
 var compressed:=PackedByteArray()
 compressed.resize(6000)
 for i in range(compressed.size()):compressed[i]=(i*31)%256
 var original:={"type":"battle_snapshot","data":Marshalls.raw_to_base64(compressed)}
 var binary:Dictionary=transport.wire_packet(original,true)
 check(binary.data is PackedByteArray,"negotiated snapshots carry compressed binary")
 check(original.data is String,"encoding never mutates caller packet")
 check(var_to_bytes(binary).size()<var_to_bytes(original).size()*0.77,"binary removes approximately 25 percent of Base64 wire payload")
 check(transport.application_packet(binary)==original,"binary roundtrip preserves application packet")
 check(transport.wire_packet(original,false)==original,"legacy peers retain original wire representation")
 var decoder=load("res://scripts/network/snapshot_delta.gd").new()
 var snapshot:={"seq":1,"actors":[]}
 check(decoder.decode({"full":snapshot},false)==snapshot and decoder.baseline.is_empty(),"independent full decode avoids retained deep copies")
 var parity_frames:=frames(1,data)
 var recovery:=PackedByteArray();recovery.resize(1000)
 for frame in parity_frames:
  frame[0]="state_p"
  for j in range(frame[5].size()):recovery[j]=recovery[j]^frame[5][j]
 var parity_frame:Array=["state_p",1,parity_frames.size(),var_to_bytes(data).size(),parity_frames.size(),recovery]
 for missing in range(parity_frames.size()):
  var receiver=load("res://scripts/network/udp_battle_transport.gd").new()
  var restored=receiver.assemble(7,parity_frame)
  for i in range(parity_frames.size()):
   if i!=missing:restored=receiver.assemble(7,parity_frames[i])
  check(restored==data,"parity repairs one missing fragment including short tail %d"%missing)
  receiver.free()
 transport.free()
 print("UDP TRANSPORT ",checks," checks, ",failures," failures")
 quit(1 if failures else 0)
