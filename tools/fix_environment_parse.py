from pathlib import Path
for name in ['scripts/combat_actor.gd','scripts/battle_world.gd']:
 p=Path(name);s=p.read_text('utf-8-sig').replace('const Environment =','const UnitEnvironment =').replace('Environment.step','UnitEnvironment.step').replace('actor.Environment.silhouette','actor.UnitEnvironment.silhouette');p.write_text(s,'utf-8')
p=Path('scripts/core/game_audio.gd');s=p.read_text('utf-8-sig').replace('\n underwater = wet','\n\tunderwater = wet').replace('\n water_filter.cutoff_hz = lerpf','\n\twater_filter.cutoff_hz = lerpf');p.write_text(s,'utf-8')
