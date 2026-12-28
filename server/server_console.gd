extends Control
const W=preload("res://scripts/ui/basic_widgets.gd")
var server:Node
var port_input:SpinBox
var bind_input:LineEdit
var name_input:LineEdit
var start_button:Button
var stop_button:Button
var status:Label
var stats:Label
var room_list:Tree
var log_text:RichTextLabel
var config_path:=OS.get_executable_path().get_base_dir().path_join("server.cfg")
var last_summary:=""
var elapsed:=0.0
var running_since:=0
var rows:Array=[]
func _ready() -> void:
 if ProjectSettings.get_setting("application/run/server_only",false):
  preload("res://server/lobby_server.gd").configure_process()
 set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 get_tree().auto_accept_quit=false
 DisplayServer.window_set_title("ProjectWar 服务端控制台")
 DisplayServer.window_set_min_size(Vector2i(760,600))
 var audio:=get_node_or_null("/root/GameAudio")
 if audio:audio.enabled=false
 AudioServer.set_bus_mute(0,true)
 var background:=Panel.new();background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 background.add_theme_stylebox_override("panel",W.style("0c1b24","34596b"));add_child(background)
 var margin:=MarginContainer.new();margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 for edge in ["left","right","top","bottom"]:margin.add_theme_constant_override("margin_"+edge,24)
 add_child(margin)
 var column:=VBoxContainer.new();column.add_theme_constant_override("separation",14);margin.add_child(column)
 column.add_child(W.label("PROJECT WAR  /  服务端控制台",26))
 column.add_child(W.label("填写监听端口后启动服务器。关闭窗口或停止服务器将断开所有玩家并结束战斗。",16))
 var settings:=GridContainer.new();settings.columns=3;settings.add_theme_constant_override("h_separation",16);column.add_child(settings)
 for heading in ["服务器名称","监听地址","端口"]:settings.add_child(W.label(heading,16))
 name_input=LineEdit.new();name_input.size_flags_horizontal=Control.SIZE_EXPAND_FILL;name_input.custom_minimum_size=Vector2(260,42);settings.add_child(name_input)
 bind_input=LineEdit.new();bind_input.custom_minimum_size.x=180;settings.add_child(bind_input)
 port_input=SpinBox.new();port_input.min_value=1;port_input.max_value=65535;port_input.step=1;port_input.custom_minimum_size.x=130;settings.add_child(port_input)
 var config:=ConfigFile.new();var error:=config.load(config_path)
 name_input.text=str(config.get_value("server","name","ProjectWar Server"))
 bind_input.text=str(config.get_value("server","bind","0.0.0.0"))
 port_input.value=int(config.get_value("server","port",13450))
 for argument in OS.get_cmdline_user_args():
  if argument.begins_with("--port="):port_input.value=int(argument.trim_prefix("--port="))
  elif argument.begins_with("--bind="):bind_input.text=argument.trim_prefix("--bind=")
  elif argument.begins_with("--name="):name_input.text=argument.trim_prefix("--name=")
 var actions:=HBoxContainer.new();actions.add_theme_constant_override("separation",12);column.add_child(actions)
 start_button=W.button("启动服务器",start_server);start_button.custom_minimum_size=Vector2(170,46);actions.add_child(start_button)
 start_button.add_theme_stylebox_override("normal",W.style("005069","39bad6"))
 stop_button=W.button("停止服务器",stop_server);stop_button.custom_minimum_size=Vector2(170,46);actions.add_child(stop_button)
 var spacer:=Control.new();spacer.size_flags_horizontal=Control.SIZE_EXPAND_FILL;actions.add_child(spacer)
 actions.add_child(W.button("关闭控制台",close_console))
 status=W.label("尚未启动 · 请选择端口并点击启动服务器",18);column.add_child(status)
 stats=W.label("在线玩家 0    房间 0    作战房间 0    AI 0",18);column.add_child(stats)
 room_list=Tree.new();room_list.columns=5;room_list.hide_root=true;room_list.column_titles_visible=true
 for i in range(5):room_list.set_column_title(i,["房间名称","状态","玩家 / AI","权威模式","人数上限"][i])
 room_list.size_flags_vertical=Control.SIZE_EXPAND_FILL;room_list.custom_minimum_size.y=170;column.add_child(room_list)
 column.add_child(W.label("运行日志",16))
 log_text=RichTextLabel.new();log_text.custom_minimum_size.y=120;log_text.scroll_following=true;column.add_child(log_text)
 if error!=OK and error!=ERR_FILE_NOT_FOUND:append_log("配置文件读取失败，使用默认配置："+error_string(error))
 append_log("控制台已就绪，服务器尚未启动。")
 update_controls();refresh_stats()
 if "--start" in OS.get_cmdline_user_args():
  port_input.get_line_edit().text=str(int(port_input.value))
  start_server()
