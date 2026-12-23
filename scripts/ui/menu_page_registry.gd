extends RefCounted
const SCENES = {
	"tasks": preload("res://scenes/main_menu/pages/contact/tasks.tscn"),
	"procurement": preload("res://scenes/main_menu/pages/contact/procurement.tscn"),
	"development": preload("res://scenes/main_menu/pages/base/development.tscn"),
	"hangar": preload("res://scenes/main_menu/pages/base/hangar.tscn"),
	"formation": preload("res://scenes/main_menu/pages/base/formation.tscn"),
	"customize": preload("res://scenes/main_menu/pages/base/customization.tscn"),
	"facilities": preload("res://scenes/main_menu/pages/base/facilities.tscn"),
	"catalog": preload("res://scenes/main_menu/pages/catalog/unit_browser.tscn"),
	"room": preload("res://scenes/main_menu/pages/lobby/room.tscn"),
	"create_battle": preload("res://scenes/main_menu/pages/lobby/create_battle.tscn"),
	"server_browser": preload("res://scenes/main_menu/pages/lobby/server_browser.tscn"),
	"room_browser": preload("res://scenes/main_menu/pages/lobby/room_browser.tscn"),
	"lobby": preload("res://scenes/main_menu/pages/lobby/home.tscn"),
	"dorm": preload("res://scenes/main_menu/pages/base/dorm.tscn"),
	"warehouse": preload("res://scenes/main_menu/pages/base/warehouse.tscn"),
	"weapons": preload("res://scenes/main_menu/pages/catalog/weapons.tscn"),
}
# Live room/connection pages are rebuilt; equipment pages use a data signature.
const RETAINED = ["hangar", "formation", "facilities", "catalog", "lobby", "dorm", "warehouse", "weapons", "customize", "development"]
static func create(id: String) -> Control:
	return SCENES[id].instantiate()
