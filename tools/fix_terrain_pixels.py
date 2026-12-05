from pathlib import Path
p=Path('scripts/city_map.gd');s=p.read_text(encoding='utf-8').replace('sprite.region_rect = Rect2(padding, padding, chunk.width, chunk.height)','var pixels := sprite.texture.get_size() - Vector2.ONE * padding * 2\n\t\tsprite.region_rect = Rect2(Vector2.ONE * padding, pixels)\n\t\tsprite.scale = Vector2(chunk.width, chunk.height) / pixels');
s=s.replace('sprite.scale = Vector2(item.width, item.height) / sprite.texture.get_size()', '''if item.has("atlasCell"):
			sprite.hframes = 4; sprite.vframes = 4; sprite.frame = int(item.atlasCell)
		sprite.scale = Vector2(item.width, item.height) / (sprite.texture.get_size() / Vector2(sprite.hframes, sprite.vframes))
		sprite.offset = Vector2((0.5-float(item.get("pivotX",0.5))) * sprite.texture.get_width()/sprite.hframes, (0.5-float(item.get("pivotY",0.5))) * sprite.texture.get_height()/sprite.vframes)''');p.write_text(s,encoding='utf-8')
p=Path('scripts/ui/map_cache.gd');s=p.read_text(encoding='utf-8');s=s.replace('Rect2(Vector2.ONE * float(chunk.get("padding", 0)), Vector2(chunk.width, chunk.height))','Rect2(Vector2.ONE * float(chunk.get("padding", 0)), tex.get_size()-Vector2.ONE*float(chunk.get("padding",0))*2)');s=s.replace('painter.draw_texture_rect(load("res://assets/" + item.file), Rect2(-Vector2(item.width, item.height) * factor / 2, Vector2(item.width, item.height) * factor), false)', '''var tex = load("res://assets/" + item.file)
   var dest := Rect2(-Vector2(item.width,item.height)*Vector2(item.get("pivotX",0.5),item.get("pivotY",0.5))*factor,Vector2(item.width,item.height)*factor)
   if item.has("atlasCell"):
    var cell: Vector2 = tex.get_size()/4; var index := int(item.atlasCell)
    painter.draw_texture_rect_region(tex,dest,Rect2(Vector2(index%4,index/4)*cell,cell))
   else: painter.draw_texture_rect(tex,dest,false)''');s=s.replace('atlas.disable_3d = true','atlas.disable_3d = true; atlas.use_hdr_2d = true');p.write_text(s,encoding='utf-8')
# The atlas texture is already sampled by default in canvas shader COLOR; do not multiply it twice.
p=Path('scripts/ui/radar_scan.gdshader');s=p.read_text(encoding='utf-8').replace('COLOR = tex * COLOR;','COLOR = tex;');p.write_text(s,encoding='utf-8')
# Set explicit compact weapon-panel dimensions: old HBox minimum width otherwise survives VBox conversion.
p=Path('scenes/battle/pages/battle_hud.tscn');s=p.read_text(encoding='utf-8').replace('offset_left = -620.0','offset_left = -320.0').replace('offset_top = -76.0','offset_top = -126.0');p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_screen.gd');s=p.read_text(encoding='utf-8').replace('weapon_bar.position = Vector2(width', 'weapon_bar.size = Vector2(300,0)\n\tweapon_bar.position = Vector2(width');s=s.replace('hud.get_node("Abilities").visible = not deploying','hud.get_node("Abilities").visible = not deploying\n\thud.get_node("Abilities/Lock").visible = touch_mode');p.write_text(s,encoding='utf-8')
