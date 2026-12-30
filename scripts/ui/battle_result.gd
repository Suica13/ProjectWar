extends Control
signal returned
const Widgets = preload("res://scripts/ui/menu_widgets.gd")
const Budget = preload("res://scripts/core/battle_budget.gd")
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
 $Panel/Column/Heading/Outcome.add_theme_color_override("font_color", Color("f5b942") if result.winner==player_team else (Color("f06464") if result.winner>=0 else Color.WHITE))
 for team in 2:
  var label: Label = $Panel/Column/Heading/TeamA if team==0 else $Panel/Column/Heading/TeamB
  label.add_theme_color_override("font_color",Color("4cc3e0") if team==player_team else Color("f06464"))
  label.text=tr("A · 守序" if team==0 else "B · 反抗")
  if result.has("attacker"):
   label.text=("A · " if team==0 else "B · ")+tr("进攻" if team==int(result.attacker) else "防守")
  if result.has("mission"):
   label.text=tr("行动目标  %d / 4")%int(result.mission.completed) if team==0 else tr("小队撤离  %d / %d")%[result.mission.evacuated,result.mission.players]
 $Panel/Column/Body/Standings.show_result(result, player_team, player_id)
 return_button.pressed.connect(leave)
 advance(0)

func show_receipt(receipt: Dictionary) -> void:
 var footer = $Panel/Column/Footer
 var terms := {"Opening":receipt.opening, "Score":receipt.income, "Cost":receipt.spent, "Bonus":receipt.bonus, "Total":receipt.total}
 for key in terms:
  var label:Label=footer.get_node("Payout/Terms/"+key+"/Value")
  label.text=Budget.amount_text(terms[key])
  if label.text.length()>7:label.add_theme_font_size_override("font_size",18)
 footer.get_node("Spacer").hide()
 footer.get_node("Payout").show()

func _input(event: InputEvent) -> void:
 if not panel.visible or emitted: return
 var board=$Panel/Column/Body/Standings
 if board.drag_list(event):
  get_viewport().set_input_as_handled()
 elif event is InputEventJoypadButton and event.pressed:
  if event.button_index in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER,JOY_BUTTON_DPAD_UP,JOY_BUTTON_DPAD_DOWN]:
   board.source="pad"
   board.pad_button(event.button_index)
   board.scrolls[board.selected].grab_focus()
   get_viewport().set_input_as_handled()
  elif event.button_index == JOY_BUTTON_B:
   return_button.grab_focus()
   get_viewport().set_input_as_handled()

func outcome() -> String:return "平 局" if int(result.winner)<0 else ("胜 利" if int(result.winner)==player_team else "失 败")
func _process(delta:float) -> void:advance(delta)
func advance(delta:float) -> void:
 age+=delta
 cutin.modulate.a=clampf(age/FADE_IN,0,1)
 var dark:=clampf((age-FADE_IN-HOLD)/DARKEN,0,1)
 shade.color.a=0.35*clampf(age/FADE_IN,0,1)+0.65*dark
 if dark>=1:
  cutin.hide()
  if not panel.visible:
   panel.show()
   $Panel/Column/Body/Standings._center_player.call_deferred()
   if Gamepad.active:return_button.grab_focus()
  return_button.text=tr("回到房间   %d s") % maxi(0,ceili(30-(age-FADE_IN-HOLD-DARKEN)))
  if age>=FADE_IN+HOLD+DARKEN+30:leave()
func leave() -> void:
 if emitted:return
 emitted=true;returned.emit()
