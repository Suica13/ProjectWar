#!/usr/bin/env python3
"""Generate TURN secrets locally; never ship credentials with a release."""
import argparse, ipaddress, os, pathlib, secrets
parser=argparse.ArgumentParser()
parser.add_argument("--public-ip", required=True)
parser.add_argument("--output", default=str(pathlib.Path(__file__).resolve().parent))
args=parser.parse_args()
address=ipaddress.ip_address(args.public_ip)
if address.version!=4 or not address.is_global: parser.error("public-ip must be a public IPv4 address")
folder=pathlib.Path(args.output).resolve();folder.mkdir(parents=True,exist_ok=True)
paths=[folder/"turnserver.conf",folder/"server-turn.cfg"]
if any(p.exists() for p in paths):parser.error("Configuration already exists; back it up and remove it explicitly before rotating keys")
secret=secrets.token_hex(32)
template=(pathlib.Path(__file__).parent/"turnserver.conf.template").read_text(encoding="utf-8")
values=[template.replace("PUBLIC_IP",str(address)).replace("SHARED_SECRET",secret),
 '[turn]\nstun_urls=PackedStringArray("stun:%s:3478")\nurls=PackedStringArray("turn:%s:3478?transport=udp")\nsecret="%s"\n' % (address,address,secret)]
for path,value in zip(paths,values):
 fd=os.open(path,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
 with os.fdopen(fd,"w",encoding="utf-8",newline="\n") as handle:handle.write(value)
if os.name=="posix" and os.geteuid()==0:
 os.chown(paths[0],-1,65534);os.chmod(paths[0],0o640)
print("Created turnserver.conf and server-turn.cfg. Secrets were not printed.")
print("On Linux: sudo chgrp 65534 turnserver.conf && sudo chmod 640 turnserver.conf")
