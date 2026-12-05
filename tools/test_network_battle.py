from pathlib import Path
import subprocess,time,sys,argparse,threading,socket
from concurrent.futures import ThreadPoolExecutor
root=Path(__file__).resolve().parents[1]
godot='F:/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe'
logs=root/'Tester/network';logs.mkdir(parents=True,exist_ok=True)
parser=argparse.ArgumentParser()
parser.add_argument('server_exe',nargs='?',default='')
parser.add_argument('--latency-ms',type=float,default=0)
parser.add_argument('--capacity',type=int,default=18)
parser.add_argument('--port-base',type=int,default=17960)
parser.add_argument('--bandwidth-kbps',type=float,default=0)
parser.add_argument('--log-directory',default='Tester/network')
opts=parser.parse_args();server_exe=opts.server_exe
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
for index,mode in enumerate(['host','server']):
 port=opts.port_base+index
 handles=[];processes=[];stop=threading.Event();endpoint_port=port
 if opts.latency_ms>0 or opts.bandwidth_kbps>0:
  endpoint_port=port+20
  threading.Thread(target=proxy,args=(endpoint_port,port,stop),daemon=True).start()
 try:
  server_log=(logs/f'network-013-{mode}-server.log').open('w',encoding='utf-8');handles.append(server_log)
  command=[server_exe,'--headless'] if server_exe else [godot,'--headless','--path',str(root),'--script','server/main.gd']
  server=subprocess.Popen(command+['--',f'--port={port}','--bind=127.0.0.1','--mute-audio'],cwd=root,stdout=server_log,stderr=subprocess.STDOUT);processes.append(server)
  time.sleep(1)
  clients=[]
  for role in ['host','guest']:
   log=(logs/f'network-013-{mode}-{role}.log').open('w',encoding='utf-8');handles.append(log)
   process=subprocess.Popen([godot,'--headless','--path',str(root),'--script','tests/network_battle_client.gd','--',f'--role={role}',f'--mode={mode}',f'--capacity={opts.capacity}',f'--endpoint=127.0.0.1:{endpoint_port}','--mute-audio'],cwd=root,stdout=log,stderr=subprocess.STDOUT)
   processes.append(process);clients.append((role,process));time.sleep(.3)
  deadline=time.monotonic()+110
  while any(p.poll() is None for _,p in clients) and time.monotonic()<deadline:time.sleep(.25)
  for role,p in clients:
   text=(logs/f'network-013-{mode}-{role}.log').read_text(encoding='utf-8',errors='replace')
   if p.poll()!=0 or '0 failures' not in text or 'SCRIPT ERROR' in text or 'FAIL:' in text:raise RuntimeError(f'{mode}/{role} failed: '+text[-2500:])
   print(mode+'/'+role+': '+text[text.rfind('NETWORK BATTLE'):].strip(),flush=True)
 finally:
  stop.set()
  for process in reversed(processes):
   if process.poll() is None:process.terminate()
  for process in processes:
   try:process.wait(timeout=8)
   except subprocess.TimeoutExpired:process.kill()
  for h in handles:h.close()
