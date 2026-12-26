extends RefCounted
## 只把实际键位换成游戏动作。文本框、窗口导航和本地化文字仍接收原事件。
const GROUPS := ["行走与互动", "武器与战斗", "界面与城务"]
const ACTIONS := {
	"move_forward":[KEY_W,"前进 / 双击催马",0], "move_back":[KEY_S,"后退 / 双击勒停",0],
	"move_left":[KEY_A,"左移 / 骑马左转",0], "move_right":[KEY_D,"右移 / 骑马右转",0],
	"jump":[KEY_SPACE,"跳跃 / 马匹腾跃",0], "sprint":[KEY_SHIFT,"加速 / 望远",0],
	"crouch":[KEY_Z,"按住下蹲",0], "interact":[KEY_F,"交谈 / 拾取 / 上下马",0],
	"names":[KEY_ALT,"按住查看城内姓名",0], "walk":[KEY_CAPSLOCK,"切换步行 / 跑步",0],
	"technique":[KEY_X,"步战架矛 / 骑乘压枪",1], "stow":[KEY_BACKSLASH,"收起 / 拔出兵器",1],
	"kick":[KEY_E,"踢击 / 举盾时盾击",1], "drop":[KEY_G,"放下手中兵器",1],
	"arrows":[KEY_R,"切换箭袋位置",1], "look":[KEY_QUOTELEFT,"按住自由观察",1],
	"wheel":[KEY_TAB,"短按城务 / 长按轮盘",2], "bag":[KEY_I,"行囊",2],
	"study":[KEY_C,"技能",2], "troops":[KEY_P,"部队名册",2],
	"post":[KEY_J,"驿站书信",2], "map":[KEY_M,"舆图",2],
	"wait":[KEY_T,"等待 / 校场换对手",2], "face":[KEY_V,"人物容貌",2],
	"banner":[KEY_B,"编辑旗帜",2]
}
const ENGINE := ["move_forward","move_back","move_left","move_right","jump","sprint","interact"]
const SPECIAL := {KEY_BACKSLASH:"、",KEY_SPACE:"空格",KEY_TAB:"Tab",KEY_SHIFT:"Shift",KEY_CTRL:"Ctrl",KEY_ALT:"Alt",KEY_CAPSLOCK:"Caps Lock",KEY_QUOTELEFT:"`"}
static var assigned := {}
static var _logical := {}
static var marker_opacity := .78


static func valid(key: int) -> bool:
	# 数字行和功能键留给军令，导航与退出键保持可靠。
	return (key >= KEY_A and key <= KEY_Z) or key in SPECIAL or key in [
		KEY_COMMA, KEY_PERIOD, KEY_SLASH, KEY_SEMICOLON, KEY_APOSTROPHE,
		KEY_BRACKETLEFT, KEY_BRACKETRIGHT, KEY_MINUS, KEY_EQUAL]


static func raw(e: InputEventKey) -> int:
	if e.unicode == 0x3001 or e.keycode == 0x3001 or e.physical_keycode == KEY_BACKSLASH:
		return KEY_BACKSLASH
	return e.keycode if e.keycode != KEY_NONE else e.physical_keycode


static func code(e: InputEventKey) -> int:
	var key := raw(e)
	return _logical.get(key,key)


static func name_of(key: int) -> String:
	return SPECIAL.get(key,OS.get_keycode_string(key))


static func caption(action: String) -> String:
	return name_of(assigned.get(action,ACTIONS[action][0]))


static func held(action: String) -> bool:
	return Input.is_key_pressed(assigned.get(action,ACTIONS[action][0]))


static func owner(key: int) -> String:
	for id: String in ACTIONS:
		if assigned.get(id,ACTIONS[id][0]) == key:
			return id
	return ""


static func bind(action: String, key: int, swap := false) -> bool:
	if action not in ACTIONS or not valid(key):
		return false
	var other := owner(key)
	if other != "" and other != action:
		if not swap:
			return false
		assigned[other] = assigned.get(action,ACTIONS[action][0])
	assigned[action] = key
	apply()
	return true


static func apply() -> void:
	_logical.clear()
	for id: String in ACTIONS:
		_logical[ACTIONS[id][0]] = KEY_NONE
	for id: String in ACTIONS:
		var target: int = assigned.get(id,ACTIONS[id][0])
		_logical[target] = ACTIONS[id][0]
		if not id in ENGINE:
			continue
		if not InputMap.has_action(id):
			InputMap.add_action(id,.2)
		if Input.is_action_pressed(id):
			Input.action_release(id)
		for old in InputMap.action_get_events(id):
			if old is InputEventKey:
				InputMap.action_erase_event(id,old)
		var e := InputEventKey.new()
		e.keycode = target as Key
		InputMap.action_add_event(id,e)


static func load_from(c: ConfigFile) -> void:
	var next := {}
	var seen := {}
	for id: String in ACTIONS:
		var k = c.get_value("keys",id,ACTIONS[id][0])
		if not k is int or not valid(k) or seen.has(k):
			reset()
			return
		next[id] = k
		seen[k] = true
	assigned = next
	apply()


static func save_to(c: ConfigFile) -> void:
	for id: String in ACTIONS:
		c.set_value("keys",id,assigned.get(id,ACTIONS[id][0]))


static func reset() -> void:
	assigned.clear()
	apply()
