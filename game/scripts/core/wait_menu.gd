extends Control
## 原地等待（上古卷轴式）：按 T 打开，选 1/3/6/12 小时。
## 只是"跳到未来"，不改位置；由 main 负责推进世界时间与更新日月。

signal wait_requested(hours: int)
signal closed

var _dim: ColorRect
var _panel: PanelContainer
var _info: Label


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
	add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(340, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.085, 0.065, 0.985)
	sb.border_color = Color(0.50, 0.40, 0.24)
	sb.set_border_width_all(2)
	_panel.add_theme_stylebox_override("panel", sb)
	center.add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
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

	for h in [1, 3, 6, 12]:
		var b := Button.new()
		b.text = "等 %d 小时" % h
		b.custom_minimum_size = Vector2(0, 46)
		b.add_theme_font_size_override("font_size", 19)
		_style(b)
		var hh: int = h
		b.pressed.connect(func() -> void:
			wait_requested.emit(hh)
			visible = false)
		v.add_child(b)

	var cancel := Button.new()
	cancel.text = "取　消"
	cancel.custom_minimum_size = Vector2(0, 42)
	cancel.add_theme_font_size_override("font_size", 17)
	_style(cancel)
	cancel.pressed.connect(func() -> void:
		visible = false
		closed.emit())
	v.add_child(cancel)

	var hint := Label.new()
	hint.text = "T 取消　·　附近有敌人时不能等"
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


func open(info: String) -> void:
	_info.text = info
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed \
			and not (event as InputEventKey).echo \
			and (event as InputEventKey).keycode == KEY_T:
		visible = false
		closed.emit()
		get_viewport().set_input_as_handled()
