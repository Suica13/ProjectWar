from pathlib import Path
import subprocess,time,sys,argparse,threading,socket,select,heapq,random,os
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
parser.add_argument('--udp-host-only',action='store_true',help='Impair only the authority-to-relay link')
parser.add_argument('--host-upload-kbps',type=float,default=0,help='Limit host UDP upload, including IP/UDP headers')
parser.add_argument('--udp-queue-ms',type=int,default=150,help='Drop packets exceeding the simulated uplink queue')
parser.add_argument('--udp-seed',type=int)
parser.add_argument('--host-outage-ms',type=int,default=0,help='Cut only the host UDP link during gameplay, preserving its TCP lobby session')
parser.add_argument('--expect-transfer',action='store_true',help='Check that the authority migrated while the room remained playable')
parser.add_argument('--battle-seconds',type=int,default=15)
parser.add_argument('--hot-join',action='store_true',help='Test a late guest against a fully populated 9v9 battle')
opts=parser.parse_args()
if opts.hot_join and (opts.humans!=2 or opts.client_exe):parser.error('hot join requires two source clients')
server_exe=opts.server_exe
if not 2<=opts.humans<=opts.capacity:parser.error("humans must be between 2 and capacity")
if opts.host_upload_kbps or opts.host_outage_ms:opts.udp_host_only=True
udp_impaired=opts.udp_latency_ms or opts.udp_jitter_ms or opts.udp_loss or opts.host_upload_kbps or opts.host_outage_ms
if opts.client_exe and udp_impaired:parser.error("UDP impairment uses the source client diagnostic port; omit --client-exe for this test")
if opts.host_upload_kbps<0 or opts.udp_queue_ms<1 or not 0<=opts.udp_loss<1 or opts.battle_seconds<15:parser.error("invalid impairment or duration")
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
def udp_proxy(port,target,stop,outage):
 rng=random.Random(port if opts.udp_seed is None else opts.udp_seed)
 next_free=0.0;overflow=0;loss=0;sent=0;peak=0.0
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
    if outage.is_set():continue
    if sock is listener:
     if address not in upstreams:
      up=socket.socket(socket.AF_INET,socket.SOCK_DGRAM);up.bind(('127.0.0.1',0));up.setblocking(False)
      upstreams[address]=up;clients[up]=address
     destination=upstreams[address];target_address=('127.0.0.1',target)
    else:destination=listener;target_address=clients[sock]
    now=time.monotonic()
    due=now
    if sock is listener:
     sent+=len(data)+28
     if opts.host_upload_kbps:
      due=max(next_free,now)+(len(data)+28)*8/(opts.host_upload_kbps*1000)
      if due-now>opts.udp_queue_ms/1000:
       overflow+=1;continue
      next_free=due;peak=max(peak,due-now)
    if rng.random()<opts.udp_loss:
     loss+=1;continue
    serial+=1;delay=max(0,opts.udp_latency_ms+rng.uniform(-opts.udp_jitter_ms,opts.udp_jitter_ms))/1000
    heapq.heappush(queue,(due+delay,serial,destination,data,target_address))
 finally:
  print(f'UDP proxy upload_bytes={sent} overflow={overflow} random_loss={loss} queue_peak_ms={peak*1000:.1f}',flush=True)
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
 udp_thread=None;outage=threading.Event()
 if udp_impaired:
  udp_test_port=port+40
  udp_thread=threading.Thread(target=udp_proxy,args=(udp_test_port,port,stop,outage),daemon=True)
  udp_thread.start()
 def launch(command,log,role):
  profile=logs/('profile-'+role)
  profile.mkdir(exist_ok=True)
  return subprocess.Popen(command,cwd=root,stdout=log,stderr=subprocess.STDOUT,env=dict(os.environ,APPDATA=str(profile)),creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0))
 try:
  server_log=(logs/f'network-013-{mode}-server.log').open('w',encoding='utf-8');handles.append(server_log)
  command=[server_exe,'--headless'] if server_exe else [godot,'--headless','--path',str(root),'--script','server/main.gd']
  server=launch(command+['--',f'--port={port}','--bind=127.0.0.1','--stats-seconds=1','--mute-audio'],server_log,'server');processes.append(server)
  time.sleep(1)
  clients=[]
  for role in ['host']+['guest'+str(i) for i in range(1,opts.humans)]:
   log=(logs/f'network-013-{mode}-{role}.log').open('w',encoding='utf-8');handles.append(log)
   client_command=[opts.client_exe,'--headless'] if opts.client_exe else [godot,'--headless','--path',str(root),'--script','tests/hot_join_client.gd' if opts.hot_join else 'tests/network_battle_client.gd']
   test_port=udp_test_port if role=='host' or not opts.udp_host_only else 0
   process=launch(client_command+['--','--network-smoke',f'--role={role}',f'--mode={mode}',f'--capacity={opts.capacity}',f'--humans={opts.humans}',f'--reconnect={0 if opts.no_reconnect else 1}',f'--endpoint=127.0.0.1:{endpoint_port}',f'--test-udp-port={test_port}',f'--battle-seconds={opts.battle_seconds}','--mute-audio'],log,role)
   processes.append(process);clients.append((role,process));time.sleep(.3)
  deadline=time.monotonic()+95+opts.battle_seconds
  cut_at=None
  while any(p.poll() is None for _,p in clients) and time.monotonic()<deadline:
   if opts.host_outage_ms:
    if cut_at is None and (logs/'network-013-host-host.log').read_text('utf-8',errors='replace').count('NET SAMPLE auth=true')>=2:
     cut_at=time.monotonic()
     outage.set()
    if outage.is_set() and time.monotonic()-cut_at>=opts.host_outage_ms/1000:outage.clear()
   time.sleep(.05 if opts.host_outage_ms else .25)
  if opts.host_outage_ms and cut_at is None:raise RuntimeError('Outage was not exercised')
  for role,p in clients:
   text=(logs/f'network-013-{mode}-{role}.log').read_text(encoding='utf-8',errors='replace')
   for line in text.splitlines():
    if line.startswith(('SNAPSHOT AGE','LINK SAMPLE')):print(role,line,flush=True)
   if p.poll()!=0 or '0 failures' not in text or 'ERROR:' in text or 'FAIL:' in text:raise RuntimeError(f'{mode}/{role} failed: '+text[-2500:])
   if (opts.host_outage_ms or opts.no_reconnect) and not opts.hot_join and role=='host':
    migrated='NET SAMPLE auth=false' in text
    if migrated!=opts.expect_transfer:raise RuntimeError(f'Unexpected authority after outage, migrated={migrated}')
   print(mode+'/'+role+': '+text[text.rfind('NETWORK BATTLE'):].strip(),flush=True)
  server_text=(logs/f'network-013-{mode}-server.log').read_text(encoding='utf-8',errors='replace')
  if server.poll() is not None or 'ERROR:' in server_text:
   raise RuntimeError('Unexpected server issue: '+server_text[-1500:])
  if opts.host_outage_ms and server_text.count('BATTLE HANDOFF')!=int(opts.expect_transfer):
   raise RuntimeError('Incorrect number of UDP handoffs: '+server_text[-1000:])
 finally:
  stop.set()
  if udp_thread:udp_thread.join(2)
  for process in reversed(processes):
   if process.poll() is None:process.terminate()
  for process in processes:
   try:process.wait(timeout=8)
   except subprocess.TimeoutExpired:process.kill()
  for h in handles:h.close()

if __name__=='__main__':run_host_battle()
