extends Control
const Keys := preload("res://scripts/input/bindings.gd")
## 原地等待只预览时间与活动。由主场景在收到一次确认后结算。
signal wait_requested(hours: int)
signal closed

const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Field := preload("res://scripts/ui/common/field_ink.gd")
const Calendar := preload("res://scripts/ui/common/world_calendar.gd")
const MAX_DAYS := 7
const MAX_HOURS := 23
const ACTIVITIES := ["休整", "养伤", "操练", "读书", "烹饪"]
const NOTES := ["按正常速度恢复生命", "生命恢复加快一半，随军伤兵恢复加倍", "未受伤的士兵积累历练，同时锻炼统御与力量", "研读典籍，增长智力", "使用现有食材练习厨艺"]
const LOCKED := ["", "未受伤", "尚无部队", "", "没有食材"]
var _panel: Control
var _dial: Control
var _info: Label
var _value_label: Label
var _target_label: Label
var _days_slider: HSlider
var _hours_slider: HSlider
var _days_label: Label
var _hours_label: Label
var _activity: OptionButton
var _modes: Array[Button] = []
var _description: Label
var _ok: Button
var _back_hint: Label
var _base_min := 0.0
var _last_mode := -1
var _target := 0.0


func _ready() -> void:
	Ink.fill(self)
	mouse_filter = MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	z_index = 50
	hide()
	_panel = Control.new()
	add_child(_panel)
	_panel.size = Vector2(984,558)
	_panel.draw.connect(_ornament)
	_dial = Control.new()
	_dial.mouse_filter = MOUSE_FILTER_IGNORE
	_panel.add_child(_dial)
	Ink.at(_dial,18,103,384,384)
	_dial.draw.connect(_draw_dial)
	var title := Ink.label(_panel,"原地等待",43,Ink.PAPER,"script")
	Ink.at(title,70,9,320,64)
	_info = Ink.label(_panel,"",18,Ink.TEXT,"serif",HORIZONTAL_ALIGNMENT_RIGHT)
	Ink.at(_info,405,16,547,52)
	_value_label = Ink.label(_panel,"",27,Ink.PAPER,"script",HORIZONTAL_ALIGNMENT_CENTER)
	Ink.at(_value_label,14,311,392,47)
	_target_label = Ink.label(_panel,"",17,Ink.GOLD,"serif",HORIZONTAL_ALIGNMENT_CENTER)
	Ink.at(_target_label,0,480,420,38)
	for i in 2:
		var y := 116.0 + i*80
		var name_label := Ink.label(_panel,"天数" if i == 0 else "小时",22,Ink.TEXT,"script")
		Ink.at(name_label,468,y,68,46)
		var value := Ink.label(_panel,"",20,Ink.GOLD,"serif",HORIZONTAL_ALIGNMENT_RIGHT)
		Ink.at(value,854,y,92,46)
		var bar := _slider(MAX_DAYS if i == 0 else MAX_HOURS)
		Ink.at(bar,542,y+4,310,38)
		if i == 0:
			_days_slider = bar
			_days_label = value
		else:
			_hours_slider = bar
			_hours_label = value
	# 信息页仍可通过 Activity 预选养伤。五个可见按钮与它共用同一个选中值。
	_activity = OptionButton.new()
	_activity.name = "Activity"
	_activity.hide()
	_panel.add_child(_activity)
	for i in ACTIVITIES.size():
		_activity.add_item(ACTIVITIES[i])
		var mode := Ink.button(_panel,ACTIVITIES[i],23,"script")
		mode.name = "Mode%d" % i
		Ink.at(mode,457+i*101,296,92,50)
		mode.pressed.connect(_choose.bind(i))
		mode.mouse_entered.connect(_explain.bind(i))
		mode.mouse_exited.connect(_explain.bind(-1))
		mode.draw.connect(_mode_mark.bind(i))
		_modes.append(mode)
	_description = Ink.label(_panel,"",16,Ink.MUTED)
	Ink.at(_description,468,353,480,36)
	var cancel := Field.action(_panel,"取　消",false)
	Ink.at(cancel,468,414,178,52)
	cancel.pressed.connect(_cancel)
	_ok = Field.action(_panel,"开始等待")
	Ink.at(_ok,663,414,282,52)
	_ok.pressed.connect(_confirm)
	_back_hint = Ink.label(_panel,"",15,Ink.MUTED,"body",HORIZONTAL_ALIGNMENT_CENTER)
	Ink.at(_back_hint,459,490,495,30)
	resized.connect(_layout)
	visibility_changed.connect(_visibility)
	_layout()
	_visibility()


