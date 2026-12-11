extends SceneTree
var checks=0
var failures=0
func _initialize():call_deferred("run")
func check(ok,title):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func select(p,key,id):
 var option=p.filters[key]
 for i in range(option.item_count):
  if str(option.get_item_metadata(i))==id:option.select(i);p.refresh();return
 check(false,"missing filter "+key+" "+id)
func run():
 create_timer(90).timeout.connect(func():quit(99))
 var ui=load("res://scenes/developer/developer.tscn").instantiate();root.add_child(ui)
 while ui.session==null or not ui.session.ready_catalog:await process_frame
 var definitions_before=root.get_node("Catalog").definitions.size()
 var started=Time.get_ticks_usec()
 ui.choose_unit(false);var p=ui.picker
 print("OPEN_UNIT_MS=",(Time.get_ticks_usec()-started)/1000.0," CARDS=",p.grid.get_child_count())
 check(root.get_node("Catalog").definitions.size()==definitions_before,"opening picker does not load runtime unit definitions")
 check(p.grid.get_child_count()==p.PAGE_SIZE,"only current page cards created")
 var first_id=p.grid.get_child(0).get_meta("id")
 p.next_button.pressed.emit()
 check(p.page==1 and p.grid.get_child_count()<=p.PAGE_SIZE and p.grid.get_child(0).get_meta("id")!=first_id,"next page creates different bounded card set")
 p.select_card(str(p.grid.get_child(0).get_meta("id")));var page_selection=p.selected_id
 p.previous_button.pressed.emit()
 check(p.selected_id==page_selection,"page navigation retains selection")
 check(p.get_script()!=null and p.grid.columns==2,"unit selector uses two-column cards")
 check(p.filters.size()==6,"six unit filters")
 select(p,"faction","order")
 check(not p.filtered.is_empty() and p.filtered.all(func(r):return p.Factions.matches(r.tags,"order")),"major faction filter includes members")
 select(p,"wip","no");check(p.filtered.all(func(r):return not r.wip),"non-WIP filter")
 select(p,"terrain","space");check(p.filtered.all(func(r):return float(r.terrain.get("space",0))>=90),"space suitability filter")
 select(p,"faction","");select(p,"terrain","");select(p,"wip","")
 p.search.text="RGM_79";p.search.text_changed.emit(p.search.text);check(not p.filtered.is_empty() and p.filtered.all(func(r):return "rgm_79" in str(r.id).to_lower()),"ID search")
 p.search.text="no_matching_test_98765";p.search.text_changed.emit(p.search.text);check(p.filtered.is_empty() and p.get_ok_button().disabled,"empty result disables confirmation")
 p.search.text="";select(p,"sort","cost_desc");var sorted=true
 for i in range(1,p.filtered.size()):sorted=sorted and p.filtered[i-1].cost>=p.filtered[i].cost
 check(sorted,"descending COST sort")
 p.select_card("RGM_79");check(not p.get_ok_button().disabled,"card selection enables confirmation")
 p.hide();ui.choose_unit(true);p.select_card("MS_06F");p.confirmed.emit();p.hide()
 check(ui.comparison=="MS_06F" and ui.session.current_unit=="RGM_79","comparison shares picker without switching edited unit")
 ui.choose_weapon();check(p.grid.columns==2 and p.filters.size()==5,"weapon selector has two columns and five filters")
 select(p,"type","melee");check(not p.filtered.is_empty() and p.filtered.all(func(r):return r.type=="melee"),"weapon type filter")
 select(p,"level","1");check(p.filtered.all(func(r):return r.level=="1"),"weapon level filter")
 var mount=str(p.filtered[0].mounts[0]);select(p,"mount",mount);check(p.filtered.all(func(r):return mount in r.mounts),"mount filter reads real layer bones")
 p.hide();ui.page=2;ui.render()
 var rows=[]
 for id in ui.session.skill_templates:rows.append({"id":id,"name":ui.session.skill_templates[id].get("name",id),"type":ui.session.skill_templates[id].get("type","passive")})
 var selected=[];p.open("skill",rows,ui.session,func(id):selected.append(id),"技能添加面板")
 check(p.grid.columns==1 and p.filters.size()==4,"skill selector full-width rows and four filters")
 select(p,"type","passive");check(p.filtered.all(func(r):return r.type=="passive"),"skill type filter")
 p.select_card("emergency_evasion");p.confirmed.emit();check(selected==["emergency_evasion"],"confirmation returns exact skill ID")
 p.hide();ui.choose_weapon()
 check(p.value("type")=="melee" and p.value("level")=="1" and p.value("mount")==mount,"weapon filters survive other picker types")
 p.hide();p.open("skill",rows,ui.session,func(_id):pass,"技能")
 check(p.value("type")=="passive","skill filters restored independently")
 p.hide();ui.choose_unit(false)
 check(p.value("sort")=="cost_desc" and p.search.text.is_empty(),"unit sort restored independently")
 p.next_button.pressed.emit()
 for i in range(3):await process_frame
 p.scroll.scroll_vertical=50
 var previous_scroll=p.scroll.scroll_vertical
 p.hide();ui.choose_unit(false)
 for i in range(3):await process_frame
 check(p.page==1 and p.scroll.scroll_vertical==previous_scroll,"unit page and scroll restored")
 p.search.text="RGM_79";p.search.text_changed.emit(p.search.text);p.hide();ui.choose_unit(false)
 check(p.search.text=="RGM_79" and not p.filtered.is_empty(),"unit search restored")
 p.hide();ui.page=1;ui.session.kit_index=1;ui.render()
 ui.remember_editor_view()
 ui.page=0;ui.session.kit_index=0;ui.restore_editor_view()
 check(ui.page==1 and ui.session.kit_index==1,"editor tab and kit restored")
 ui.queue_free();await process_frame;await process_frame
 print("PICKER CHECKS ",checks," FAILURES ",failures);quit(0 if failures==0 else 1)
