from pathlib import Path
p=Path('scripts/battle_screen.gd');s=p.read_text(encoding='utf-8').replace('\tworld = $WorldView/WorldViewport/World','\tworld = $WorldView/WorldViewport/World\n\tGameAudio.attach_world(world)',1)
a=s.find('\nfunc _enter_tree() -> void:')
if a>=0:s=s[:a]+s[a:].replace('\nfunc _enter_tree() -> void:\n\t$WorldView/WorldViewport.world_2d = get_viewport().world_2d\n','\n',1)
p.write_text(s,encoding='utf-8')
p=Path('scripts/core/game_audio.gd');s=p.read_text(encoding='utf-8').replace('var music_player: AudioStreamPlayer','var audio_view: SubViewport\nvar audio_root: Node2D\nvar listener_node: AudioListener2D\nvar music_player: AudioStreamPlayer',1)
s=s.replace('func _ready() -> void:\n','''func _ready() -> void:
	audio_view = SubViewport.new(); audio_view.name = "AudioWorld"; audio_view.size = Vector2i(2, 2)
	audio_view.disable_3d = true; audio_view.render_target_update_mode = SubViewport.UPDATE_DISABLED; audio_view.audio_listener_enable_2d = true; add_child(audio_view)
	audio_root = Node2D.new(); audio_view.add_child(audio_root)
	listener_node = AudioListener2D.new(); audio_root.add_child(listener_node); listener_node.make_current()
''',1)
s=s.replace('\t\tadd_child(player)','\t\taudio_root.add_child(player)',1)
s=s.replace('voice.max_distance = 1200; add_child(voice); engines.append(voice)','voice.max_distance = 1200; audio_root.add_child(voice); engines.append(voice)')
s=s.replace('\tif not enabled or sound == null: return','\tif not enabled or sound == null: return\n\tlistener_node.position = listener',1)
s=s.replace('\tif not enabled: return\n\tvar active:', '\tif not enabled: return\n\tlistener_node.position = listener\n\tvar active:',1)
s=s.replace('\tplay_music("menu")\n\nfunc update_engines','\taudio_view.world_2d = World2D.new()\n\tplay_music("menu")\n\nfunc update_engines')
s+='''
func attach_world(world: Node2D) -> void:
	audio_view.world_2d = world.get_world_2d()
	listener_node.position = world.player.position
'''
p.write_text(s,encoding='utf-8')