func _slider(limit: int) -> HSlider:
	var bar := HSlider.new()
	bar.max_value = limit
	bar.step = 1
	bar.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_panel.add_child(bar)
	for slot in ["slider","grabber_area","grabber_area_highlight","focus"]:
		bar.add_theme_stylebox_override(slot,StyleBoxEmpty.new())
	var blank := ImageTexture.create_from_image(Image.create(14,14,false,Image.FORMAT_RGBA8))
	for slot in ["grabber","grabber_highlight","grabber_disabled"]:
		bar.add_theme_icon_override(slot,blank)
	bar.draw.connect(_track.bind(bar))
	bar.value_changed.connect(func(_value: float): _refresh())
	bar.focus_entered.connect(bar.queue_redraw)
	bar.focus_exited.connect(bar.queue_redraw)
	return bar


func _track(bar: HSlider) -> void:
	var a := Vector2(7,bar.size.y*.5)
	var span := bar.size.x-14
	var point := a + Vector2(span*bar.ratio,0)
	bar.draw_line(a,a+Vector2(span,0),Color("756c55"),1.5,true)
	bar.draw_line(a,point,Ink.GOLD,2.0,true)
	for n in int(bar.max_value)+1:
		var pos := a + Vector2(span*n/bar.max_value,0)
		var h := 4.0 if bar.max_value<10 or n%3==0 else 2.0
		bar.draw_line(pos-Vector2(0,h),pos+Vector2(0,h),Ink.BRASS,1.0)
	Ink.diamond(bar,point,9,Field.NIGHT)
	Ink.diamond(bar,point,9,Ink.GOLD,true)
	Ink.diamond(bar,point,5,Ink.PAPER if bar.has_focus() else Ink.GOLD)
	if bar.has_focus():
		Ink.diamond(bar,point,13,Color(Ink.GOLD,.56),true)


func _layout() -> void:
	Ink.cancel(_panel)
	var k := minf(size.x/1070.0,size.y/630.0)
	_panel.scale = Vector2.ONE*k
	_panel.position = ((size-_panel.size*k)*.5).round()
	queue_redraw()


func _visibility() -> void:
	set_process(visible)
	if not visible:
		Ink.cancel(_panel)


func _process(_delta: float) -> void:
	if _last_mode != _activity.selected:
		_sync_activity()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("090e10a6"))
	var mid := size.y*.5
	var half := _panel.scale.y * 295
	Field.fade(self,Rect2(0,mid-half-64,size.x,64),Color("10171500"),Color("101715fc"),true)
	draw_rect(Rect2(0,mid-half,size.x,2*half),Color("101715fc"))
	Field.fade(self,Rect2(0,mid+half,size.x,64),Color("101715fc"),Color("10171500"),true)
	for y in [mid-half,mid+half]:
		draw_line(Vector2(0,y),Vector2(size.x,y),Color("ae966567"),1)


func _ornament() -> void:
	Field.seal(_panel,Vector2(23,18),"行止",1)
	Ink.rule(_panel,Vector2(24,87),Vector2(951,87))
	Ink.rule(_panel,Vector2(427,122),Vector2(427,506),.62)
	Ink.rule(_panel,Vector2(469,270),Vector2(945,270),.62,false)


func _draw_dial() -> void:
	var c := Vector2(192,192)
	var north := -PI*.5
	var start := north + fposmod(_base_min,1440.0)/1440.0*TAU
	var finish := north + fposmod(_target,1440.0)/1440.0*TAU
	_dial.draw_circle(c,165,Color("111d1c"))
	_dial.draw_arc(c,166,0,TAU,128,Color("ba9d7088"),1.3,true)
	_dial.draw_arc(c,158,0,TAU,128,Color("665941"),1,true)
	_dial.draw_arc(c,113,0,TAU,128,Color("726343"),1,true)
	_dial.draw_arc(c,119,0,PI,64,Color("c09756"),2,true)
	_dial.draw_arc(c,119,PI,TAU,64,Field.JADE,2,true)
	for i in 96:
		var f := Vector2.from_angle(north+TAU*i/96.0)
		_dial.draw_line(c+f*151,c+f*(144 if i%4==0 else 148),Ink.BRASS if i%4==0 else Color("605845"),1.2,true)
	for i in 12:
		var p := c + Vector2.from_angle(north+TAU*i/12.0)*133
		Ink.text(_dial,Calendar.SHICHEN[i],p-Vector2(16,0),19,Ink.TEXT,"script",HORIZONTAL_ALIGNMENT_CENTER,32)
	var span := mini(_total_hours(),24)/24.0*TAU
	if span>0:
		_dial.draw_arc(c,160,start,start+span,108,Ink.GOLD,3,true)
	Ink.diamond(_dial,c+Vector2.from_angle(start)*160,6,Field.JADE)
	var tip := c+Vector2.from_angle(finish)*160
	Ink.diamond(_dial,tip,10,Field.NIGHT)
	Ink.diamond(_dial,tip,9,Ink.GOLD,true)
	Ink.diamond(_dial,tip,4.5,Ink.PAPER)
	Ink.text(_dial,"结束时刻",c+Vector2(-96,-57),17,Ink.MUTED,"serif",HORIZONTAL_ALIGNMENT_CENTER,192)
	var minute := floori(fposmod(_target,1440.0))
	Ink.text(_dial,"%02d:%02d" % [minute/60,minute%60],c-Vector2(99,10),48,Ink.PAPER,"serif",HORIZONTAL_ALIGNMENT_CENTER,198)
	Field.divider(_dial,c+Vector2(0,19),72,1)


