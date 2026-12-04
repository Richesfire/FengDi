extends Control
## 游戏内暂停菜单：ESC 打开，屏幕正中；含 继续 / 设置 / 返回主菜单 / 退出
## process_mode = ALWAYS：get_tree().paused = true 时仍能响应。

signal resume_requested
signal settings_requested
signal menu_requested
signal quit_requested

var _panel: PanelContainer


func _ready() -> void:
	_build()


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	# 全屏遮罩
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.015, 0.01, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	# 居中容器 → 面板永远在屏幕正中
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(360, 0)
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
	t.text = "暂　停"
	t.add_theme_font_size_override("font_size", 30)
	t.add_theme_color_override("font_color", Color(0.95, 0.87, 0.66))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)

	var line := ColorRect.new()
	line.color = Color(0.50, 0.40, 0.24, 0.85)
	line.custom_minimum_size = Vector2(0, 2)
	v.add_child(line)

	for item in [["继 续 游 戏", resume_requested], ["设　　置", settings_requested],
			["返回主菜单", menu_requested], ["退 出 游 戏", quit_requested]]:
		var b := Button.new()
		b.text = item[0]
		b.custom_minimum_size = Vector2(0, 48)
		b.add_theme_font_size_override("font_size", 20)
		_style(b)
		var sig: Signal = item[1]
		b.pressed.connect(func() -> void: sig.emit())
		v.add_child(b)

	var hint := Label.new()
	hint.text = "ESC 返回游戏"
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.58, 0.53, 0.44))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(hint)


func _style(b: Button) -> void:
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.20, 0.16, 0.11, 0.96)
	n.border_color = Color(0.46, 0.37, 0.22)
	n.set_border_width_all(1)
	n.set_corner_radius_all(2)
	b.add_theme_stylebox_override("normal", n)
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = Color(0.42, 0.24, 0.15, 0.98)
	h.border_color = Color(0.72, 0.58, 0.32)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	b.add_theme_color_override("font_color", Color(0.92, 0.86, 0.70))


func open() -> void:
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close() -> void:
	visible = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and (event as InputEventKey).pressed \
			and not (event as InputEventKey).echo \
			and (event as InputEventKey).keycode == KEY_ESCAPE:
		resume_requested.emit()
		get_viewport().set_input_as_handled()
