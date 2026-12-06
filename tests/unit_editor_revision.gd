extends SceneTree
const Store=preload("res://scripts/core/authored_catalog.gd")
var failures=0
var checks=0
func _initialize():call_deferred("run")
func check(ok,title):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 create_timer(25).timeout.connect(func():quit(99))
 var editor=load("res://scenes/tools/unit_editor.tscn").instantiate();root.add_child(editor)
 await process_frame
 var errors=Store.validate(editor.document)
 print("VALIDATION: ",errors.slice(0,12))
 check(errors.is_empty(),"original GM validates")
 check(not editor.preview.visual.model.is_empty(),"actual visual preview builds")
 editor.category=0;editor.show_page();var before=editor.variant().unit.stats.hp
 editor.panel.replace(["stats","hp"],before+100)
 editor.undo();check(editor.variant().unit.stats.hp==before,"property edit undo")
 editor.redo();check(editor.variant().unit.stats.hp==before+100,"property edit redo")
 editor.timeline.value=0.25;editor.key_value.value=4;editor.insert_key()
 var clip=editor.document.animations[editor.clips.get_item_text(editor.clips.selected)]
 check(clip.curves[editor.bone.get_item_text(editor.bone.selected)].x.any(func(k):return k[0]==0.25 and k[1]==4),"insert animation key")
 editor.pending_action="blank";editor.name_input.text="EditorTestFixture";editor.named_action()
 check(editor.variant().has("loadout"),"new units support equipment rules")
 editor.add_weapon();editor.add_shield();editor.add_skill();editor.add_form()
 check(editor.variant().weapons.size()==2,"add reusable weapon")
 check(editor.variant().loadout.shields.size()==1,"add shield")
 check(editor.variant().transformed.unit.abilities.any(func(a):return a.type=="transform"),"transformed form can switch back")
 editor.variant().unit.stats.hp=43210
 editor.save_document()
 check(not editor.dirty,"save new unit")
 var catalog=root.get_node("Catalog");var session=root.get_node("Session")
 check(catalog.index.has("EditorTestFixture"),"unit registered in live catalog")
 var model=catalog.model(session.default_config("EditorTestFixture"))
 check(model.unit.stats.hp==43210,"runtime uses authored HP")
 var shared_path=Store.ROOT+"/library/weapons/EditorTestWeapon.json"
 var weapon=editor.variant().weapons[0].duplicate(true);weapon.damage=1234
 check(Store.save(shared_path,weapon)==OK,"save shared weapon")
 editor.variant().weapons[0]={"$ref":"weapons/EditorTestWeapon","overrides":{"name":"Local name"}}
 editor.save_document();model=catalog.model(session.default_config("EditorTestFixture"))
 check(model.weapons[0].damage==1234 and model.weapons[0].name=="Local name","shared reference and local override reach runtime")
 weapon.damage=4321;Store.save(shared_path,weapon);catalog.reload_authored()
 check(catalog.model(session.default_config("EditorTestFixture")).weapons[0].damage==4321,"shared change updates referencing unit")
 var bad=editor.document.duplicate(true);bad.variants[0].loadout.main_options=[[999]]
 check(not Store.validate(bad).is_empty(),"invalid weapon slot rejected")
 var errors_ref:Array[String]=[];Store.check_refs({"$ref":"weapons/missing_fixture"},errors_ref,[])
 check(not errors_ref.is_empty(),"missing shared resource rejected")
 session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var world=load("res://scripts/battle_world.gd").new();root.add_child(world);world.set_physics_process(false);world.ai_enabled=false
 var actor=world.player;actor.configure(session.default_config("EditorTestFixture"));actor.hp=actor.attributes.hp*0.5
 var original=actor.model.duplicate(true);var form=preload("res://scripts/core/unit_form.gd").apply(original,{"unit":{"stats":{"hp":86420},"mobility":{"moveSpeed":2}},"abilities":[{"id":"emergency_evasion","type":"passive"}]})
 actor.apply_runtime_model(form)
 check(actor.attributes.hp==86420 and actor.hp==43210 and actor.attributes.speed==480,"live form updates stats and preserves HP fraction")
 check(actor.abilities.has_passive("emergency_evasion"),"live form replaces skills")
 actor.apply_runtime_model(original);check(actor.attributes.hp==43210,"form restores base attributes")
 var saved_ammo=actor.ammo[0];actor.ammo[0]=0
 var swapped=original.duplicate(true);swapped.weapons[0].id="TemporaryFormWeapon"
 actor.apply_runtime_model(swapped);actor.apply_runtime_model(original)
 check(actor.ammo[0]==0,"switching away and back cannot refill old weapons")
 var system=editor.variant().unit.abilities[0];system.chargeSeconds=0.2;system.duration=0.3;system.form={"unit":{"stats":{"hp":86420}}};system.permanent=true
 editor.save_document();actor.configure(session.default_config("EditorTestFixture"));actor.order_system=true;actor.abilities.update_system(0.21)
 check(actor.config.get("authored_form","")==system.id and actor.attributes.hp==86420,"permanent system activates using authored charge duration")
 actor.abilities.update_system(0.4)
 check(actor.attributes.hp==86420 and actor.stun_remaining==0,"armor purge remains after system timer without expiry stun")
 world.queue_free();await process_frame
 editor.document.variants[0].unit.stats.hp=54321;editor.save_document()
 check(Store.read(Store.ROOT+"/units/EditorTestFixture.json").variants[0].unit.stats.hp==54321,"overwrite saved unit")
 check(FileAccess.file_exists(Store.ROOT+"/units/EditorTestFixture.json.bak"),"backup created")
 for suffix in ["", ".bak", ".tmp"]:DirAccess.remove_absolute(Store.ROOT+"/units/EditorTestFixture.json"+suffix)
 for suffix in ["", ".bak", ".tmp"]:DirAccess.remove_absolute(shared_path+suffix)
 editor.queue_free();await process_frame;await process_frame
 catalog.reload_authored()
 print("UNIT EDITOR ",checks," checks, ",failures," failures");quit(failures)
