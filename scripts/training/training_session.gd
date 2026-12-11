extends RefCounted
static func prepare():
	var root=Engine.get_main_loop().root
	root.get_node("LobbyClient").disconnect_server()
	var session=root.get_node("Session")
	session.create_room()
	session.room.merge({"training":true,"team_size":1,"enemies":3,"ready":true,"faction":false,"duration":86400,"player_team":0},true)
	session.select_map("TRAINING")
