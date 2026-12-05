from pathlib import Path
p=Path('scripts/components/unit_environment.gd');s=p.read_text('utf-8-sig');s+='''
static func mobility(actor) -> float:
 var key := "space" if actor.in_space else ("water" if actor.submerged else ("air" if actor.abilities.flying else "ground"))
 if key == "ground":
  var map: Dictionary = Session.city
  var x := floori(actor.position.x/float(map.tileWidth)); var y := floori(actor.position.y/float(map.tileHeight))
  if x >= 0 and y >= 0 and x < int(map.columns) and y < int(map.get("rows",0)):
   for terrain in ["mountain","forest"]:
    var mask: String = map.get(terrain+"TileMask","")
    if not mask.is_empty() and mask[y*int(map.columns)+x] == "1": key = terrain; break
 var stats: Dictionary = actor.model.unit.get("stats",{}).get("adaptability",actor.model.unit.get("sourceStats",{}).get("adaptability",{}))
 return maxf(0,float(stats.get(key,100)))/100.0
''';p.write_text(s,'utf-8')
p=Path('scripts/components/unit_motor.gd');s=p.read_text('utf-8-sig').replace('speed *= actor.abilities.speed_multiplier()','speed *= actor.UnitEnvironment.mobility(actor) * actor.abilities.speed_multiplier()');p.write_text(s,'utf-8')
p=Path('scripts/battle_world.gd');s=p.read_text('utf-8-sig');a=s.index('\tif int(Session.room.get("spawn", 0)) == 0:');b=s.index('\tvar counts :=',a);s=s[:a]+'''\tspawn_origins.clear()
	for team in range(2):
		var base: Dictionary = Session.city.bases.filter(func(item): return int(item.owner) == team)[0]
		spawn_origins.append(Vector2(base.x,base.y))
'''+s[b:];p.write_text(s,'utf-8')
p=Path('scripts/ui/offline_room.gd');s=p.read_text('utf-8-sig').replace('func refresh():','func refresh():\n $Actions/Summary.text = "阵营战 / " + str(Session.city.name)');p.write_text(s,'utf-8')
p=Path('scripts/combat_actor.gd');s=p.read_text('utf-8-sig').replace('if not clash.is_empty(): return','if not clash.is_empty():\n\t\tUnitEnvironment.step(self,delta); return').replace('\tif entry_remaining > 0:','\tif entry_remaining > 0:\n\t\tover_water = UnitEnvironment.water_at(Session.city,position)');p.write_text(s,'utf-8')
p=Path('scripts/ui/screen_effects.gd');s=p.read_text('utf-8-sig').replace('\tif actor.hp > 0:','''	if actor.hp > 0:
		if actor.submerged:
			for i in range(16):
				var y := size.y-fmod(world.elapsed*28+i*79,size.y+40)
				var x := size.x-15-(i%4)*13 if i%2 else 15+(i%4)*13
				draw_arc(Vector2(x+sin(world.elapsed+i)*4,y),2+i%3,0,TAU,12,Color(0.64,0.85,0.89,0.33),1.4,true)
		if actor.elevation > 10 and not actor.in_space and world.environment_fx.cloud != null:
			var strength := clampf((actor.elevation-10)/20,0,1)*clampf((actor.velocity.length()-35)/240,0,1)
			var extent := size.length()*0.6
			draw_set_transform(size/2,actor.velocity.angle())
			for i in range(14):
				var x := extent-fmod(world.elapsed*(60+actor.velocity.length()*0.9)+i*173,extent*2)
				var y := (1 if i%2 else -1)*(size.y*0.22+fmod(i*47,size.y*0.3))+sin(world.elapsed*1.2+i)*9
				draw_texture_rect(world.environment_fx.cloud,Rect2(x-90,y-12,180+(i%3)*35,24+(i%4)*5),false,Color(1,1,1,strength*pow(sin(PI*(x+extent)/(extent*2)),2)*0.65))
			draw_set_transform(Vector2.ZERO)
''');p.write_text(s,'utf-8')
