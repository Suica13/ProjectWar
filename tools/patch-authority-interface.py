from pathlib import Path
r=Path('F:/GodotProject/project-war')
p=r/'scripts/battle_world.gd';s=p.read_text('utf-8').replace('var commands: Dictionary = {}','var commands: Dictionary = {}\nvar transport')
s=s.replace('\tspatial.rebuild(actors)\n\nfunc spawn_position','''	spatial.rebuild(actors)
	transport = load("res://scripts/network/local_battle_transport.gd").new(); transport.name = "LocalAuthorityTransport"; transport.authority = self; add_child(transport)
	transport.command_received.connect(_accept_command)

func spawn_position''',1)
s=s.replace('''func submit_command(actor_id: int, command: Dictionary) -> void:
	if actor_id''','''func submit_command(actor_id: int, command: Dictionary) -> void:
	transport.submit_command(actor_id, command)

func _accept_command(actor_id: int, _sequence: int, command: Dictionary) -> void:
	if actor_id''',1);p.write_text(s,'utf-8')
p=r/'tools/import-catalog.mjs';s=p.read_text('utf-8').replace("sound:asset(w.sound?.file,'units/'+id+'/')", "sound:media(w.sound,'units/'+id+'/')")
s=s.replace('const effects=media(data.effects',"for(const file of ['maps/pvp/hq.png',...Array.from({length:12},(_,i)=>`ui/system-filter/${String(i+1).padStart(2,'0')}.png`),'effects/textures/DMG_1.png','effects/textures/DMG_2.png'])asset(file);\nconst effects=media(data.effects")
p.write_text(s,'utf-8')