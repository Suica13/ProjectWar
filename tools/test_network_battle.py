from pathlib import Path
import subprocess,time,sys,argparse,threading,socket,select,heapq,random
from concurrent.futures import ThreadPoolExecutor
root=Path(__file__).resolve().parents[1]
godot='F:/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe'
logs=root/'Tester/network';logs.mkdir(parents=True,exist_ok=True)
parser=argparse.ArgumentParser()
parser.add_argument('server_exe',nargs='?',default='')
parser.add_argument('--client-exe',default='')
parser.add_argument('--latency-ms',type=float,default=0)
parser.add_argument('--no-reconnect',action='store_true')
parser.add_argument('--humans',type=int,default=2)
parser.add_argument('--capacity',type=int,default=18)
parser.add_argument('--port-base',type=int,default=17960)
parser.add_argument('--bandwidth-kbps',type=float,default=0)
parser.add_argument('--log-directory',default='Tester/network')
parser.add_argument('--udp-latency-ms',type=float,default=0)
parser.add_argument('--udp-jitter-ms',type=float,default=0)
parser.add_argument('--udp-loss',type=float,default=0)
parser.add_argument('--hot-join',action='store_true',help='Test a late guest against a fully populated 9v9 battle')
opts=parser.parse_args()
if opts.hot_join and (opts.humans!=2 or opts.client_exe):parser.error('hot join requires two source clients')
server_exe=opts.server_exe
if not 2<=opts.humans<=opts.capacity:parser.error("humans must be between 2 and capacity")
if opts.client_exe and (opts.udp_latency_ms or opts.udp_jitter_ms or opts.udp_loss):parser.error("UDP impairment uses the source client diagnostic port; omit --client-exe for this test")
logs=root/opts.log_directory;logs.mkdir(parents=True,exist_ok=True)
# Optional ordered TCP impairment proxy: latency in each direction, no packet reordering.
def proxy(port,target,stop):
 listener=socket.socket();listener.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
 listener.bind(('127.0.0.1',port));listener.listen();listener.settimeout(.2)
 def forward(source,destination):
  try:
   source.settimeout(.3)
   while not stop.is_set():
    try:data=source.recv(65536)
    except socket.timeout:continue
    if not data:break
    time.sleep(opts.latency_ms/1000+(len(data)*8/(opts.bandwidth_kbps*1000) if opts.bandwidth_kbps else 0))
    destination.sendall(data)
  except OSError:pass
  finally:
   try:destination.shutdown(socket.SHUT_WR)
   except OSError:pass
 def client(connection):
  upstream=socket.create_connection(('127.0.0.1',target))
  t=threading.Thread(target=forward,args=(connection,upstream),daemon=True);t.start()
  forward(upstream,connection);t.join(2);connection.close();upstream.close()
 while not stop.is_set():
  try:connection,_=listener.accept()
  except socket.timeout:continue
  threading.Thread(target=client,args=(connection,),daemon=True).start()
 listener.close()
def udp_proxy(port,target,stop):
 rng=random.Random(port)
 listener=socket.socket(socket.AF_INET,socket.SOCK_DGRAM);listener.bind(('127.0.0.1',port));listener.setblocking(False)
 upstreams={};clients={};queue=[];serial=0
 try:
  while not stop.is_set():
   now=time.monotonic()
   while queue and queue[0][0]<=now:
    _,_,sock,data,address=heapq.heappop(queue)
    try:sock.sendto(data,address)
    except OSError:pass
   ready,_,_=select.select([listener,*clients],[],[],.002)
   for sock in ready:
    try:data,address=sock.recvfrom(65536)
    except (ConnectionResetError,BlockingIOError):continue
    if sock is listener:
     if address not in upstreams:
      up=socket.socket(socket.AF_INET,socket.SOCK_DGRAM);up.bind(('127.0.0.1',0));up.setblocking(False)
      upstreams[address]=up;clients[up]=address
     destination=upstreams[address];target_address=('127.0.0.1',target)
    else:destination=listener;target_address=clients[sock]
    if rng.random()<opts.udp_loss:continue
    serial+=1;delay=max(0,opts.udp_latency_ms+rng.uniform(-opts.udp_jitter_ms,opts.udp_jitter_ms))/1000
    heapq.heappush(queue,(time.monotonic()+delay,serial,destination,data,target_address))
 finally:
  listener.close()
  for sock in clients:sock.close()
def run_host_battle():
 mode='host'
 port=opts.port_base
 handles=[];processes=[];stop=threading.Event();endpoint_port=port
 if opts.latency_ms>0 or opts.bandwidth_kbps>0:
  endpoint_port=port+20
  threading.Thread(target=proxy,args=(endpoint_port,port,stop),daemon=True).start()
 udp_test_port=0
 if opts.udp_latency_ms or opts.udp_jitter_ms or opts.udp_loss:
  udp_test_port=port+40
  threading.Thread(target=udp_proxy,args=(udp_test_port,port,stop),daemon=True).start()
 try:
  server_log=(logs/f'network-013-{mode}-server.log').open('w',encoding='utf-8');handles.append(server_log)
  command=[server_exe,'--headless'] if server_exe else [godot,'--headless','--path',str(root),'--script','server/main.gd']
  server=subprocess.Popen(command+['--',f'--port={port}','--bind=127.0.0.1','--mute-audio'],cwd=root,stdout=server_log,stderr=subprocess.STDOUT);processes.append(server)
  time.sleep(1)
  clients=[]
  for role in ['host']+['guest'+str(i) for i in range(1,opts.humans)]:
   log=(logs/f'network-013-{mode}-{role}.log').open('w',encoding='utf-8');handles.append(log)
   client_command=[opts.client_exe,'--headless'] if opts.client_exe else [godot,'--headless','--path',str(root),'--script','tests/hot_join_client.gd' if opts.hot_join else 'tests/network_battle_client.gd']
   process=subprocess.Popen(client_command+['--','--network-smoke',f'--role={role}',f'--mode={mode}',f'--capacity={opts.capacity}',f'--humans={opts.humans}',f'--reconnect={0 if opts.no_reconnect else 1}',f'--endpoint=127.0.0.1:{endpoint_port}',f'--test-udp-port={udp_test_port}','--mute-audio'],cwd=root,stdout=log,stderr=subprocess.STDOUT)
   processes.append(process);clients.append((role,process));time.sleep(.3)
  deadline=time.monotonic()+110
  while any(p.poll() is None for _,p in clients) and time.monotonic()<deadline:time.sleep(.25)
  for role,p in clients:
   text=(logs/f'network-013-{mode}-{role}.log').read_text(encoding='utf-8',errors='replace')
   if p.poll()!=0 or '0 failures' not in text or 'ERROR:' in text or 'FAIL:' in text:raise RuntimeError(f'{mode}/{role} failed: '+text[-2500:])
   print(mode+'/'+role+': '+text[text.rfind('NETWORK BATTLE'):].strip(),flush=True)
 finally:
  stop.set()
  for process in reversed(processes):
   if process.poll() is None:process.terminate()
  for process in processes:
   try:process.wait(timeout=8)
   except subprocess.TimeoutExpired:process.kill()
  for h in handles:h.close()

if __name__=='__main__':run_host_battle()
