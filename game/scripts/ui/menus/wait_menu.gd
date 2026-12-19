extends Control
## 原地等待（上古卷轴式滑杆）：按 T 打开，天 + 小时两根滑杆，确认后跳到未来。
## 打开时天默认 0；0 天 + 12 小时 = 12 小时之后。
## 只是"跳到未来"，不改位置；由 main 负责推进世界时间与更新日月。

signal wait_requested(hours: int)
signal closed

const MAX_DAYS := 7
const MAX_HOURS := 23

var _dim: ColorRect
var _panel: PanelContainer
var _info: Label
var _value_label: Label
var _target_label: Label
var _days_slider: HSlider
var _hours_slider: HSlider
var _days_label: Label
var _hours_label: Label
var _activity: OptionButton
var _ok: Button
var _base_min := 0.0


func _ready() -> void:
	_build()


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	_dim = ColorRect.new()
	_dim.color = Color(0.02, 0.015, 0.01, 0.62)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(460, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.085, 0.065, 0.985)
	sb.border_color = Color(0.50, 0.40, 0.24)
	sb.set_border_width_all(2)
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 18
	sb.content_margin_bottom = 18
	_panel.add_theme_stylebox_override("panel", sb)
	center.add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_panel.add_child(v)

	var t := Label.new()
	t.text = "等　待"
	t.add_theme_font_size_override("font_size", 30)
	t.add_theme_color_override("font_color", Color(0.95, 0.87, 0.66))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)

	_info = Label.new()
	_info.add_theme_font_size_override("font_size", 15)
	_info.add_theme_color_override("font_color", Color(0.72, 0.66, 0.52))
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_info)

	var line := ColorRect.new()
	line.color = Color(0.50, 0.40, 0.24, 0.85)
	line.custom_minimum_size = Vector2(0, 2)
	v.add_child(line)

	# 天数行
	var drow := HBoxContainer.new()
	drow.add_theme_constant_override("separation", 12)
	v.add_child(drow)
	var dl := Label.new()
	dl.text = "天数"
	dl.add_theme_font_size_override("font_size", 16)
	dl.add_theme_color_override("font_color", Color(0.80, 0.73, 0.56))
	dl.custom_minimum_size = Vector2(56, 0)
	drow.add_child(dl)
	_days_slider = HSlider.new()
	_days_slider.min_value = 0
	_days_slider.max_value = MAX_DAYS
	_days_slider.step = 1
	_days_slider.value = 0
	_days_slider.custom_minimum_size = Vector2(300, 32)
	_days_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_days_slider.value_changed.connect(func(_v): _refresh())
	drow.add_child(_days_slider)
	_days_label = Label.new()
	_days_label.add_theme_font_size_override("font_size", 16)
	_days_label.add_theme_color_override("font_color", Color(0.93, 0.85, 0.64))
	_days_label.custom_minimum_size = Vector2(56, 0)
	_days_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	drow.add_child(_days_label)

	# 小时行
	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 12)
	v.add_child(hrow)
	var hl := Label.new()
	hl.text = "小时"
	hl.add_theme_font_size_override("font_size", 16)
	hl.add_theme_color_override("font_color", Color(0.80, 0.73, 0.56))
	hl.custom_minimum_size = Vector2(56, 0)
	hrow.add_child(hl)
	_hours_slider = HSlider.new()
	_hours_slider.min_value = 0
	_hours_slider.max_value = MAX_HOURS
	_hours_slider.step = 1
	_hours_slider.value = 3
	_hours_slider.custom_minimum_size = Vector2(300, 32)
	_hours_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hours_slider.value_changed.connect(func(_v): _refresh())
	hrow.add_child(_hours_slider)
	_hours_label = Label.new()
	_hours_label.add_theme_font_size_override("font_size", 16)
	_hours_label.add_theme_color_override("font_color", Color(0.93, 0.85, 0.64))
	_hours_label.custom_minimum_size = Vector2(56, 0)
	_hours_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hrow.add_child(_hours_label)

	_value_label = Label.new()
	_value_label.add_theme_font_size_override("font_size", 20)
	_value_label.add_theme_color_override("font_color", Color(0.93, 0.85, 0.64))
	_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_value_label)

	_target_label = Label.new()
	_target_label.add_theme_font_size_override("font_size", 16)
	_target_label.add_theme_color_override("font_color", Color(0.70, 0.78, 0.88))
	_target_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_target_label)
	_activity = OptionButton.new()
	_activity.name = "Activity"
	_activity.custom_minimum_size = Vector2(0, 37)
	for label in ["休整　按正常速度恢复", "养伤　额外恢复一半", "操练　带队练统御和力量", "读书　研习增长智力", "烹饪　用现有食材练厨艺"]:
		_activity.add_item(label)
	v.add_child(_activity)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)

	_ok = Button.new()
	_ok.text = "确　认"
	_ok.custom_minimum_size = Vector2(0, 44)
	_ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ok.add_theme_font_size_override("font_size", 19)
	_style(_ok)
	_ok.pressed.connect(_confirm)
	row.add_child(_ok)

	var cancel := Button.new()
	cancel.text = "取　消"
	cancel.custom_minimum_size = Vector2(0, 44)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.add_theme_font_size_override("font_size", 19)
	_style(cancel)
	cancel.pressed.connect(func() -> void:
		visible = false
		closed.emit())
	row.add_child(cancel)

	var hint := Label.new()
	hint.text = "← → 调当前滑杆　·　T 取消　·　附近有敌人时不能等"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.55, 0.50, 0.40))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(hint)


