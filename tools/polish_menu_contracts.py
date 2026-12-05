from pathlib import Path
p=Path('scripts/ui/customization_page.gd');s=p.read_text('utf-8')
s=s.replace(' refresh()\nfunc refresh():',' _decorate()\n refresh()\nfunc _decorate():\n for path in ["Body/Model/Title", "Body/Model/Info/Title", "Body/Equipment/Title"]:\n  get_node(path).add_theme_stylebox_override("normal", W.style("254b5c", "426779"))\n for path in ["Body/Model/Info", "Body/Equipment"]:\n  get_node(path).add_theme_constant_override("separation", 10)\nfunc refresh():')
s=s.replace('details.add_child(art)','var frame := PanelContainer.new(); frame.add_theme_stylebox_override("panel", W.style("143b46", "58c2d3")); frame.add_child(art); details.add_child(frame)')
p.write_text(s,encoding='utf-8')
p=Path('tools/import-menu-reference.mjs');s=p.read_text('utf-8').replace("import {bindingLabel}","import {unitRadarRatings} from 'file:///F:/ProjectWar/public/unit-radar.js';\nimport {bindingLabel}")
s=s.replace('parts:m.unit.parts||[]','parts:m.unit.parts||[],radar:unitRadarRatings(m.unit,unitData(raw,\'RX_78_2\').unit)');p.write_text(s,encoding='utf-8')
# Keep profile format backward-compatible while adding named four-slot formations.
p=Path('scripts/session.gd');s=p.read_text('utf-8').replace('var formation: Array = []','var formation: Array = []\nvar formation_presets: Array = []\nvar active_formation := "default"')
s=s.replace('"formation": formation}', '"formation": formation, "formation_presets": formation_presets, "active_formation": active_formation}')
s=s.replace('func save_profile() -> bool:', '''func remember_formation() -> void:
\tif formation_presets.is_empty(): formation_presets.append({"id": "default", "name": "编组 1", "slots": formation.duplicate(true)})
\tfor preset in formation_presets:
\t\tif preset.id == active_formation: preset.slots = formation.duplicate(true)

func select_formation(id: String) -> bool:
\tremember_formation()
\tfor preset in formation_presets:
\t\tif preset.id != id: continue
\t\tactive_formation = id; formation = preset.slots.duplicate(true)
\t\tif not room.is_empty(): room.ready = false
\t\tsave_profile(); return true
\treturn false

func add_formation(title: String) -> String:
\tremember_formation()
\tvar id := "formation_" + str(Time.get_ticks_usec())
\tvar slots: Array = []
\tfor i in range(4):
\t\tvar config := default_config(); config.enabled = false; slots.append(config)
\tformation_presets.append({"id": id, "name": title.strip_edges().left(40), "slots": slots})
\tselect_formation(id); return id

func save_profile() -> bool:
\tremember_formation()''')
# Loading presets only after normal legacy formation validation has run.
needle='func remember_formation() -> void:'
pos=s.index(needle)
s=s[:pos]+s[pos:]
# Insert at end of load_profile immediately before next function.
start=s.index('func load_profile()');end=s.index('\nfunc ',start+5)
s=s[:end]+'''\n\tformation_presets.clear()
\tfor preset in parsed.get("formation_presets", []):
\t\tif not preset is Dictionary or not preset.get("slots") is Array or preset.slots.size() != 4: continue
\t\tif not preset.slots.all(func(slot): return slot is Dictionary and Catalog.index.has(str(slot.get("unit", "")))): continue
\t\tformation_presets.append({"id": str(preset.get("id", "")), "name": str(preset.get("name", "编组")).left(40), "slots": preset.slots.duplicate(true)})
\tactive_formation = str(parsed.get("active_formation", "default"))
\tif not formation_presets.any(func(preset): return preset.id == active_formation): formation_presets.clear(); active_formation = "default"
''' +s[end:]
p.write_text(s,encoding='utf-8')
p=Path('scenes/main_menu/pages/base/formation.tscn');s=p.read_text('utf-8').replace('[node name="Summary" type="Label" parent="."]','[node name="Header" type="HBoxContainer" parent="."]\nlayout_mode = 2\n\n[node name="Summary" type="Label" parent="Header"]\nsize_flags_horizontal = 3')
idx=s.index('[node name="Body"')
s=s[:idx]+'[node name="Switch" type="Button" parent="Header"]\nlayout_mode = 2\ntext = "切换编组"\ncustom_minimum_size = Vector2(100, 36)\n\n'+s[idx:];p.write_text(s,encoding='utf-8')
p=Path('scripts/menu_pages.gd');s=p.read_text('utf-8').replace('panel.get_node("Summary")','panel.get_node("Header/Summary")')
s=s.replace('func formation(parent: Control) -> void:\n\tvar panel = load("res://scenes/main_menu/pages/base/formation.tscn").instantiate(); parent.add_child(panel)','func formation(parent: Control) -> void:\n\tvar panel = load("res://scenes/main_menu/pages/base/formation.tscn").instantiate(); parent.add_child(panel)\n\tpanel.get_node("Header/Switch").pressed.connect(func(): _formation_dialog(panel))')
s+='''
func _formation_dialog(panel: Control) -> void:
\tSession.remember_formation()
\tvar dialog := AcceptDialog.new(); dialog.title = "切换编组"; dialog.min_size = Vector2i(500, 300)
\tvar column := VBoxContainer.new(); dialog.add_child(column)
\tfor preset in Session.formation_presets:
\t\tvar row := HBoxContainer.new(); column.add_child(row)
\t\tvar name := LineEdit.new(); name.text = preset.name; name.max_length = 40; name.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(name)
\t\tname.text_changed.connect(func(value): preset.name = value; Session.save_profile())
\t\tvar choose := button("当前编组" if preset.id == Session.active_formation else "切换", func(): Session.select_formation(preset.id); custom_slot = 0; _refresh_formation(panel); dialog.queue_free())
\t\tchoose.disabled = preset.id == Session.active_formation; row.add_child(choose)
\t\tvar remove := button("删除", func():
\t\t\tvar confirm := ConfirmationDialog.new(); confirm.dialog_text = "删除编组「%s」？" % preset.name; confirm.title = "删除编组"
\t\t\tconfirm.confirmed.connect(func():
\t\t\t\tif preset.id == Session.active_formation:
\t\t\t\t\tvar next = Session.formation_presets.filter(func(item): return item.id != preset.id)[0]; Session.select_formation(next.id)
\t\t\t\tSession.formation_presets.erase(preset); Session.save_profile(); _refresh_formation(panel); dialog.queue_free(); confirm.queue_free())
\t\t\tpanel.add_child(confirm); confirm.canceled.connect(confirm.queue_free); confirm.popup_centered())
\t\tremove.disabled = Session.formation_presets.size() <= 1; row.add_child(remove)
\tvar create := HBoxContainer.new(); column.add_child(create)
\tvar title := LineEdit.new(); title.placeholder_text = "新编组名称"; title.max_length = 40; title.size_flags_horizontal = Control.SIZE_EXPAND_FILL; create.add_child(title)
\tcreate.add_child(button("新建", func():
\t\tif title.text.strip_edges().is_empty(): return
\t\tSession.add_formation(title.text); custom_slot = 0; _refresh_formation(panel); dialog.queue_free()))
\tpanel.add_child(dialog); dialog.close_requested.connect(dialog.queue_free); dialog.confirmed.connect(dialog.queue_free); dialog.popup_centered()
'''
p.write_text(s,encoding='utf-8')