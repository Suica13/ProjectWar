from pathlib import Path
import subprocess,time,sys
root=Path(__file__).resolve().parents[1]
godot='F:/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe'
logs=root/'artifacts/verification'
server_exe=sys.argv[1] if len(sys.argv)>1 else ''
for index,mode in enumerate(['host','server']):
 port=17960+index
 handles=[];processes=[]
 try:
  server_log=(logs/f'network-013-{mode}-server.log').open('w',encoding='utf-8');handles.append(server_log)
  command=[server_exe,'--headless'] if server_exe else [godot,'--headless','--path',str(root),'--script','server/main.gd']
  server=subprocess.Popen(command+['--',f'--port={port}','--bind=127.0.0.1','--mute-audio'],cwd=root,stdout=server_log,stderr=subprocess.STDOUT);processes.append(server)
  time.sleep(1)
  clients=[]
  for role in ['host','guest']:
   log=(logs/f'network-013-{mode}-{role}.log').open('w',encoding='utf-8');handles.append(log)
   process=subprocess.Popen([godot,'--headless','--path',str(root),'--script','tests/network_battle_client.gd','--',f'--role={role}',f'--mode={mode}','--capacity=18',f'--endpoint=127.0.0.1:{port}','--mute-audio'],cwd=root,stdout=log,stderr=subprocess.STDOUT)
   processes.append(process);clients.append((role,process));time.sleep(.3)
  deadline=time.monotonic()+110
  while any(p.poll() is None for _,p in clients) and time.monotonic()<deadline:time.sleep(.25)
  for role,p in clients:
   text=(logs/f'network-013-{mode}-{role}.log').read_text(encoding='utf-8',errors='replace')
   if p.poll()!=0 or '0 failures' not in text or 'SCRIPT ERROR' in text or 'FAIL:' in text:raise RuntimeError(f'{mode}/{role} failed: '+text[-2500:])
   print(mode+'/'+role+': '+text[text.rfind('NETWORK BATTLE'):].strip(),flush=True)
 finally:
  for process in reversed(processes):
   if process.poll() is None:process.terminate()
  for process in processes:
   try:process.wait(timeout=8)
   except subprocess.TimeoutExpired:process.kill()
  for h in handles:h.close()