func _style(b: Button) -> void:
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.20, 0.16, 0.11, 0.96)
	n.border_color = Color(0.46, 0.37, 0.22)
	n.set_border_width_all(1)
	b.add_theme_stylebox_override("normal", n)
	var hov := n.duplicate() as StyleBoxFlat
	hov.bg_color = Color(0.42, 0.24, 0.15, 0.98)
	hov.border_color = Color(0.72, 0.58, 0.32)
	b.add_theme_stylebox_override("hover", hov)
	b.add_theme_stylebox_override("pressed", hov)
	b.add_theme_color_override("font_color", Color(0.92, 0.86, 0.70))


## now_min：当前游戏内分钟（连续）；打开时天数归 0、小时回 3。
func activity() -> String:
	return ["休整", "养伤", "操练", "读书", "烹饪"][_activity.selected]


func set_options(has_army: bool, has_food: bool, hurt: bool) -> void:
	_activity.select(0)
	_activity.set_item_disabled(1, not hurt)
	_activity.set_item_disabled(2, not has_army)
	_activity.set_item_disabled(4, not has_food)


func open(now_min: float, info: String) -> void:
	_base_min = now_min
	_info.text = info
	_days_slider.value = 0
	_hours_slider.value = 3
	_refresh()
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_hours_slider.grab_focus()


func _total_hours() -> int:
	return int(round(_days_slider.value)) * 24 + int(round(_hours_slider.value))


func _refresh() -> void:
	var d := int(round(_days_slider.value))
	var h := int(round(_hours_slider.value))
	var total := _total_hours()
	_days_label.text = "%d 天" % d
	_hours_label.text = "%d 小时" % h
	if total <= 0:
		_value_label.text = "等待 0 小时"
		_target_label.text = "→ 不会推进时间"
	else:
		_value_label.text = ("等待 %d 天 %d 小时" % [d, h]) if d > 0 else ("等待 %d 小时" % h)
		_target_label.text = "→ " + _fmt_time(_base_min + float(total) * 60.0)
	_ok.disabled = total <= 0


func _confirm() -> void:
	var total := _total_hours()
	if total <= 0:
		return
	visible = false
	wait_requested.emit(total)


## 把"游戏内连续分钟"格式化成「N 天后 HH:MM」。
func _fmt_time(total_min: float) -> String:
	var m0 := maxf(_base_min, 0.0)
	var day0 := int(floor(m0 / 1440.0))
	var day1 := int(floor(maxf(total_min, 0.0) / 1440.0))
	var hour := int(fmod(maxf(total_min, 0.0), 1440.0) / 60.0)
	var minute := int(fmod(maxf(total_min, 0.0), 60.0))
	var day_txt := "今天"
	if day1 == day0 + 1:
		day_txt = "次日"
	elif day1 > day0 + 1:
		day_txt = "%d 天后" % (day1 - day0)
	return "%s %02d:%02d" % [day_txt, hour, minute]


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed \
			and not (event as InputEventKey).echo \
			and (event as InputEventKey).keycode in [KEY_T, KEY_ESCAPE]:
		visible = false
		closed.emit()
		get_viewport().set_input_as_handled()
