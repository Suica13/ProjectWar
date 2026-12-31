"""Build a disposable, non-networked test project under the ignored Tester tree."""
import os
from pathlib import Path
import shutil

here = Path(__file__).resolve().parent
root = here.parents[2]
work = root / "Tester" / "Thousand" / "batch_work"
if not (root / "project.godot").is_file() or not work.resolve().is_relative_to(root):
    raise RuntimeError("Unexpected project root or redirected test output")
work.mkdir(parents=True, exist_ok=True)
os.chdir(root)

def copy(source, destination):
    src, dst = Path(source), Path(destination)
    if not dst.is_file() or src.stat().st_size != dst.stat().st_size or src.stat().st_mtime_ns != dst.stat().st_mtime_ns:
        shutil.copy2(src, dst)
    return str(dst)

for folder in ("assets", "addons", "data", "resources", "scenes", "scripts", "shaders", "maps", ".godot/imported"):
    shutil.copytree(root/folder,work/folder,dirs_exist_ok=True,copy_function=copy)
for item in [Path(".godot")/bound for bound in ("uid_cache.bin","extension_list.cfg","global_script_class_cache.cfg","scene_groups_cache.cfg")]:
    if item.is_file(): copy(item,work/item)
for p in Path(".godot/editor").glob("filesystem_cache*"):
    (work/p.parent).mkdir(exist_ok=True)
    copy(p,work/p)
for name in ("ProjectWar.csproj", "ProjectWar.sln"):
    copy(name,work/name)
dst = work / "scripts" / "batch"
dst.mkdir(exist_ok=True)
for file in here.glob("*.cs"):
    if file.name != "Program.cs" and not file.stem.endswith("Checks"): copy(file,dst/file.name)
if (here/"view").is_dir(): shutil.copytree(here/"view",dst,dirs_exist_ok=True,copy_function=copy)
def substitute(file,old,new,stop=None):
    txt = (root/file).read_text(encoding="utf8")
    if stop: txt = txt.split(stop,1)[0]
    if txt.count(old)!=1: raise RuntimeError("Changed project layout: "+file)
    (work/file).write_text(txt.replace(old,new),encoding="utf8")
substitute("project.godot","res://scenes/main_menu/menu.tscn","res://scripts/batch/BatchArena.tscn")
# Retain normal test exclusions. No editor tool, server or updater is required.
(work/"export_presets.cfg").write_text((root/"export_presets.cfg").read_text(encoding="utf8").split("[preset.1]")[0],encoding="utf8")
(work/"NuGet.Config").write_text('<configuration><packageSources><clear/><add key="local" value="'+(Path.home()/'.nuget/packages').as_posix()+'"/></packageSources></configuration>')
print(work)
