extends RefCounted
const DAMAGE_TYPES := {"shell":"实弹", "beam":"光束", "melee":"格斗", "meleeShell":"格斗实弹", "meleeBeam":"格斗光束", "explosion":"爆炸"}
const Marquee = preload("res://scripts/ui/scrolling_label.gd")
static func mastery_style(bar: ProgressBar, caption: Label) -> void:
 bar.show_percentage = false
 for entry in [["background","193745"],["fill","42bff5"]]:
  var skin := StyleBoxFlat.new()
  skin.bg_color = Color(entry[1])
  bar.add_theme_stylebox_override(entry[0],skin)
 caption.add_theme_color_override("font_color",Color.WHITE)
 caption.add_theme_color_override("font_outline_color",Color("0a2737"))
 caption.add_theme_constant_override("outline_size",3)

static func number(value) -> String:
 if value is float and is_equal_approx(value, round(value)): return str(int(value))
 return str(value)
static func clear(node):
 for child in node.get_children(): node.remove_child(child); child.queue_free()
static func label(text: String, font_size := 14):
 var node := Label.new(); node.text = text; node.add_theme_font_size_override("font_size", font_size)
 node.size_flags_horizontal = Control.SIZE_EXPAND_FILL; node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
 return node
static func marquee(text: String, font_size := 16):
 var node := Marquee.new(); node.text = text; node.font_size = font_size; node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 return node
static func button(text: String, action: Callable):
 var node := Button.new(); node.text = text; node.custom_minimum_size.y = 36
 node.pressed.connect(action); return node
# Duplicate only when a runtime control needs its own insets or tint.
static func frame(role: StringName) -> StyleBoxTexture:
 return preload("res://assets/ui/themes/project_war.tres").get_stylebox("panel", role).duplicate()

static func select_card(card: Button, active: bool) -> void:
 if card.get_meta("card_highlighted",not active) == active: return
 card.set_meta("card_highlighted",active)
 var skin := preload("res://assets/ui/themes/project_war.tres")
 card.add_theme_stylebox_override("normal", skin.get_stylebox("panel", &"SelectedPanel" if active else &"ListPanel"))
 card.add_theme_stylebox_override("hover", skin.get_stylebox("panel", &"SelectedPanel"))

static func style(color := "102733", border := "3c6576"):
 var box := StyleBoxFlat.new(); box.bg_color = Color(color); box.border_color = Color(border); box.set_border_width_all(1)
 box.content_margin_left = 9; box.content_margin_right = 9; box.content_margin_top = 7; box.content_margin_bottom = 7
 return box
static func icon(file: String, dimensions := Vector2(48, 38)):
 var node := TextureRect.new(); node.custom_minimum_size = dimensions; node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
 node.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED; node.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST; node.mouse_filter = Control.MOUSE_FILTER_IGNORE
 if not file.is_empty(): node.texture = preload("res://scripts/rendering/unit_texture_atlas.gd").texture(file)
 return node
static func stat(parent, title: String, value):
 var panel = preload("res://scenes/shared/stat_card.tscn").instantiate()
 panel.get_node("Column/Title").text = title
 panel.get_node("Column/Value").text = number(value)
 parent.add_child(panel)
static func equipment_card(title: String, detail: String, art: String, badge: String, action: Callable):
 var node = preload("res://scenes/main_menu/components/equipment_card.tscn").instantiate()
 node.pressed.connect(action); node.tooltip_text = title + "\n" + detail
 node.get_node("Margin/Row/Column/Title").text = title
 node.get_node("Margin/Row/Column/Detail").text = detail
 if not art.is_empty(): node.get_node("Margin/Row/Icon").texture = preload("res://scripts/rendering/unit_texture_atlas.gd").texture(art)
 var compact := badge in ["1", "2", "3", "4", "5", "Q", "盾牌"]
 node.get_node("Margin/Row/Badge").visible = compact
 node.get_node("Margin/Row/Badge").text = badge
 node.get_node("Margin/Row/Column/Extra").visible = not compact
 node.get_node("Margin/Row/Column/Extra").text = badge
 return node

