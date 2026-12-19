"""Build isolated client stages; preserve the user's editor settings and signing key."""
from pathlib import Path
import os, subprocess, shutil, json, secrets, hashlib, zipfile, argparse
root=Path(__file__).resolve().parents[1]
godot=Path('F:/Godot_v4.7.2-stable_mono_win64/Godot_v4.7.2-stable_mono_win64_console.exe')
sdk=Path('F:/unity3D/6000.3.16f1/Editor/Data/PlaybackEngines/AndroidPlayer/SDK')
java=sdk.parent/'OpenJDK'
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--test', action='store_true', help='Write test packages to Tester instead of build')
parser.add_argument('--windows-only', action='store_true', help='Build only the matching Windows client')
args=parser.parse_args()
(root/"Tester").mkdir(exist_ok=True)
(root/"Tester/.gdignore").touch()
version=next(line.split('"')[1] for line in (root/'project.godot').read_text(encoding='utf-8').splitlines() if line.startswith('config/version='))
stage=root/'Tester'/f'client-stage-managed-{version}'
out=root/('Tester' if args.test else 'build')/f'ProjectWar-{version}'
logs=root/'Tester/logs'
for p in [stage,out,logs]:p.mkdir(parents=True,exist_ok=True)
for folder in ['scripts','resources','data','assets','shaders','scenes','addons']:
 shutil.copytree(root/folder,stage/folder,dirs_exist_ok=True,ignore=shutil.ignore_patterns('~*','*.TMP'))
for f in ['project.godot','ProjectWar.csproj','ProjectWar.sln','export_presets.cfg','icon.svg','icon.svg.import']:shutil.copy2(root/f,stage/f)
subprocess.run(['powershell.exe','-NoProfile','-ExecutionPolicy','Bypass','-File',str(root/'tools/build_managed.ps1'),
                '-Godot',str(godot),'-ProjectRoot',str(stage)],check=True)
# A separate APPDATA tree means exporting cannot overwrite the live editor's settings.
env=os.environ.copy();config=root/'Tester/export-config';settings=config/'Godot';settings.mkdir(parents=True,exist_ok=True)
env['APPDATA']=str(config);env['JAVA_HOME']=str(java);env['ANDROID_HOME']=str(sdk)
(settings/'editor_settings-4.7.tres').write_text('[gd_resource type="EditorSettings" format=3]\n[resource]\nexport/android/java_sdk_path="'+java.as_posix()+'"\nexport/android/android_sdk_path="'+sdk.as_posix()+'"\n',encoding='utf-8')
templates=Path(os.environ['APPDATA'])/'Godot/export_templates/4.7.2.stable.mono'
# Explicit matching templates avoid touching the installed templates directory.
preset=(stage/'export_presets.cfg').read_text(encoding='utf-8').replace('custom_template/release=""','custom_template/release="'+(templates/'windows_release_x86_64.exe').as_posix()+'"',1)
ix=preset.index('[preset.1.options]');preset=preset[:ix]+preset[ix:].replace('custom_template/release=""','custom_template/release="'+(templates/'android_release.apk').as_posix()+'"')
(stage/'export_presets.cfg').write_text(preset,encoding='utf-8')
if not args.windows_only:
 keys=root/'build/private-signing';keys.mkdir(parents=True,exist_ok=True);credentials=keys/'android.json'
 if not credentials.exists():
  secret={'alias':'projectwar','password':secrets.token_urlsafe(24)};credentials.write_text(json.dumps(secret),encoding='utf-8')
  subprocess.run([str(java/'bin/keytool.exe'),'-genkeypair','-keystore',str(keys/'projectwar.keystore'),'-storepass',secret['password'],'-keypass',secret['password'],'-alias',secret['alias'],'-keyalg','RSA','-keysize','2048','-validity','10000','-dname','CN=ProjectWar'],check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
 secret=json.loads(credentials.read_text());env.update(GODOT_ANDROID_KEYSTORE_RELEASE_PATH=str(keys/'projectwar.keystore'),GODOT_ANDROID_KEYSTORE_RELEASE_USER=secret['alias'],GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=secret['password'])

def run(label,args):
 for attempt in range(3):
  log_path=logs/(label+('-retry'+str(attempt) if attempt else '')+'.log')
  with log_path.open('w',encoding='utf-8') as log:
   result=subprocess.run([str(godot),'--headless','--path',str(stage),*args],env=env,stdout=log,stderr=subprocess.STDOUT)
  text=log_path.read_text(encoding='utf-8',errors='replace')
  if not result.returncode and 'SCRIPT ERROR:' not in text and 'Export failed' not in text:
   print(label+' PASS',flush=True);return
  if 'Godot.GodotObject.Finalize' not in text:break
  print(label+' retrying Mono shutdown failure',flush=True)
 raise RuntimeError(label+' failed; see '+str(log_path))
run('client-release-import',['--editor','--import'])
windows=out/'Windows';windows.mkdir(exist_ok=True)
run('client-windows-export',['--export-release','Windows Desktop',str(windows/'ProjectWar.exe')])
if not args.windows_only:run('client-android-export',['--export-release','Android',str(out/f'ProjectWar-{version}-Android.apk')])
shutil.make_archive(str(out/f'ProjectWar-{version}-Windows-x64'),'zip',windows)
with (out/'SHA256SUMS.txt').open('w',encoding='ascii') as manifest:
 for p in sorted(out.iterdir()):
  if p.suffix in ['.zip','.apk']:manifest.write(hashlib.sha256(p.read_bytes()).hexdigest()+'  '+p.name+'\n')
print('CLIENT_OUTPUT='+str(out),flush=True)
