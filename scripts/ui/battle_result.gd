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
 shade=$Shade;cutin=$Cutin;panel=$Panel;return_button=$Panel/Column/Footer/Return
 cutin.text=outcome();cutin.show();panel.hide()
 if int(result.winner)>=0 and int(result.winner)!=player_team:
  cutin.add_theme_stylebox_override("normal",Widgets.style("501e29","fa6571"))
  cutin.add_theme_color_override("font_outline_color",Color("71212a"))
 cutin.add_theme_color_override("font_color",Color("b8f5ff") if result.winner==player_team else Color("ffaaaa"))
 $Panel/Column/Heading/Outcome.text=outcome()
 for team in range(2):
  var key := "TeamA" if team==0 else "TeamB"
  get_node("Panel/Column/Heading/"+key).text=("A · 守序" if team==0 else "B · 反抗")+"    %d / %d" % [int(result.gauge[team]),int(result.get("initial_gauge",2000))]
  if result.has("mission"):
   get_node("Panel/Column/Heading/"+key).text=("行动目标  %d / 4"%int(result.mission.completed)) if team==0 else ("小队撤离  %d / %d"%[result.mission.evacuated,result.mission.players])
  var column=get_node("Panel/Column/Body/"+key+"/Column")
  fill_row(column.get_node("Header"),["#","玩家","击杀","死亡","助攻","积分"])
  var entries:Array=result.get("rows",[]).filter(func(row):return int(row.team)==team)
  entries.sort_custom(func(a,b):return int(a.points)>int(b.points))
  for index in range(entries.size()):
   var row:Dictionary=entries[index]
   var frame=preload("res://scenes/battle/components/result_row.tscn").instantiate()
   frame.get_node("Row/Player").auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
   fill_row(frame,[str(index+1),str(row.name),str(row.kills),str(row.deaths),str(row.assists),str(row.points)])
   if int(row.id)==player_id:frame.add_theme_stylebox_override("panel",Widgets.style("194b56","25414d"))
   column.get_node("Scroll/Rows").add_child(frame)
 return_button.pressed.connect(leave);advance(0)
func outcome() -> String:return "平 局" if int(result.winner)<0 else ("胜 利" if int(result.winner)==player_team else "失 败")
func fill_row(frame: Control, values: Array):
 for i in range(values.size()):frame.get_node("Row").get_child(i).text=str(values[i])
func _process(delta:float) -> void:advance(delta)
func advance(delta:float) -> void:
 age+=delta
 cutin.modulate.a=clampf(age/FADE_IN,0,1)
 var dark:=clampf((age-FADE_IN-HOLD)/DARKEN,0,1)
 shade.color.a=0.35*clampf(age/FADE_IN,0,1)+0.65*dark
 if dark>=1:
  cutin.hide()
  if not panel.visible:panel.show()
  return_button.text="回到房间   %d s" % maxi(0,ceili(30-(age-FADE_IN-HOLD-DARKEN)))
  if age>=FADE_IN+HOLD+DARKEN+30:leave()
func leave() -> void:
 if emitted:return
 emitted=true;returned.emit()