static func weapon_ammo_text(weapon: Dictionary) -> String:
 var controller=preload("res://scripts/components/weapon_controller.gd")
 var capacity=controller.magazine_capacity(weapon)
 if capacity<=0:return ""
 var reserve=controller.initial_reserve(weapon)
 if weapon.get("heat") is Dictionary or controller.beam_reserve_limit(weapon)>0:
  var w=weapon.duplicate(true)
  if not w.get("heat") is Dictionary:w.heat={"perShot":float(w.get("parameters",{}).get("heat",30))}
  var rate=number(w.heat.get("perShot",30))+"%"
  if w.get("charged",false):
   var full=preload("res://scripts/core/developer_weapon_rules.gd").charged_weapon(w)
   rate+="/"+number(full.heat.perShot)+"%"
  return "过热率"+rate+"  弹药"+str(reserve)
 return "弹匣%d/%d" % [capacity,reserve]

static func value_tag(parent: Node, text: String, kind: String, font_size := 11, icon_path := "") -> Label:
 var panel := PanelContainer.new(); panel.name = kind + "Tag"; panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
 var skin = style("51452c" if kind == "COST" else "214b60", "897341" if kind == "COST" else "467b94")
 skin.content_margin_left = 1 if font_size <= 9 else (2 if font_size <= 10 else 5); skin.content_margin_right = skin.content_margin_left; skin.content_margin_top = 2; skin.content_margin_bottom = 2
 panel.add_theme_stylebox_override("panel", skin); parent.add_child(panel)
 var value_parent: Control = panel
 if not icon_path.is_empty():
  var row := HBoxContainer.new(); row.alignment = BoxContainer.ALIGNMENT_CENTER; row.add_theme_constant_override("separation", 1 if font_size <= 9 else (2 if font_size <= 10 else 4)); row.mouse_filter = Control.MOUSE_FILTER_IGNORE; panel.add_child(row); value_parent = row
  var symbol: TextureRect = icon(icon_path, Vector2(10,10) if font_size <= 9 else Vector2(13,13)); symbol.name = "Symbol"; symbol.size_flags_vertical = Control.SIZE_SHRINK_CENTER; symbol.mouse_filter = Control.MOUSE_FILTER_IGNORE; row.add_child(symbol)
 var value := Label.new(); value.text = text; value.add_theme_font_size_override("font_size", font_size); value.add_theme_color_override("font_color", Color("ffda88" if kind == "COST" else "b9e7fa")); value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; value.mouse_filter = Control.MOUSE_FILTER_IGNORE; value_parent.add_child(value)
 return value

static func unit_icon(file: String, dimensions := Vector2(48,38)) -> TextureRect:
 var node: TextureRect = icon(file, dimensions)
 preload("res://scripts/ui/unit_portrait_frame.gd").apply(node)
 return node

static func affiliation_tags(parent: Node, tags: Array):
 for child in parent.get_children(): parent.remove_child(child); child.queue_free()
 var factions = preload("res://scripts/core/faction_rules.gd")
 for value in tags:
  var key := str(value); var color := "355c72"; var recognized := key.begins_with("00") or key.begins_with("UC")
  for group in factions.data().groups:
   if group.members.any(func(member): return member.id == key): recognized = true; color = "225d91" if group.id == "order" else "923f4c"
  if not recognized: continue
  var panel := PanelContainer.new(); var skin = style(color,color); skin.content_margin_left = 4; skin.content_margin_right = 4; skin.content_margin_top = 1; skin.content_margin_bottom = 1; panel.add_theme_stylebox_override("panel",skin); parent.add_child(panel)
  var caption := Label.new(); caption.text = key; caption.add_theme_font_size_override("font_size",10); panel.add_child(caption)
