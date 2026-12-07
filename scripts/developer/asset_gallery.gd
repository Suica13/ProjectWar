extends AcceptDialog
const Atlas=preload("res://scripts/rendering/unit_texture_atlas.gd")
var items:Dictionary={}
var filtered:Array=[]
var page=0
var search:LineEdit
var category:OptionButton
var tiles:GridContainer
var pages:Label
var callback:Callable
var selected=""
func setup(session,action,restricted_category=0):
 callback=action;title="项目图库";size=Vector2i(900,650)
 theme=load("res://assets/ui/themes/project_war.tres");get_ok_button().text="使用所选图片"
 var body=VBoxContainer.new();add_child(body)
 var bar=HBoxContainer.new();body.add_child(bar)
 search=LineEdit.new();search.placeholder_text="搜索名称 / ID / 图片路径";search.size_flags_horizontal=Control.SIZE_EXPAND_FILL;bar.add_child(search)
 category=OptionButton.new()
 for text in ["全部","子弹贴图","武器图标","技能图标","其他图片"]:category.add_item(text)
 bar.add_child(category)
 category.select(restricted_category);category.disabled=restricted_category>0
 for id in session.weapon_templates:
  var w=session.weapon(id)
  add_image(str(w.get("icon","")),str(w.get("name",id))+" "+id,2)
  add_image(str(w.get("projectile",{}).get("texture","")),str(w.get("name",id))+" 子弹 "+id,1)
  add_image(str(w.get("fullCharge",{}).get("projectile",{}).get("texture","")),str(w.get("name",id))+" 满蓄力子弹",1)
 for skill in session.skill_templates.values():add_image(str(skill.get("icon","")),str(skill.get("name","")),3)
 scan("res://assets/ui");scan("res://assets/shared/equipment");scan("res://data/authored/assets")
 var scroll=ScrollContainer.new();scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL;scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;body.add_child(scroll)
 tiles=GridContainer.new();tiles.columns=5;tiles.size_flags_horizontal=Control.SIZE_EXPAND_FILL;scroll.add_child(tiles)
 var footer=HBoxContainer.new();body.add_child(footer)
 var prev=Button.new();prev.text="上一页";footer.add_child(prev);prev.pressed.connect(func():page=maxi(0,page-1);draw_page())
 pages=Label.new();pages.size_flags_horizontal=Control.SIZE_EXPAND_FILL;footer.add_child(pages)
 var next=Button.new();next.text="下一页";footer.add_child(next);next.pressed.connect(func():page=mini(maxi(0,(filtered.size()-1)/30),page+1);draw_page())
 search.text_changed.connect(func(_v):filter_items());category.item_selected.connect(func(_i):filter_items())
 confirmed.connect(func():
  if not selected.is_empty():callback.call(selected))
 close_requested.connect(queue_free);canceled.connect(queue_free)
 filter_items()
func add_image(path,label,group):
 if path.is_empty() or not FileAccess.file_exists(path):return
 if items.has(path):
  items[path].label+=" "+label
  if not group in items[path].groups:items[path].groups.append(group)
  return
 items[path]={"label":label,"group":group,"groups":[group]}
func scan(path):
 for file in DirAccess.get_files_at(path):
  if file.get_extension().to_lower() in ["png","webp","jpg"]:add_image(path+"/"+file,file,4)
 for folder in DirAccess.get_directories_at(path):scan(path+"/"+folder)
func filter_items():
 page=0;filtered.clear()
 var query=search.text.strip_edges().to_lower()
 for path in items:
  if category.selected>0 and not category.selected in items[path].groups:continue
  if not query.is_empty() and not query in (path+" "+items[path].label).to_lower():continue
  filtered.append(path)
 filtered.sort();draw_page()
func draw_page():
 for child in tiles.get_children():tiles.remove_child(child);child.queue_free()
 for index in range(page*30,mini(filtered.size(),page*30+30)):
  var path=filtered[index];var button=Button.new()
  button.text=path.get_file();button.icon=Atlas.texture(path);button.expand_icon=true;button.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER;button.vertical_icon_alignment=VERTICAL_ALIGNMENT_TOP
  button.custom_minimum_size=Vector2(155,78);button.size_flags_horizontal=Control.SIZE_EXPAND_FILL;button.clip_text=true;button.tooltip_text=items[path].label+"\n"+path;button.toggle_mode=true;button.button_pressed=selected==path
  tiles.add_child(button);button.pressed.connect(func():selected=path;draw_page())
 pages.text="%d 张图片 · %d / %d 页"%[filtered.size(),page+1,maxi(1,ceili(filtered.size()/30.0))]
 get_ok_button().disabled=selected.is_empty()
