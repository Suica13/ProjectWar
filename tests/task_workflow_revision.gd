extends SceneTree
var checks := 0
var failures := 0
func check(ok: bool, message: String) -> void:
 checks += 1
 if not ok: failures += 1; push_error(message)
func _initialize() -> void: call_deferred("run")
func run() -> void:
 var session = root.get_node("Session")
 var task_catalog = load("res://scripts/core/task_catalog.gd")
 task_catalog.all()
 if task_catalog.by_id("debut").is_empty(): task_catalog.cached.append(task_catalog.FALLBACK[0].duplicate(true))
 session.save_path = "user://task_workflow_revision.json"
 session.task_states.clear(); session.task_progress.clear()
 session.contact_trust = {"EFSF":0,"ZEON":0,"AEUG":0}
 session.technology = load("res://scripts/core/technology.gd").normalize({})
 var conditions=load("res://scripts/core/task_catalog.gd").conditions_text({"modes":["large_battle"],"submodes":["order"],"factions":["EFSF","ZEON"],"eras":["0079T1"]})
 check(conditions.contains("遭遇战") and conditions.contains("据点攻坚") and conditions.contains("守序 vs 反抗") and conditions.contains("地球联邦军、吉翁公国军") and conditions.contains("0079T1"),"battle requirements include mode, submode, factions and era")
 check(session.trust_level("EFSF") == 1, "trust starts at level one")
 session.contact_trust.EFSF = 1499
 check(session.trust_level("EFSF") == 1, "level two starts at 1500")
 session.contact_trust.EFSF = 1500
 check(session.trust_level("EFSF") == 2 and session.trust_progress("EFSF").current == 0, "level two threshold")
 session.contact_trust.EFSF = 3000
 check(session.trust_level("EFSF") == 3, "level three threshold")
 var authored = load("res://scripts/core/authored_catalog.gd")
 var draft: Dictionary = authored.read(str(root.get_node("Catalog").index["RGM_79"].file))
 draft.purchasePrice = 1200
 draft.purchaseMaterials = 45
 var entry: Dictionary = authored.entry(draft,"res://data/authored/units/RGM_79.json")
 check(int(entry.purchasePrice) == 1200 and int(entry.purchaseMaterials) == 45, "unit purchase costs enter catalog")
 check(not load("res://scripts/core/task_catalog.gd").by_id("debut").is_empty(), "task catalog loads")
 check(session.task_matches_unit("cost_min","300","RGM_79",300) and not session.task_matches_unit("cost_min","301","RGM_79",300), "cost selector uses actual loadout cost")
 check(session.accept_task("debut"), "task can be accepted")
 check(not session.task_ready("debut"), "new task cannot finish")
 for i in range(6): session.record_task_event({"kind":"kill","metric":"kills","player_unit":"RGM_79","target_unit":"MS_06F","weapon":"any","amount":1,"mode":"order","faction":"EFSF","era":"0079T1"})
 check(session.task_objective_progress("debut",0) == 6 and session.task_ready("debut"), "kill events advance task")
 var before := int(session.technology.resources.credits)
 check(session.complete_task("debut"), "task completes")
 check(session.task_state("debut") == "completed" and int(session.technology.resources.credits) == before + 3000, "reward and state save")
 var prerequisite: Dictionary = task_catalog.FALLBACK[0].duplicate(true)
 prerequisite.id = "prerequisite_revision"
 var gated: Dictionary = task_catalog.FALLBACK[0].duplicate(true)
 gated.id = "gated_revision"
 gated.requires = [prerequisite.id]
 gated.trust_level = 2
 gated.accept_rewards = [{"kind":"credits","amount":125}]
 task_catalog.cached.append(prerequisite)
 task_catalog.cached.append(gated)
 session.contact_trust.EFSF=0
 check(session.task_state(gated.id)=="locked" and not session.accept_task(gated.id), "incomplete prerequisite locks task")
 session.task_states[prerequisite.id]="completed"
 check(session.task_state(gated.id)=="locked", "insufficient contact trust locks task")
 session.contact_trust.EFSF=1500
 var credits_before_accept:=int(session.technology.resources.credits)
 check(session.task_state(gated.id)=="available" and session.accept_task(gated.id), "completed prerequisite and trust allow acceptance")
 check(int(session.technology.resources.credits)==credits_before_accept+125, "acceptance reward is granted once")
 task_catalog.cached.erase(prerequisite)
 task_catalog.cached.erase(gated)
 session.task_states.erase(prerequisite.id)
 session.task_states.erase(gated.id)
 var mode_task: Dictionary = task_catalog.by_id("debut").duplicate(true)
 mode_task.id = "mode_revision"
 mode_task.modes = ["large_battle"]
 mode_task.submodes = ["UC0079"]
 mode_task.objectives = [{"kind":"kill","metric":"kills","player_unit":"any","weapon":"any","target":"any","amount":1}]
 task_catalog.cached.append(mode_task)
 session.task_states["mode_revision"] = "accepted"
 session.record_task_event({"kind":"kill","metric":"kills","player_unit":"RGM_79","target_unit":"MS_06F","weapon":"any","mode":"large_battle","submode":"order"})
 check(session.task_objective_progress("mode_revision",0) == 0, "other submode does not advance task")
 session.record_task_event({"kind":"kill","metric":"kills","player_unit":"RGM_79","target_unit":"MS_06F","weapon":"any","mode":"large_battle","submode":"UC0079"})
 check(session.task_objective_progress("mode_revision",0) == 1, "large battle and UC0079 condition advances task")
 task_catalog.cached.erase(mode_task)
 session.task_states.erase("mode_revision")
 session.task_progress.erase("mode_revision")
 var editor = load("res://scenes/developer/task_editor.tscn").instantiate(); root.add_child(editor)
 await process_frame
 check(editor.tasks.size() >= 1 and editor.detail.get_child_count() > 0, "task editor builds condition form")
 var description: TextEdit = editor.detail.find_child("TaskDescription",true,false)
 description.text="First line\nSecond line";description.text_changed.emit()
 check(editor.tasks[editor.selected].description.contains("\n"), "task description accepts newlines")
 var prerequisites: Array = editor.detail.find_children("*","CheckBox",true,false).filter(func(node):return node.has_meta("prerequisite_id"))
 check(not prerequisites.is_empty(), "task editor can choose prerequisite tasks")
 var faction_filter: OptionButton = editor.find_child("FactionFilter",true,false)
 faction_filter.select(2);faction_filter.item_selected.emit(2)
 check(editor.list.get_child_count()>0 and editor.list.get_children().all(func(node):return node.text.contains("ZEON")), "task editor filters by faction")
 faction_filter.select(0);faction_filter.item_selected.emit(0)
 var mode_options: Array = []
 for checkbox in editor.detail.find_children("*","CheckBox",true,false): mode_options.append(checkbox.text)
 check("遭遇战" in mode_options and "战场" in mode_options and "战线推进" in mode_options and "守序 vs 反抗" in mode_options and "UC0079 联邦 vs 吉翁" in mode_options and not "远征" in mode_options and not "反抗对战" in mode_options, "task editor uses actual major and minor battle modes")
 var original_count: int = editor.tasks.size()
 editor._add()
 check(editor.tasks.size() == original_count + 1 and editor.dirty, "task editor adds task")
 editor.tasks[editor.selected].objectives.append({"kind":"progression","metric":"mastery","target":"any","amount":3})
 editor.tasks[editor.selected].description="First line\nSecond line"
 editor.tasks[editor.selected].trust_level=2
 editor.tasks[editor.selected].requires=[str(editor.tasks[0].id)]
 editor.tasks[editor.selected].accept_rewards=[{"kind":"credits","amount":50}]
 editor._render()
 check(editor.detail.find_children("*","Label",true,false).any(func(node):return node.text=="练度等级"), "mastery objective labels its input as level")
 editor.save_path = "user://task_editor_revision.json"
 editor._save()
 var stored = JSON.parse_string(FileAccess.get_file_as_string(editor.save_path))
 check(stored is Array and stored.size() == original_count + 1 and not editor.dirty, "task editor saves JSON")
 var saved_task:Dictionary=stored[-1]
 check(saved_task.description.contains("\n") if saved_task.has("description") else false, "multiline description survives save")
 check(int(saved_task.get("trust_level",0))==2 and saved_task.get("requires",[]).size()==1 and saved_task.get("accept_rewards",[]).size()==1, "task prerequisites trust and acceptance rewards survive save")
 var previous_requirements: Array=editor.tasks[0].get("requires",[]).duplicate()
 editor.tasks[0].requires=[str(saved_task.id)]
 editor._save()
 check(editor.notice.text.contains("循环"), "editor rejects cyclic task prerequisites")
 editor.tasks[0].requires=previous_requirements
 editor._delete()
 check(editor.tasks.size() == original_count, "task editor deletes task")
 if DisplayServer.get_name() != "headless":
  await RenderingServer.frame_post_draw; root.get_texture().get_image().save_png("res://artifacts/task-editor.png")
 editor.queue_free(); await process_frame
 print("TASK WORKFLOW checks=",checks," failures=",failures)
 quit(1 if failures else 0)