func append_log(message:String) -> void:
 if log_text.get_line_count()>300:log_text.clear()
 log_text.append_text(Time.get_time_string_from_system()+"  "+message+"\n")
func start_server() -> void:
 if is_instance_valid(server):return
 port_input.apply()
 if bind_input.text.strip_edges().is_empty() or name_input.text.strip_edges().is_empty():
  status.text="请填写服务器名称和监听地址。";return
 var candidate=load("res://server/lobby_server.gd").new()
 candidate.port=int(port_input.value);candidate.bind_address=bind_input.text.strip_edges();candidate.server_name=name_input.text.strip_edges()
 candidate.turn_config_path=config_path
 add_child(candidate)
 var error:Error=candidate.listen()
 if error!=OK:
  candidate.queue_free();status.text="启动失败："+error_string(error)+"（请检查端口是否被占用、监听地址是否有效）"
  append_log(status.text);return
 server=candidate;running_since=Time.get_ticks_msec()
 append_log("中心服务器：TCP 大厅 + UDP 战斗，无需 TURN 或 Linux。请开放 TCP/UDP 同号端口。")
 status.text="运行中 · %s:%d" % [server.bind_address,server.port]
 append_log("服务器已启动 · %s:%d" % [server.bind_address,server.port])
 print("PROJECTWAR LOBBY READY ",server.bind_address,":",server.port," | ",server.server_name)
 if not "--start" in OS.get_cmdline_user_args():
  var config:=ConfigFile.new();config.load(config_path);config.set_value("server","bind",server.bind_address);config.set_value("server","port",server.port);config.set_value("server","name",server.server_name)
  error=config.save(config_path)
  if error!=OK:append_log("服务器运行正常，但配置无法保存："+error_string(error))
 update_controls();refresh_stats()
func stop_server() -> void:
 if is_instance_valid(server):
  server.set_process(false);server.shutdown()
  server.listener.stop();server.queue_free();server=null
  if ProjectSettings.get_setting("application/run/server_only",false):
   preload("res://server/lobby_server.gd").configure_process()
  append_log("服务器已停止，玩家连接已关闭。")
 status.text="已停止 · 可修改端口并重新启动";update_controls();refresh_stats()
func update_controls() -> void:
 var running:=is_instance_valid(server)
 start_button.disabled=running;stop_button.disabled=not running
 name_input.editable=not running;bind_input.editable=not running;port_input.editable=not running
func _process(delta:float) -> void:
 elapsed+=delta
 if elapsed<1.0:return
 elapsed=0;refresh_stats()
func refresh_stats() -> void:
 var players:=0;var rooms:=0;var active:=0;var bots:=0
 var next_rows:Array=[]
 if is_instance_valid(server):
  players=server.player_count();rooms=server.rooms.size()
  for room in server.rooms.values():
   var ai:=0;var humans:=0
   for member in room.members:
    if member.get("bot",false):ai+=1
    else:humans+=1
   bots+=ai
   if room.state in ["loading","playing"]:active+=1
   var states:={"waiting":"等待中","loading":"部署中","playing":"作战中","finished":"已结束"}
   next_rows.append([str(room.name),str(states.get(room.state,room.state)),"%d / %d" % [humans,ai],"房主权威",str(room.capacity)])
 if next_rows!=rows or room_list.get_root()==null:
  rows=next_rows
  room_list.clear();var root:=room_list.create_item()
  for values in rows:
   var item:=room_list.create_item(root)
   for i in range(5):item.set_text(i,values[i])
 var summary:="在线玩家 %d    房间 %d    作战房间 %d    AI %d" % [players,rooms,active,bots]
 var display:=summary
 if is_instance_valid(server):
  display+="\n总接收 RX %.1f KB/s    总发送 TX %.1f KB/s    排队 %.1f KB    跳帧 %d" % [server.network_rates.x/1024,server.network_rates.y/1024,server.queued_bytes/1024.0,server.udp.dropped_snapshots]
  display+="\n其中房主快照接收 %.1f KB/s    客机快照发送 %.1f KB/s    UDP 连接 %d" % [server.state_rates.x/1024,server.state_rates.y/1024,server.udp.connections.size()]
 if stats.text!=display:stats.text=display
 if summary!=last_summary:
  if not last_summary.is_empty():append_log(summary)
  last_summary=summary
func close_console() -> void:
 stop_server();get_tree().quit()
func _notification(what:int) -> void:
 if what==NOTIFICATION_WM_CLOSE_REQUEST:close_console()
func _exit_tree() -> void:
 if is_instance_valid(server):server.battles.shutdown();server.listener.stop()
