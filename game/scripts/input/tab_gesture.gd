extends RefCounted
const Keys := preload("res://scripts/input/bindings.gd")
## 同一次 Tab 从按下到松手只产生一个结果。场景负责判断当前界面能否接收它。
signal tapped
signal opened
signal pointed(direction: int)
signal closed(choice: int)

const HOLD_MS := 230
const MOVE_MIN := 8.0
const DIR_BIAS := 1.45
const ARROWS := [KEY_UP, KEY_RIGHT, KEY_DOWN, KEY_LEFT]

var pending: bool:
	get: return _since >= 0
var active := false
var selected := -1
var _since := -1
var _motion := Vector2.ZERO


func press(now_ms: int) -> void:
	if not pending and not active:
		_since = now_ms


func tick(now_ms: int, allowed: bool) -> void:
	if not pending:
		return
	if not allowed:
		cancel()
	elif now_ms - _since >= HOLD_MS:
		_since = -1
		active = true
		opened.emit()


func cancel() -> void:
	_since = -1
	if active:
		_finish(-1)


func _finish(choice: int) -> void:
	active = false
	selected = -1
	_motion = Vector2.ZERO
	closed.emit(choice)


## 返回 true 表示本次输入已由 Tab 消费。等待长按时，其他按键仍可执行原操作。
func handle(event: InputEvent, now_ms: int) -> bool:
	if pending:
		if event is InputEventKey and Keys.code(event) == KEY_TAB:
			if not event.pressed:
				var short_press := now_ms - _since < HOLD_MS
				_since = -1
				if short_press:
					tapped.emit()
			return true
		if event is InputEventKey and event.pressed and not event.echo:
			cancel()
			return event.keycode == KEY_ESCAPE
		if event is InputEventMouseButton and event.pressed:
			cancel()
		return false
	if not active:
		return false
	var want := -1
	if event is InputEventMouseMotion:
		_motion = _motion * 0.55 + event.relative
		want = _direction(_motion)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		cancel()
	elif event is InputEventKey and not event.echo:
		if Keys.code(event) == KEY_TAB and not event.pressed:
			_finish(selected)
		elif event.pressed and event.keycode == KEY_ESCAPE:
			cancel()
		elif event.pressed:
			want = ARROWS.find(event.keycode)
			if want != -1:
				_motion = Vector2.ZERO
	if want != -1 and want != selected:
		selected = want
		pointed.emit(want)
	return true


## 按鼠标移动方向给方位（0 上 / 1 右 / 2 下 / 3 左）。
## 几乎没动、或者正好卡在 45° 对角线上时返回 -1 —— 保持当前选中，不乱跳。
static func _direction(d: Vector2) -> int:
	if d.length() < MOVE_MIN:
		return -1
	var ax := absf(d.x)
	var ay := absf(d.y)
	if ax > ay * DIR_BIAS:
		return 1 if d.x > 0.0 else 3
	if ay > ax * DIR_BIAS:
		return 0 if d.y < 0.0 else 2
	return -1
