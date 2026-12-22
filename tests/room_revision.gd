extends SceneTree
const Factions = preload("res://scripts/core/faction_rules.gd")
var failed := 0
func _initialize(): call_deferred("run")
func check(ok, title):
 print("PASS: " if ok else "FAIL: ", title)
 if not ok: failed += 1
func run():
 root.size = Vector2i(1280, 720)
 var session = root.get_node("Session"); var catalog = root.get_node("Catalog")
 session.reset_formation(); session.create_room()
 check(Factions.matches(["EFSF"], "order") and Factions.matches(["OMNI"], "order") and not Factions.matches(["ZEON"], "order"), "order parent membership")
 check(Factions.matches(["ZEON"], "rebellion") and Factions.matches(["ZAFT"], "rebellion"), "rebellion parent membership")
 Factions.data().groups[0].members.append({"id":"FUTURE", "name":"Future"})
 check(Factions.matches(["FUTURE"], "order"), "future child uses same hierarchy")
 Factions.data().groups[0].members.pop_back()
 check(catalog.list_units("order").size() == catalog.list_units("EFSF").size() and catalog.list_units("order").size() > 0, "catalog parent filter")
 var menu = load("res://scenes/main_menu/menu.tscn").instantiate(); root.add_child(menu); menu.show_page("room")
 var room = menu.page_content.get_child(0)
 room.get_node("Actions/RemoveAI").pressed.emit()
 check(session.room_count(0) == 1 and session.room_count(1) == 0, "remove AI preserves only player")
 session.room.capacity = 18; room.team_column(1).get_node("Head/Fill").pressed.emit()
 check(session.room_count(1) == 18 and session.initial_strength() == 18 * 5000, "fill and strength use actual population")
 room.team_column(1).get_node("Pagination/Next").pressed.emit()
 check(room.pages[1] == 1 and "B06" in room.team_column(1).get_node("Seats/Seat0/Margin/Row/Info/Name").text, "six seats per page")
 room.team_column(1).get_node("Seats/Seat0/Margin/Row/Remove").pressed.emit()
 check(session.room_count(1) == 17, "remove paged AI")
 session.select_map("ORBITAL_FRONT_3BASE"); room.refresh(); room.team_column(1).get_node("Head/Fill").pressed.emit()
 check(session.room_count(1) == 25 and room.team_column(1).get_node("Pagination/Page").text == "2 / 5", "L map has 25 seats paginated")
 session.select_map("NEWCITY_01"); room.remove_all_ai(); room.team_column(1).get_node("Head/Join").pressed.emit()
 check(session.room_count(0) == 0 and session.room_count(1) == 1 and session.room.player_team == 1, "join B moves actual player")
 session.room.faction = true
 check(not session.formation_issues().is_empty(), "B rejects mixed faction formation")
 session.room.faction = false
 var chat = room.find_child("RoomChat", true, false)
 chat.get_node("Compose/Input").text = "room interaction test"; chat.get_node("Compose/Send").pressed.emit()
 check("room interaction test" in chat.get_node("History").text and chat.get_node("Compose/Input").text.is_empty(), "local chat sends and clears input")
 room.get_node("Actions/Formation").pressed.emit()
 check(session.can_start(), "confirm formation enables start")
 await menu.start_battle(); var screen = menu.battle_screen
 screen.set_physics_process(false); screen.world.set_physics_process(false)
 check(screen.world.actors.size() == 1 and screen.world.player.team == 1, "battle spawns only occupied seats with B player")
 check("room interaction test" in screen.deployment.find_child("RoomChat", true, false).get_node("History").text, "deployment shares room chat")
 for i in range(5): await process_frame
 var top = screen.deployment.get_node("Column/Top"); var bottom = screen.deployment.get_node("Column/Bottom")
 check(abs(top.get_child(1).global_position.x - bottom.get_child(1).global_position.x) < 2, "deployment right columns align at 720p")
 check(abs(top.get_child(0).size.x - bottom.get_child(0).size.x) < 2, "deployment left columns align at 720p")
 check(screen.deployment.get_global_rect().end.x <= 1280 and screen.deployment.get_global_rect().end.y <= 720, "deployment fits 720p")
 menu.queue_free(); await process_frame; await process_frame
 print("ROOM REVISION failures: ", failed); quit(failed)
