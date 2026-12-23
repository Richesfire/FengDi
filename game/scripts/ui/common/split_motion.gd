extends RefCounted
## 一对相向开合的货架，附栏与右架一起走。刷新行、切筛选不影响开合进度。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const ENTER := .33
const LEAVE := .18
var amount := 1.
var closing := false
var _host: Control
var _veil: CanvasItem
var _figure: CanvasItem
var _left: Control
var _right: Control
var _rail: Control
var _left_at := 0.
var _right_at := 0.
var _rail_at := 0.
var _left_span := 0.
var _right_span := 0.
var _tween: Tween
var _then := Callable()


func arrange(host: Control, left: Control, right: Control, rail: Control = null,
		veil: CanvasItem = null, figure: CanvasItem = null) -> void:
	# 窗口缩放和重排时以静止位置重新量到屏幕边缘的距离，保留当前进度。
	if _left==left:
		_place(1.)
	_host = host
	_veil = veil
	_figure = figure
	_left = left
	_right = right
	_rail = rail
	_left_at = left.position.x
	_right_at = right.position.x
	_rail_at = rail.position.x if rail else 0.
	var a := left.get_global_transform_with_canvas()
	var b := right.get_global_transform_with_canvas()
	_left_span = left.size.x + a.origin.x / maxf(.001,a.x.x)
	_right_span = (host.get_viewport_rect().size.x-b.origin.x) / maxf(.001,b.x.x)
	_sample(amount)


func _place(t: float) -> void:
	_left.position.x = _left_at - (1.-t)*_left_span
	_right.position.x = _right_at + (1.-t)*_right_span
	if _rail:
		_rail.position.x = _rail_at + (1.-t)*_right_span


func _sample(t: float) -> void:
	amount = t
	_place(t)
	if _veil:
		# 先压暗街景，再显出试装模型。退场顺序反过来，避免一前一后出现两个人。
		_veil.self_modulate.a = smoothstep(0.,.31,t)
		_host.modulate.a = smoothstep(.035,.68,t)
		if _figure:
			_figure.modulate.a = smoothstep(.32,.82,t)
	else:
		_host.modulate.a = t


func _arrive(u: float) -> void:
	# 起止两端速度为零，前半程走完大部分路程，末段平稳落位。
	_sample(smoothstep(0.,1.,u*(2.-u)))


func open() -> void:
	reset()
	if Ink.reduced_motion:
		return
	_sample(0.)
	_tween = _host.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tween.tween_method(_arrive,0.,1.,ENTER)


func dismiss(done: Callable) -> void:
	if closing:
		return
	if Ink.reduced_motion or is_zero_approx(amount):
		done.call()
		return
	if moving():
		_tween.kill()
	closing = true
	_then = done
	_tween = _host.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tween.tween_method(_sample,amount,0.,maxf(.066,LEAVE*sqrt(amount))).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_callback(_finish)


func moving() -> bool:
	return _tween!=null and _tween.is_valid() and _tween.is_running()


func _finish() -> void:
	var done := _then
	_then = Callable()
	_tween = null
	closing = false
	if done.is_valid():
		done.call()


func reset() -> void:
	# 强制切场、失去车辆、死亡时丢弃旧回调，下一次打开不会继承半透明。
	if moving():
		_tween.kill()
	_tween = null
	_then = Callable()
	closing = false
	if is_instance_valid(_host) and is_instance_valid(_left):
		_sample(1.)
