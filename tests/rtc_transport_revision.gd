extends SceneTree
var failures:=0
var packets:Array=[]
class Endpoint extends Node:
 var peer_id:int
 var remote
 var rtc
 func send(packet:Dictionary)->void:
  remote.rtc.call_deferred("accept_signal",peer_id,packet.signal)
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func until(predicate:Callable,seconds:float=10.0)->bool:
 var deadline:int=Time.get_ticks_msec()+int(seconds*1000)
 while not predicate.call() and Time.get_ticks_msec()<deadline:await process_frame
 return predicate.call()
func run():
 create_timer(40).timeout.connect(func():print("FAIL: RTC timeout");quit(1))
 var a=Endpoint.new();var b=Endpoint.new();a.peer_id=1;b.peer_id=2;a.remote=b;b.remote=a;root.add_child(a);root.add_child(b)
 var script=load("res://scripts/network/rtc_battle_transport.gd")
 a.rtc=script.new();b.rtc=script.new();a.add_child(a.rtc);b.add_child(b.rtc)
 var ice:Array=[]
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with("--turn-config="):
   var credentials=load("res://server/turn_credentials.gd").new();credentials.load_config(arg.trim_prefix("--turn-config="));ice=credentials.ice_servers(123)
 var battle={"id":42,"authority":1,"members":[{"id":1},{"id":2}],"ice_servers":ice}
 a.rtc.packet_received.connect(func(p):packets.append(p));b.rtc.packet_received.connect(func(p):packets.append(p))
 b.rtc.setup(b,battle);a.rtc.setup(a,battle)
 check(b.rtc.send_packet(1,{"type":"battle_input","battle_id":42,"data":"x".repeat(120000)}),"queue input before handshake completes")
 if not await until(func():return a.rtc.ready(2) and b.rtc.ready(1)):check(false,"native WebRTC handshake");a.queue_free();b.queue_free();await process_frame;quit(1);return
 check(true,"native WebRTC handshake")
 check(await until(func():return packets.size()==1),"fragmented 120KB input arrives once")
 check(packets[0].data.length()==120000 and packets[0].peer==2,"payload and authenticated peer preserved")
 a.rtc.send_packet(2,{"type":"battle_snapshot","battle_id":42,"data":"state"})
 check(await until(func():return packets.size()==2),"snapshot uses independent channel")
 b.rtc.send_packet(1,{"type":"battle_input","battle_id":42,"data":"after-restart"})
 a.rtc.connect_peer(2,int(a.rtc.links[2].generation)+1)
 check(await until(func():return packets.size()==3),"pending message survives ICE connection rebuild")
 check(packets.back().data=="after-restart","rebuilt channel preserves stream order")
 check(await until(func():return a.rtc.backlog(2)==0 and b.rtc.backlog(1,0)==0),"application ACKs release pending buffers")
 check(a.rtc.sent_bytes>0 and b.rtc.received_bytes>0,"battle traffic crossed native data channels")
 var before:int=packets.size()
 a.rtc.accept_frame(2,0,{"seq":1,"part":0,"count":9999,"body":PackedByteArray()})
 check(packets.size()==before,"invalid fragment count cannot deliver packet")
 if a.rtc.relay_only:check(a.rtc.relay_candidates>0 and b.rtc.relay_candidates>0,"TURN relay candidates gathered on both peers")
 var catalog=root.get_node("Catalog");var session=root.get_node("Session")
 var model:Dictionary=catalog.model(session.default_config("RGM_79"));var mg:=false;var vulcan:=false
 for w in model.weapons:
  if w.id=="EF_90mmMG":mg=is_equal_approx(w.damageProfile.direct.dp,50)
  if w.id=="Common_DoubleVulcan_MS":vulcan=is_equal_approx(w.damageProfile.direct.dp,25)
 check(mg and vulcan,"machine gun DP minus 25 and head vulcan minus 10")
 var sample={"weapons":[{"category":"he_machine_gun","nativePayload":{"DpDamage":100},"damageProfile":{"direct":{"dp":100},"area":{"dp":75}},"explosionDp":75}]}
 load("res://scripts/core/weapon_balance.gd").apply(sample)
 check(sample.weapons[0].damageProfile.direct.dp==75 and sample.weapons[0].explosionDp==50,"HE machine gun shares the same DP reduction")
 var credentials=load("res://server/turn_credentials.gd").new()
 credentials.config.set_value("turn","urls",PackedStringArray(["turn:example.invalid:3478?transport=udp"]))
 credentials.config.set_value("turn","secret","test-only-secret")
 var servers:Array=credentials.ice_servers(7)
 var expected:String=Marshalls.raw_to_base64(Crypto.new().hmac_digest(HashingContext.HASH_SHA1,"test-only-secret".to_utf8_buffer(),str(servers[0].username).to_utf8_buffer()))
 check(servers[0].credential==expected and not JSON.stringify(servers).contains("test-only-secret"),"TURN credentials signed without disclosing long-term secret")
 a.queue_free();b.queue_free();await process_frame
 print("RTC TRANSPORT failures=",failures);quit(failures)
