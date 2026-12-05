from pathlib import Path
r=Path('F:/GodotProject/project-war')
p=r/'scripts/combat_actor.gd';s=p.read_text('utf-8').replace('arsenal.combo = -1; arsenal.special_stage = {}\n\tvisual.model', 'arsenal.reset(); abilities.reset()\n\tvisual.model',1);p.write_text(s,'utf-8')
p=r/'scripts/gm_visual.gd';s=p.read_text('utf-8').replace('if actor.arsenal.reloads[actor.slot] > 0 and native.has("reload"):', 'if actor.slot < actor.arsenal.reloads.size() and actor.arsenal.reloads[actor.slot] > 0 and native.has("reload"):');p.write_text(s,'utf-8')
p=r/'scripts/battle_screen.gd';s=p.read_text('utf-8').replace('settings.theme = theme; hud.add_child(settings))','settings.theme = theme; hud.add_child(settings)\n\t\tset_process_input(false); settings.closed.connect(func(): set_process_input(true)))')
s=s.replace('button.text = "[%s] %s\\n%s"', 'if player.arsenal.secondary_charge_slot == slot: resource = "蓄力 %d%%" % mini(100, int(player.arsenal.secondary_charge / maxf(0.1, float(data.get("chargeSeconds", 1))) * 100))\n\tbutton.text = "[%s] %s\\n%s"')
p.write_text(s,'utf-8')