from pathlib import Path
p=Path('scripts/components/environment_effects.gd');s=p.read_text('utf-8-sig').replace('var width := 150.0','var width: float = 150.0');p.write_text(s,'utf-8')
p=Path('scripts/deployment_map.gd');s=p.read_text('utf-8-sig').replace('var center := Vector2(4800,3000)','var center := Vector2(map.width,map.height)/2');p.write_text(s,'utf-8')
