extends RefCounted
# Positive values are button index + 1 (A is button zero). Triggers have their own codes.
const LT := -1
const RT := -2
const DEFAULTS := {
	"fire":RT, "guard":LT, "boost":JOY_BUTTON_LEFT_SHOULDER+1, "secondary":JOY_BUTTON_RIGHT_SHOULDER+1,
	"pilot":JOY_BUTTON_A+1, "lock":JOY_BUTTON_B+1, "reload":JOY_BUTTON_X+1, "next":JOY_BUTTON_Y+1,
	"cycle":JOY_BUTTON_LEFT_STICK+1, "tackle":JOY_BUTTON_RIGHT_STICK+1, "map":JOY_BUTTON_BACK+1,
	"system":JOY_BUTTON_DPAD_UP+1, "form":JOY_BUTTON_DPAD_RIGHT+1, "scoreboard":JOY_BUTTON_DPAD_LEFT+1,
	"recall":JOY_BUTTON_DPAD_DOWN+1,
}
const TITLES := {
	"fire":"主武器射击", "guard":"防御", "boost":"推进 / 双击回避", "secondary":"副武器射击",
	"pilot":"轻按互动或登机 / 长按下机", "lock":"锁定 / 瞄准镜", "reload":"装填", "next":"主武器轮盘",
	"cycle":"副武器轮盘", "tackle":"冲撞", "map":"战术地图", "system":"系统",
	"form":"飞行 / 变形 / 长按脱出", "scoreboard":"积分榜", "recall":"紧急归投",
}
const BUTTON_NAMES := ["A","B","X","Y","View","","Menu","L3","R3","LB","RB","↑","↓","←","→"]

static func event_code(event: InputEvent) -> int:
	if event is InputEventJoypadButton: return event.button_index + 1
	if event is InputEventJoypadMotion:
		if event.axis == JOY_AXIS_TRIGGER_LEFT: return LT
		if event.axis == JOY_AXIS_TRIGGER_RIGHT: return RT
	return 0

static func held(code: int) -> bool:
	if code == LT: return Gamepad.trigger(JOY_AXIS_TRIGGER_LEFT)
	if code == RT: return Gamepad.trigger(JOY_AXIS_TRIGGER_RIGHT)
	return Gamepad.held(code - 1)

static func accepts(_action: String, code: int) -> bool:
	return code in [LT,RT] or (code > 0 and code <= BUTTON_NAMES.size() and code not in [JOY_BUTTON_GUIDE+1, JOY_BUTTON_START+1])

static func caption(code: int) -> String:
	if code < 0: return "LT" if code == LT else "RT"
	return BUTTON_NAMES[code - 1]

static func load_keys(saved: Variant) -> Dictionary:
	if not saved is Dictionary: return DEFAULTS.duplicate()
	var keys := {}
	for action in DEFAULTS:
		var value = saved.get(action, DEFAULTS[action])
		# Prefer a customized old binding over the unchanged half of a merged pair.
		if action == "form" and not saved.has("form"):
			value = saved.get("transform", value)
			if value == DEFAULTS.form and saved.get("flight",JOY_BUTTON_DPAD_LEFT+1) != JOY_BUTTON_DPAD_LEFT+1:
				value = saved.flight
		if action == "system" and value == DEFAULTS.system and saved.get("boost_system",JOY_BUTTON_DPAD_DOWN+1) != JOY_BUTTON_DPAD_DOWN+1:
			value = saved.boost_system
		# Older profiles may have assigned a newly introduced default to another action.
		if action in ["scoreboard","recall"] and not saved.has(action) and value in keys.values():
			for code in range(1, BUTTON_NAMES.size()+1):
				if accepts(action,code) and code not in keys.values():
					value = code
					break
		if not (value is int or value is float) or not accepts(action,int(value)) or keys.values().has(int(value)):
			return DEFAULTS.duplicate()
		keys[action] = int(value)
	return keys
