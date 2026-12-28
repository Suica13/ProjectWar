extends SceneTree
var failures:=0
var checks:=0
func check(ok:bool,title:String)->void:
 checks+=1
 if not ok:failures+=1
 print("PASS: " if ok else "FAIL: ",title)
func _initialize()->void:call_deferred("run")
func route_recovery()->void:
 var transport=load("res://scripts/network/udp_battle_transport.gd")
 var server=transport.new()
 var client=transport.new()
 root.add_child(server)
 root.add_child(client)
 var lobby:={"clients":{12:{"udp_token":"loopback"}}}
 if server.listen(lobby,"127.0.0.1",0)!=OK:
  check(false,"bind loopback")
  return
 client.connect_to("127.0.0.1",server.peer.host.get_local_port(),"loopback")
 var until:=Time.get_ticks_msec()+3000
 while not client.ready() and Time.get_ticks_msec()<until:await process_frame
 check(client.ready() and server.connections.has(12),"authenticated UDP seat")
 var first:int=server.connections.get(12,-1)
 server.connections.clear()
 server.identities.clear()
 server.streams.clear()
 until=Time.get_ticks_msec()+3000
 while not server.connections.has(12) and Time.get_ticks_msec()<until:await process_frame
 check(first>0 and server.connections.get(12)==first and server.identities.get(first)==12,"silent route recovered without a new ENet peer")
 server.streams[12]={"ack":99}
 var last:int=client.hello_at
 until=Time.get_ticks_msec()+3000
 while client.hello_at==last and Time.get_ticks_msec()<until:await process_frame
 while client.last_server_packet<client.hello_at and Time.get_ticks_msec()<until:await process_frame
 check(client.hello_at>last and server.streams.get(12,{}).get("ack")==99,"healthy route recheck preserves confirmed anchor")
 client.retry_at=Time.get_ticks_msec()+200
 client.peer.disconnect_peer(1)
 client.send_packet(1,{"type":"battle_input","battle_id":7,"data":PackedByteArray([1])})
 check(not client.ready(),"no use of closed channels before the next frame")
 await process_frame
 until=Time.get_ticks_msec()+3000
 while (not client.ready() or server.connections.get(12,-1)==first) and Time.get_ticks_msec()<until:await process_frame
 check(client.ready() and server.connections.get(12,-1)>0 and server.connections[12]!=first,"disconnected guest reauthenticates")
 client.queue_free()
 server.queue_free()
 await process_frame

func frames(number:int,data:Dictionary)->Array:
 var bytes:=var_to_bytes(data);var count:=int(ceil(float(bytes.size())/1000));var result:Array=[]
 for i in range(count):result.append(["state",number,count,bytes.size(),i,bytes.slice(i*1000,mini(bytes.size(),(i+1)*1000))])
 return result
func run()->void:
 var transport=load("res://scripts/network/udp_battle_transport.gd").new()
 transport.lobby={"battles":{"streams":{}}}
 for i in 5:transport.lobby.battles.streams[i]={}
 for i in 25:transport.budgets[i]={"mean":4000.0}
 var guide:={}
 transport._recommend(guide)
 check(guide.is_empty() and transport.state_interval()==0.05,"five rooms keep 20 Hz")
 for i in range(5,10):transport.lobby.battles.streams[i]={}
 for i in range(25,50):transport.budgets[i]={"mean":4000.0}
 transport._recommend(guide)
 check(guide.interval>0.05 and guide.interval<0.1 and guide.upload>0,"busy relay suggests a bounded interval")
 transport.reliable_rate=1500000.0
 transport._recommend(guide)
 check(guide.interval==0.1 and transport.state_budget()<transport.snapshot_budget_bytes,"reserve bandwidth for reliable events")
 transport.streams[1]={"battle":8,"ack":-1}
 guide.battle_id=8;guide.seq=7
 transport._ack(1,guide)
 check(transport.state_interval()==0.1,"host applies feedback")
 transport._ack(1,{"battle_id":8,"seq":8})
 check(transport.state_interval()==0.05,"clear feedback when room load drops")
 transport._ack(1,{"battle_id":8,"seq":9,"interval":0.1})
 check(transport.state_interval()==0.1,"no active guest only needs 10 Hz checkpoints")
 transport._ack(1,{"battle_id":8,"seq":10})
 check(transport.state_interval()==0.05,"resume 20 Hz when a guest is back")
 transport.budgets.clear();transport.streams.clear();transport.reliable_rate=0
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
 check(not transport.allow_snapshot(2,131072),"different guests share a single egress budget")
 transport.streams[1]={"battle":8,"ack":-1}
 transport._ack(1,{"battle_id":7,"seq":42})
 check(transport.streams[1].ack==-1,"stale battle ACK ignored")
 transport._ack(1,{"battle_id":8,"seq":4})
 check(transport.streams[1].ack==4,"matching link and battle ACK accepted")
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
 check(transport.decode_snapshot(2,8,decoder,{"full":snapshot})==snapshot,"legacy leg accepts full state")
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
 await route_recovery()
 print("UDP TRANSPORT ",checks," checks, ",failures," failures")
 quit(1 if failures else 0)
