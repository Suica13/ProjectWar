extends RefCounted
## Positive values are physical keys. Negative values identify mouse buttons.
const DEFAULTS := {
	"up":KEY_W, "down":KEY_S, "left":KEY_A, "right":KEY_D,
	"boost":KEY_SHIFT, "guard":KEY_SPACE, "fire":-MOUSE_BUTTON_LEFT, "secondary":KEY_Q,
	"lock":-MOUSE_BUTTON_RIGHT, "tackle":KEY_E, "reload":KEY_R, "cycle":KEY_C, "scoreboard":KEY_TAB,
	"system":KEY_F, "form":KEY_T, "pilot":KEY_V, "interact":KEY_G,
	"slot1":KEY_1, "slot2":KEY_2, "slot3":KEY_3, "slot4":KEY_4, "slot5":KEY_5,
	"recall":KEY_Z, "map":KEY_M, "chat":KEY_ENTER,
	"zoom_in":-MOUSE_BUTTON_WHEEL_UP, "zoom_out":-MOUSE_BUTTON_WHEEL_DOWN,
}
const TITLES := {
	"up":"向上移动", "down":"向下移动", "left":"向左移动", "right":"向右移动",
	"boost":"推进 / 双击回避", "guard":"防御", "fire":"主武器射击", "secondary":"副武器射击",
	"lock":"锁定 / 瞄准镜", "tackle":"冲撞", "reload":"装填", "cycle":"切换副武器", "scoreboard":"积分榜",
	"system":"系统", "form":"飞行 / 变形", "pilot":"登机 / 下机", "interact":"互动",
	"slot1":"主武器 1", "slot2":"主武器 2", "slot3":"主武器 3", "slot4":"主武器 4", "slot5":"主武器 5",
	"recall":"紧急归投", "map":"战术地图", "chat":"聊天", "zoom_in":"拉近视角", "zoom_out":"拉远视角",
}
const MOUSE_NAMES := ["","鼠标左键","鼠标右键","鼠标中键","滚轮向上","滚轮向下","滚轮向左","滚轮向右","鼠标侧键 1","鼠标侧键 2"]
const HOLD := ["scoreboard","up","down","left","right","boost","guard","fire","secondary","system","form","pilot"]
const RESERVED := [KEY_ESCAPE, KEY_F9, KEY_O, KEY_KP_ENTER, KEY_UNKNOWN]

static func accepts(action: String, code: int) -> bool:
	if code <= -MOUSE_NAMES.size() or code == 0 or code in RESERVED: return false
	return action not in HOLD or -code not in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_LEFT,MOUSE_BUTTON_WHEEL_RIGHT]

static func load_keys(saved: Variant) -> Dictionary:
	if not saved is Dictionary: return DEFAULTS.duplicate()
	# Preserve custom bindings when upgrading from the old Tab-to-cycle layout.
	if not saved.has("scoreboard"):
		saved = saved.duplicate()
		var moved := "cycle" if saved.get("cycle", KEY_TAB) == KEY_TAB else "scoreboard"
		var occupied := DEFAULTS.duplicate()
		occupied.merge(saved, true)
		occupied.erase(moved)
		if moved == "cycle" or KEY_TAB in saved.values():
			for key in [KEY_C] + range(KEY_A, KEY_Z + 1) + range(KEY_0, KEY_9 + 1):
				if key in RESERVED: continue
				if key not in occupied.values():
					saved[moved] = key
					break
	var keys := {}
	var used := {}
	for action in DEFAULTS:
		var value = saved.get(action, DEFAULTS[action])
		if not (value is int or value is float) or not accepts(action,int(value)) or used.has(int(value)):
			return DEFAULTS.duplicate()
		keys[action] = int(value)
		used[int(value)] = true
	return keys

static func caption(code: int) -> String:
	if code < 0: return TranslationServer.translate(MOUSE_NAMES[-code])
	return OS.get_keycode_string(code)

static func event_code(event: InputEvent) -> int:
	if event is InputEventKey:
		if event.echo: return 0
		return event.physical_keycode if event.physical_keycode else event.keycode
	if event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		return -event.button_index
	return 0

static func held(code: int, allow_mouse: bool = true) -> bool:
	if code < 0: return allow_mouse and Input.is_mouse_button_pressed(-code)
	return Input.is_physical_key_pressed(code)
