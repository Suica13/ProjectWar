extends SceneTree
# Use a separate, dedicated server process so client FPS and relay sleep
# cannot fall in lockstep. Report both the wire RTT and time to UI delivery.
func _initialize():
 call_deferred("run")

func report(label:String, samples:Array):
 samples.sort()
 print("LOBBY ",label," n=",samples.size()," p50_ms=",samples[samples.size()/2]," p95_ms=",samples[floori(samples.size()*0.95)]," samples=",samples)

func run():
 create_timer(25).timeout.connect(func():push_error("Lobby probe timeout");quit(1))
 var client=root.get_node("LobbyClient")
 var port:=19464
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with("--port="):port=int(arg.get_slice("=",1))
 var endpoint:="127.0.0.1:"+str(port)
 client.servers=[{"address":endpoint}]
 Engine.max_fps=60
 var browser:=[]
 for i in 8:
  client.refresh_servers()
  while not client.probes.is_empty():await process_frame
  if client.servers[0].state!="在线":
   push_error("No loopback status response");quit(1);return
  browser.append(client.servers[0].latency)
 report("browser",browser)
 client.connect_server(endpoint,"LatencyProbe")
 while client.latency_ms<0:await process_frame
 print("LOBBY welcome_ms=",client.latency_ms)
 for fps in [60,120]:
  Engine.max_fps=fps
  var samples:=[]
  var delivery:=[]
  for i in 32:
   for pause in 2+i%4:await process_frame
   client.latency_ms=-1
   var started:=Time.get_ticks_msec()
   client.ping()
   while client.latency_ms<0:await client.changed
   samples.append(client.latency_ms)
   delivery.append(Time.get_ticks_msec()-started)
  report("ping fps="+str(fps),samples)
  report("UI delivery fps="+str(fps),delivery)
 client.disconnect_server()
 await process_frame
 quit()
