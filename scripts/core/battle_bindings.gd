extends RefCounted
## Positive values are physical keys. Negative values identify mouse buttons.
const DEFAULTS := {
	"up":KEY_W, "down":KEY_S, "left":KEY_A, "right":KEY_D,
	"boost":KEY_SHIFT, "guard":KEY_SPACE, "fire":-MOUSE_BUTTON_LEFT, "secondary":KEY_Q,
	"lock":-MOUSE_BUTTON_RIGHT, "tackle":KEY_E, "reload":KEY_R, "cycle":KEY_C, "secondary_mode":KEY_X, "primary_wheel":KEY_TAB, "scoreboard":KEY_I,
	"system":KEY_F, "form":KEY_T, "pilot":KEY_V, "interact":KEY_G,
	"slot1":KEY_1, "slot2":KEY_2, "slot3":KEY_3, "slot4":KEY_4, "slot5":KEY_5, "slot6":KEY_6,
	"slot7":KEY_7, "slot8":KEY_8, "slot9":KEY_9, "slot10":KEY_0,
	"recall":KEY_Z, "map":KEY_M, "chat":KEY_ENTER,
	"zoom_in":-MOUSE_BUTTON_WHEEL_UP, "zoom_out":-MOUSE_BUTTON_WHEEL_DOWN,
}
const TITLES := {
	"up":"向上移动", "down":"向下移动", "left":"向左移动", "right":"向右移动",
	"boost":"推进 / 双击回避", "guard":"防御", "fire":"主武器射击", "secondary":"副武器射击",
	"lock":"锁定 / 瞄准镜", "tackle":"冲撞", "reload":"装填", "cycle":"切换副武器", "secondary_mode":"切换副武器射击模式", "primary_wheel":"主武器轮盘", "scoreboard":"积分榜",
	"system":"系统", "form":"飞行 / 变形 / 长按脱出", "pilot":"登机 / 下机", "interact":"互动",
	"slot1":"武器槽 1", "slot2":"武器槽 2", "slot3":"武器槽 3", "slot4":"武器槽 4", "slot5":"武器槽 5", "slot6":"武器槽 6",
	"slot7":"武器槽 7", "slot8":"武器槽 8", "slot9":"武器槽 9", "slot10":"武器槽 10",
	"recall":"紧急归投", "map":"战术地图", "chat":"聊天", "zoom_in":"拉近视角", "zoom_out":"拉远视角",
}
const MOUSE_NAMES := ["","鼠标左键","鼠标右键","鼠标中键","滚轮向上","滚轮向下","滚轮向左","滚轮向右","鼠标侧键 1","鼠标侧键 2"]
const HOLD := ["primary_wheel","scoreboard","up","down","left","right","boost","guard","fire","secondary","system","form","pilot"]
const RESERVED := [KEY_ESCAPE, KEY_F9, KEY_O, KEY_KP_ENTER, KEY_UNKNOWN]

static func accepts(action: String, code: int) -> bool:
	if code <= -MOUSE_NAMES.size() or code == 0 or code in RESERVED: return false
	return action not in HOLD or -code not in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_LEFT,MOUSE_BUTTON_WHEEL_RIGHT]

static func load_keys(saved: Variant) -> Dictionary:
	if not saved is Dictionary: return DEFAULTS.duplicate()
	# Retain existing custom X bindings when upgrading an older profile.
	if not saved.has("secondary_mode") and KEY_X in saved.values():
		saved = saved.duplicate()
		for key in [KEY_H,KEY_J,KEY_N]+range(KEY_A,KEY_Z+1)+range(KEY_0,KEY_9+1):
			if key not in DEFAULTS.values() and key not in saved.values() and key not in RESERVED and key!=KEY_B:
				saved.secondary_mode = key
				break
	# Fill unbound slots in order without taking a key from an older profile.
	saved = saved.duplicate()
	var occupied_keys: Array = saved.values()
	for action in DEFAULTS:
		if not action.begins_with("slot") and not saved.has(action): occupied_keys.append(DEFAULTS[action])
	for i in range(1,11):
		var slot := "slot"+str(i)
		if saved.has(slot): continue
		for key in [DEFAULTS[slot],KEY_7,KEY_8,KEY_9,KEY_0]+range(KEY_A,KEY_Z+1)+range(KEY_F1,KEY_F12+1):
			if key not in occupied_keys and key not in RESERVED and key!=KEY_B:
				saved[slot] = key
				occupied_keys.append(key)
				break
	# Migrate both old Tab layouts without stealing a custom I, Tab or C.
	if not saved.has("primary_wheel"):
		saved = saved.duplicate()
		if not saved.has("scoreboard") and saved.get("cycle",KEY_TAB)==KEY_TAB:
			saved.erase("cycle")
		if saved.get("scoreboard")==KEY_TAB: saved.erase("scoreboard")
		var occupied := []
		for action in DEFAULTS:
			if saved.has(action): occupied.append(saved[action])
			elif action not in ["primary_wheel","scoreboard","cycle"]: occupied.append(DEFAULTS[action])
		for action in ["primary_wheel","scoreboard","cycle"]:
			if saved.has(action): continue
			for key in [DEFAULTS[action]] + range(KEY_A, KEY_Z+1) + range(KEY_0, KEY_9+1):
				if key in RESERVED or key==KEY_B or key in occupied: continue
				saved[action] = key
				occupied.append(key)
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
