extends Control
signal returned
const Widgets = preload("res://scripts/ui/menu_widgets.gd")
const FADE_IN := 0.6
const HOLD := 2.0
const DARKEN := 1.6
var result: Dictionary
var player_team := 0
var player_id := 0
var age := 0.0
var shade: ColorRect
var cutin: Label
var panel: PanelContainer
var return_button: Button
var emitted := false
func _ready() -> void:
 set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 mouse_filter=Control.MOUSE_FILTER_STOP
 shade=ColorRect.new();shade.color=Color(0,0.025,0.035,0);shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);add_child(shade)
 cutin=Label.new();cutin.text=outcome();cutin.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;cutin.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
 cutin.add_theme_font_size_override("font_size",64);cutin.add_theme_color_override("font_color",Color("b8f5ff") if result.winner==player_team else Color("ffaaaa"))
 cutin.add_theme_color_override("font_shadow_color",Color("267c92"));cutin.add_theme_constant_override("shadow_outline_size",10)
 cutin.add_theme_stylebox_override("normal",Widgets.style("103c50e8","6cd7e7"));add_child(cutin)
 resized.connect(layout);build_panel();layout();advance(0)
func outcome() -> String:return "平 局" if int(result.winner)<0 else ("胜 利" if int(result.winner)==player_team else "失 败")
func layout() -> void:
 cutin.position=Vector2(0,size.y*0.41);cutin.size=Vector2(size.x,size.y*0.19)
 if panel!=null:panel.position=Vector2(16,16);panel.size=size-Vector2(32,32)
func build_panel() -> void:
 panel=PanelContainer.new();panel.add_theme_stylebox_override("panel",Widgets.style("071d26","4c7c88"));add_child(panel);panel.hide()
 var column:=VBoxContainer.new();column.add_theme_constant_override("separation",18);panel.add_child(column)
 var caption=Widgets.label("B A T T L E   R E S U L T",10);caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;column.add_child(caption)
 var heading:=HBoxContainer.new();column.add_child(heading)
 for team in range(2):
  if team==1:
   var title=Widgets.label(outcome(),42);title.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;title.add_theme_color_override("font_color",Color("ffe096"));heading.add_child(title)
  var title=Widgets.label(("A · 守序" if team==0 else "B · 反抗")+"    %d / %d" % [int(result.gauge[team]),int(result.get("initial_gauge",2000))],22);heading.add_child(title)
 var body:=HBoxContainer.new();body.size_flags_vertical=Control.SIZE_EXPAND_FILL;body.add_theme_constant_override("separation",16);column.add_child(body)
 for team in range(2):
  var section:=PanelContainer.new();section.size_flags_horizontal=Control.SIZE_EXPAND_FILL;section.size_flags_stretch_ratio=1.5;section.add_theme_stylebox_override("panel",Widgets.style("0b2935" if team==0 else "292331","406271"));body.add_child(section)
  var list:=VBoxContainer.new();section.add_child(list);list.add_child(Widgets.label("A · 守序" if team==0 else "B · 反抗",22))
  add_row(list,["#","玩家","击杀","死亡","助攻","积分"],false)
  var scroll:=ScrollContainer.new();scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL;scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED;list.add_child(scroll)
  var rows:=VBoxContainer.new();rows.size_flags_horizontal=Control.SIZE_EXPAND_FILL;scroll.add_child(rows)
  var entries:Array=result.get("rows",[]).filter(func(row):return int(row.team)==team);entries.sort_custom(func(a,b):return int(a.points)>int(b.points))
  for index in range(entries.size()):
   var row:Dictionary=entries[index];add_row(rows,[str(index+1),str(row.name),str(row.kills),str(row.deaths),str(row.assists),str(row.points)],int(row.id)==player_id)
 var chat_panel:=PanelContainer.new();chat_panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL;chat_panel.add_theme_stylebox_override("panel",Widgets.style("092631","3e6675"));body.add_child(chat_panel)
 var chat=load("res://scenes/shared/room_chat.tscn").instantiate();chat_panel.add_child(chat)
 var bottom:=HBoxContainer.new();column.add_child(bottom);bottom.add_child(Widgets.label("BATTLE RESULT",12))
 return_button=Widgets.button("回到房间",leave);return_button.custom_minimum_size.x=180;return_button.add_theme_stylebox_override("normal",Widgets.style("00748c","5bc8df"));bottom.add_child(return_button)
func add_row(parent:Control,values:Array,own:bool) -> void:
 var frame:=PanelContainer.new();frame.add_theme_stylebox_override("panel",Widgets.style("194b56" if own else "0c2630","25414d"));parent.add_child(frame)
 var row:=HBoxContainer.new();frame.add_child(row)
 for i in range(values.size()):
  var label=Widgets.marquee(str(values[i]),15) if i==1 else Widgets.label(str(values[i]),15)
  label.size_flags_horizontal=Control.SIZE_EXPAND_FILL;label.size_flags_stretch_ratio=2.8 if i==1 else 1.0
  if i!=1:label.autowrap_mode=TextServer.AUTOWRAP_OFF;label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
  row.add_child(label)
func _process(delta:float) -> void:advance(delta)
func advance(delta:float) -> void:
 age+=delta
 cutin.modulate.a=clampf(age/FADE_IN,0,1)
 var dark:=clampf((age-FADE_IN-HOLD)/DARKEN,0,1)
 shade.color.a=0.35*clampf(age/FADE_IN,0,1)+0.65*dark
 if dark>=1:
  cutin.hide()
  if not panel.visible:panel.show();call_deferred("layout")
  return_button.text="回到房间   %d s" % maxi(0,ceili(30-(age-FADE_IN-HOLD-DARKEN)))
  if age>=FADE_IN+HOLD+DARKEN+30:leave()
func leave() -> void:
 if emitted:return
 emitted=true;returned.emit()
