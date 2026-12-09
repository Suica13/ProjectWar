extends VBoxContainer

const W = preload("res://scripts/ui/menu_widgets.gd")
const Layout = preload("res://scripts/maps/expedition.gd")
var room_page
var cards := GridContainer.new()
var map_view := preload("res://scripts/deployment_map.gd").new()
var entries := OptionButton.new()
var launch := Button.new()
var signature := ""
var locked := false

func _ready():
	size_flags_vertical=Control.SIZE_EXPAND_FILL
	add_child(W.label("合作行动  /  最终编组确认",24))
	var body:=HBoxContainer.new()
	body.size_flags_vertical=Control.SIZE_EXPAND_FILL
	add_child(body)
	var scroll:=ScrollContainer.new()
	scroll.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	cards.columns=2;cards.size_flags_horizontal=Control.SIZE_EXPAND_FILL;scroll.add_child(cards)
	var right:=VBoxContainer.new()
	right.size_flags_horizontal=Control.SIZE_EXPAND_FILL;body.add_child(right)
	map_view.size_flags_vertical=Control.SIZE_EXPAND_FILL;right.add_child(map_view)
	map_view.briefing=true
	map_view.spawn_choices=[Session.city.expedition.entry0,Session.city.expedition.entry1]
	map_view.base_selected.connect(select_entry)
	for title in ["入口 A","入口 B"]:entries.add_item(title)
	entries.item_selected.connect(select_entry);right.add_child(entries)
	right.add_child(W.label("1  歼灭精英小队       2  占领并守住 30 秒\n3  回收物资 → 3B 提交       4  摧毁敌方基地\n+  米迪亚补给点       撤  全任务完成后开放"))
	var actions:=HBoxContainer.new();add_child(actions)
	actions.add_child(W.button("返回房间",func():
		if room_page.online_mode:LobbyClient.send({"type":"briefing","open":false})
		else:Session.room.briefing=false;room_page.refresh()))
	actions.add_child(W.label("点击自己的机体头像修改编组。机体被击毁后，本次行动内无法再次出击。"))
	launch.pressed.connect(confirm);actions.add_child(launch)

func select_entry(index:int):
	if not Session.room.get("is_host",true):
		map_view.selected_base=int(Session.room.get("entry",0));map_view.if_markers_redraw();return
	if room_page.online_mode:LobbyClient.send({"type":"briefing","entry":index})
	else:Session.room.entry=index;refresh()

func confirm():
	if not Session.formation_issues().is_empty():return
	if room_page.online_mode:
		if Session.room.is_host:LobbyClient.start_battle()
		else:LobbyClient.set_ready(true)
	else:
		Session.room.briefing=false
		room_page.start_requested.emit()

func refresh():
	var online:bool=room_page.online_mode
	var host:bool=Session.room.get("is_host",true)
	locked=online and Session.room.ready
	var members:Array=LobbyClient.room.members if online else [{"id":LobbyClient.peer_id,"name":Session.pilot_name}]
	var issues:Array=Session.formation_issues()
	launch.text="开始游戏" if host else ("已确认编组" if locked else "准备")
	launch.disabled=locked or not issues.is_empty() or host and members.any(func(m):return int(m.id)!=LobbyClient.peer_id and not m.get("ready",false))
	if not issues.is_empty():launch.text="请调整编组"
	launch.tooltip_text=" / ".join(issues) if not issues.is_empty() else "所有成员确认后出击"
	entries.disabled=not host;entries.select(int(Session.room.get("entry",0)))
	map_view.selected_base=entries.selected;map_view.if_markers_redraw()
	var stamp:=str(hash([members.map(func(m):return [m.id,m.name,m.get("ready",false),m.get("formation",[])]),Session.formation,locked]))
	if signature==stamp:return
	signature=stamp;W.clear(cards)
	for m in members:
		var panel:=PanelContainer.new();cards.add_child(panel)
		var column:=VBoxContainer.new();panel.add_child(column)
		column.add_child(W.label(str(m.name)+(" ✓" if m.get("ready",false) else "")))
		var local:bool=int(m.id)==LobbyClient.peer_id
		var slots:Array=Session.formation if local else m.get("formation",[])
		for slot in range(slots.size()):
			var config:Dictionary=slots[slot]
			if local and not locked:
				var pick:=MenuButton.new()
				pick.custom_minimum_size=Vector2(88,50)
				pick.expand_icon=true
				pick.icon=load(Catalog.index[config.unit].icon) if config.enabled else null
				pick.text="" if config.enabled else "＋"
				pick.tooltip_text="修改槽位 %d · %s"%[slot+1,Catalog.index[config.unit].name if config.enabled else "空槽"]
				column.add_child(pick)
				var popup:=pick.get_popup()
				popup.add_item("空槽",0)
				for unit in Catalog.index:
					popup.add_item(Catalog.index[unit].name)
					popup.set_item_metadata(popup.item_count-1,unit)
				popup.index_pressed.connect(func(i):
					if locked:return
					if i==0:Session.formation[slot].enabled=false
					else:Session.formation[slot]=Session.default_config(popup.get_item_metadata(i))
					if online:LobbyClient.update_formation()
					refresh())
			else:
				var icon=W.icon(Catalog.index[config.unit].icon if config.enabled else "",Vector2(72,50))
				column.add_child(icon)
