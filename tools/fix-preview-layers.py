from pathlib import Path
r=Path('F:/GodotProject/project-war')
p=r/'scripts/combat_actor.gd';s=p.read_text('utf-8');s=s.replace('\tvisual.model = model\n\tvisual.weapon_slot = slot','\tarsenal.combo = -1; arsenal.special_stage = {}\n\tvisual.model = model\n\tvisual.weapon_slot = slot');p.write_text(s,'utf-8')
p=r/'scripts/ui/unit_preview.gd';s=p.read_text('utf-8').replace('var background: Texture2D','var background: Texture2D\nvar hangar: Sprite2D')
s=s.replace('\tvisual = Visual.new()','\thangar = Sprite2D.new(); viewport.add_child(hangar)\n\tvisual = Visual.new()')
s=s.replace('\tvar bounds := Rect2', '\thangar.texture = background; hangar.position = size / 2; hangar.scale = size / background.get_size()\n\tvar bounds := Rect2')
s=s.replace('\tdraw_texture_rect(background, Rect2(Vector2.ZERO, size), false, Color(0.75, 0.8, 0.85))','')
p.write_text(s,'utf-8')