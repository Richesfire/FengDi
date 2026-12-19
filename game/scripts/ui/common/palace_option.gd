extends Control
## 一行选项同时支持鼠标、拖动和键盘，不占用数字键。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
signal adjusted(value: Variant)
signal inspected
var caption := ""
var value: Variant
var choices: Array = []
var labels: Array = []
var unit := ""
var minimum := 0.0
var maximum := 1.0
var step := .05
var k := 1.0
var active := false
var _drag := false
var _mix := 0.0
var _movement: Tween
var _marker := 0.0
var _step_anim: Tween


func setup(spec: Dictionary, current: Variant) -> void:
	caption = spec.label
	value = current
	name = String(spec.key).to_pascal_case()
	choices = spec.get("choices", [])
	labels = spec.get("labels", [])
	unit = spec.get("unit", "")
	minimum = spec.get("min", 0.0)
	maximum = spec.get("max", 1.0)
	step = spec.get("step", .05)
	if not choices.is_empty() and not choices.has(value):
		value = choices[0]
	focus_mode = FOCUS_ALL
	mouse_filter = MOUSE_FILTER_STOP
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	mouse_entered.connect(func(): inspected.emit())
	focus_entered.connect(func(): inspected.emit())
	focus_exited.connect(func(): _drag = false)
	visibility_changed.connect(func(): _drag = false)
	_marker = _fraction()


func illuminate(on: bool) -> void:
	if active == on:
		return
	active = on
	if _movement:
		_movement.kill()
	if Ink.reduced_motion:
		_tint(float(on))
		return
	_movement = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_movement.tween_method(_tint, _mix, float(on), .115)


func _tint(arg: float) -> void:
	_mix = arg
	queue_redraw()


func _fraction() -> float:
	if not choices.is_empty():
		return float(maxi(choices.find(value), 0)) / float(maxi(choices.size()-1,1))
	return clampf((float(value) - minimum) / (maximum - minimum), 0, 1)


func _display() -> String:
	if not choices.is_empty():
		return str(labels[maxi(choices.find(value), 0)])
	match unit:
		"%": return "%d%%" % roundi(float(value)*100)
		"°": return "%d°" % roundi(float(value))
		_: return "%.2f" % float(value)


func _bar() -> Vector2:
	return Vector2(size.x * .424, size.x - maxf(77, 119*k))


func _point(x: float) -> void:
	var bar := _bar()
	var pct := clampf((x - bar.x) / maxf(1.0, bar.y - bar.x), 0, 1)
	_set_value(clampf(snappedf(lerpf(minimum, maximum, pct), step),minimum,maximum), true)


func alter(dir: int) -> void:
	if choices.is_empty():
		_set_value(clampf(snappedf(float(value)+dir*step, step), minimum, maximum))
	else:
		_set_value(choices[posmod(choices.find(value) + dir, choices.size())])


func _set_value(next: Variant, instant := false) -> void:
	if value == next:
		return
	value = next
	if _step_anim:
		_step_anim.kill()
	if not instant and not Ink.reduced_motion:
		_step_anim = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_step_anim.tween_method(_move, _marker, _fraction(), .105).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	else:
		_move(_fraction())
	adjusted.emit(value)
	queue_redraw()


func _move(t: float) -> void:
	_marker = t
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if _drag and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_point(event.position.x)
			accept_event()
		elif not active and event.relative.length_squared() > 0.1:
			inspected.emit()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_drag = false
		if event.pressed:
			grab_focus()
			inspected.emit()
			var bar := _bar()
			if not choices.is_empty():
				alter(-1 if event.position.x >= size.x*.49 and event.position.x < size.x*.713 else 1)
			elif event.position.x >= bar.x-8*k and event.position.x <= bar.y+8*k:
				_drag = true
				_point(event.position.x)
			elif event.position.x >= size.x-35*k:
				alter(1)
			elif event.position.x > size.x*.32 and event.position.x < bar.x:
				alter(-1)
		accept_event()
		return
	if event.is_action_pressed("ui_left", true):
		alter(-1)
		accept_event()
	elif event.is_action_pressed("ui_right", true) or (not choices.is_empty() and event.is_action_pressed("ui_accept")):
		alter(1)
		accept_event()


func _draw() -> void:
	if size.x <= 0 or size.y <= 0:
		return
	var y := size.y*.5
	var w := size.x
	var pad := 24*k
	var fg := Ink.TEXT.lerp(Ink.PAPER,_mix)
	var gold := Ink.MUTED.lerp(Ink.GOLD,_mix)
	var px := maxf(14,21*k)
	if _mix > 0.0:
		Ink.wash(self, Rect2(0,2,w,size.y-4), Color("d7a558",.125*_mix), .24)
		draw_line(Vector2(0,y-10*k),Vector2(0,y+10*k),Color(Ink.GOLD,_mix),maxf(1,2*k),true)
		Ink.diamond(self,Vector2(7*k,y),3*k,Color(Ink.GOLD,_mix))
	Ink.text(self, caption, Vector2(pad+5*_mix*k,y), px, fg)
	draw_line(Vector2(0,size.y-1),Vector2(w,size.y-1),Color(Ink.BRASS,.24+.18*_mix),1,true)
	var rail := _bar()
	var sliders := choices.is_empty()
	var dx := Vector2(-6.2*k,0)
	var dy := Vector2(0,7*k)
	var left := Vector2(rail.x-22*k if sliders else w*.583,y)
	var right := Vector2(w-pad*.75,y)
	for dir: int in [-1,1]:
		var pos := left if dir<0 else right
		var tip := pos-dx*dir
		var disabled := sliders and ((_marker<=.0001 and dir<0) or (_marker>=.9999 and dir>0))
		draw_polyline(PackedVector2Array([pos-dy,tip,pos+dy]),Color(gold,.28 if disabled else .93),maxf(1.2,1.7*k),true)
	if not sliders:
		Ink.text(self,_display(),Vector2(left.x+9*k,y),px,gold,"body",HORIZONTAL_ALIGNMENT_CENTER,right.x-left.x-18*k)
		return
	var spot := lerpf(rail.x,rail.y,_marker)
	draw_line(Vector2(rail.x,y), Vector2(rail.y,y),Color("615849"),maxf(1,2.4*k),true)
	draw_line(Vector2(rail.x,y), Vector2(spot,y),gold,maxf(1,2.45*k),true)
	for t in [0.,.25,.5,.75,1.]:
		var x:=lerpf(rail.x,rail.y,t)
		draw_line(Vector2(x,y-3*k),Vector2(x,y+3*k),Color(Ink.BRASS,.77),1,true)
	Ink.diamond(self,Vector2(spot,y),7*k,Ink.DARK)
	Ink.diamond(self,Vector2(spot,y),6*k,gold,true)
	Ink.diamond(self,Vector2(spot,y),3*k,gold)
	Ink.text(self,_display(),Vector2(rail.y+6*k,y),maxf(13,19*k),fg,"body",HORIZONTAL_ALIGNMENT_CENTER,right.x-rail.y-10*k)
