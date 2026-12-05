from pathlib import Path
p=Path('tests/environment_revision.gd');s=p.read_text('utf-8-sig').replace('.size()==6,spec.id+" six headquarters without duplication"','.size()==session.city.bases.size(),spec.id+" original headquarters count without duplication"');p.write_text(s,'utf-8')
p=Path('scripts/core/game_audio.gd');s=p.read_text('utf-8-sig').replace('\tfor name in ["Sfx","Footsteps","Propulsion"]:', '\tAudioServer.move_bus(environment_bus,1)\n\tfor name in ["Sfx","Footsteps","Propulsion"]:');p.write_text(s,'utf-8')
p=Path('scripts/components/propulsion_effects.gd');s=p.read_text('utf-8-sig');a=s.index('  for i in range(12):');b=s.index(' for p in trails:',a);s=s[:a]+'''  var count := 36 if burst.ignition else 48
  for i in range(count):
   var rear: bool = i%2 == 1
   var index := i/2; var wave := index%2
   var age: float = burst.age-wave*0.055
   var life := 0.38+fposmod(sin(i*51.7)*43758.5453,1)*0.22
   if age < 0 or age >= life: continue
   var spread := (float(index/2)/float(count/4-1)-0.5)*PI*0.92
   var angle: float = burst.angle+(PI if rear else 0)+spread
   var direction := Vector2.from_angle(angle)
   var speed := (240 if rear else 155) if burst.ignition else 210
   var start: Vector2 = burst.point+Vector2(-8 if rear else 8,-13 if spread<0 else 13).rotated(burst.angle)
   var velocity: Vector2 = direction*(speed+fposmod(sin(i*13.7)*43758.5453,1)*45)
   var head: Vector2 = start+velocity*(1-exp(-2.6*age))/2.6+direction*sin(age*14)*9*exp(-age*3)-Vector2(0,maxf(0,55*age-180*age*age))
   var tail_age := maxf(0,age-0.03)
   var tail: Vector2 = start+velocity*(1-exp(-2.6*tail_age))/2.6+direction*sin(tail_age*14)*9*exp(-tail_age*3)-Vector2(0,maxf(0,55*tail_age-180*tail_age*tail_age))
   var color := Color("fff1ba") if age<life*0.3 else Color("edaa49")
   color.a = pow(1-age/life,1.3)
   draw_line(tail,head,color,1.2,true)
'''+s[b:];p.write_text(s,'utf-8')
p=Path('tools/verify.ps1');s=p.read_text('utf-8-sig').replace("'combat_revision',", "'combat_revision', 'environment_revision',");p.write_text(s,'utf-8')
