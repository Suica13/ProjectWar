from pathlib import Path
p=Path('project.godot');s=p.read_text(encoding='utf8').replace('[autoload]\n','[autoload]\n\nCatalog="*res://scripts/core/catalog.gd"\n');p.write_text(s,encoding='utf8')
p=Path('tools/import-catalog.mjs');s=p.read_text(encoding='utf8').replace("out[k]=typeof v==='string'", "out[k]=k==='attackTextures'?structuredClone(v):typeof v==='string'");p.write_text(s,encoding='utf8')