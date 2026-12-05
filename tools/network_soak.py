"""Time-bounded, muted connection/migration soak; all output stays in Tester."""
from pathlib import Path
import argparse,subprocess,time,json,shutil
root=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser();p.add_argument('--seconds',type=int,default=1800);p.add_argument('--log-directory',default='Tester/network-soak');args=p.parse_args()
logs=root/args.log_directory;logs.mkdir(parents=True,exist_ok=True)
start=time.monotonic();results=[];iteration=0
while time.monotonic()-start<args.seconds:
 latency=[0,75,125][iteration%3];capacity=[18,36][iteration%2]
 output=logs/f'round-{iteration:02d}.log'
 with output.open('w',encoding='utf-8') as log:
  result=subprocess.run(['python',str(root/'tools/test_network_battle.py'),'--latency-ms',str(latency),'--capacity',str(capacity)],cwd=root,stdout=log,stderr=subprocess.STDOUT,timeout=250)
 item={'round':iteration,'latency_one_way_ms':latency,'capacity':capacity,'ok':result.returncode==0,'elapsed_seconds':round(time.monotonic()-start,1)}
 results.append(item);print(json.dumps(item),flush=True)
 (logs/'summary.json').write_text(json.dumps(results,indent=2),encoding='utf-8')
 shutil.copytree(root/'Tester/network',logs/f'round-{iteration:02d}',dirs_exist_ok=True)
 if result.returncode:raise SystemExit(result.returncode)
 iteration+=1
print('NETWORK SOAK COMPLETE',round(time.monotonic()-start,1),'seconds',flush=True)