func _mode_mark(i: int) -> void:
	if i == _activity.selected:
		var b := _modes[i]
		Ink.rule(b,Vector2(9,45),Vector2(b.size.x-9,45),.96)
	elif _modes[i].has_focus():
		Ink.diamond(_modes[i],Vector2(46,44),3,Ink.GOLD)


func _choose(i: int) -> void:
	if not _activity.is_item_disabled(i):
		_activity.select(i)
		_sync_activity()


func _explain(i: int) -> void:
	if i >= 0 and _activity.is_item_disabled(i):
		_description.text = ACTIVITIES[i]+"　·　"+LOCKED[i]
	else:
		_description.text = NOTES[_activity.selected]


func _sync_activity() -> void:
	_last_mode = _activity.selected
	for i in _modes.size():
		var b := _modes[i]
		b.disabled = _activity.is_item_disabled(i)
		b.tooltip_text = LOCKED[i] if b.disabled else ""
		b.add_theme_color_override("font_color",Ink.GOLD if i==_last_mode else Ink.TEXT)
		b.queue_redraw()
	_explain(-1)


func activity() -> String:
	return ACTIVITIES[_activity.selected]


func set_options(has_army: bool, has_food: bool, hurt: bool) -> void:
	_activity.select(0)
	_activity.set_item_disabled(1, not hurt)
	_activity.set_item_disabled(2, not has_army)
	_activity.set_item_disabled(4, not has_food)
	_sync_activity()


func open(now_min: float, info: String) -> void:
	_back_hint.text = "← →  调整时间　　　　%s / Esc  返回"%Keys.caption("wait")
	_base_min = now_min
	_info.text = info
	_days_slider.value = 0
	_hours_slider.value = 3
	_refresh()
	_sync_activity()
	# 城务签与本页同层，暂停后城务控制器不会再更新可见性。
	move_to_front()
	show()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_hours_slider.grab_focus()
	Ink.show_in(_panel,Vector2.ZERO,.19)


func _total_hours() -> int:
	return roundi(_days_slider.value)*24+roundi(_hours_slider.value)


func _refresh() -> void:
	var total := _total_hours()
	_target = _base_min + total*60.0
	_days_label.text = "%d 天" % roundi(_days_slider.value)
	_hours_label.text = "%d 小时" % roundi(_hours_slider.value)
	Field.size_text(_value_label,27 if total < 24 else 23)
	_value_label.text = "等待 %d 小时" % total
	if total >= 24:
		_value_label.text = "等待 %d 天" % (total/24)
		if total%24 != 0:
			_value_label.text += " %d 小时" % (total%24)
	_target_label.text = Calendar.clock_text(_target) if total>0 else "请选择等待时长"
	_ok.disabled = total <= 0
	_dial.queue_redraw()


func _confirm() -> void:
	if not visible or _total_hours() <= 0 or _activity.is_item_disabled(_activity.selected):
		return
	hide()
	wait_requested.emit(_total_hours())


func _cancel() -> void:
	if visible:
		hide()
		closed.emit()


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	if Keys.code(event) in [KEY_T, KEY_ESCAPE]:
		_cancel()
		get_viewport().set_input_as_handled()
	elif event.keycode in [KEY_ENTER, KEY_KP_ENTER] and (_hours_slider.has_focus() or _days_slider.has_focus()):
		_confirm()
		get_viewport().set_input_as_handled()
