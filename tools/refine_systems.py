from pathlib import Path
p=Path('scripts/components/combat_effects.gd');s=p.read_text('utf-8-sig').replace('z_index = -1 if ground_pass else 400','z_index = 0 if ground_pass else 400');p.write_text(s,'utf-8')
p=Path('scripts/components/unit_abilities.gd');s=p.read_text('utf-8-sig').replace('and not actor.arsenal.attacking() and actor.energy', 'and not actor.arsenal.melee_active() and actor.arsenal.jobs.is_empty() and actor.energy');p.write_text(s,'utf-8')
