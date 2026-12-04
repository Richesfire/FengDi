extends Control
## 游戏内暂停菜单：ESC 打开，含 继续 / 设置 / 返回主菜单 / 退出
## process_mode = ALWAYS：即使 get_tree().paused = true 也能响应输入。

signal resume_requested
signal settings_requested
signal menu_requested
signal quit_requested


func _ready() -> void:
	_build()


func _build() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.02, 0.02, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(340, 0)
	add_child(panel)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.09, 0.07, 0.97)
	sb.border_color = Color(0.45, 0.36, 0.22)
	sb.set_border_width_all(2)
	panel.add_theme_stylebox_override("panel", sb)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.set("theme_override_constants/margin_left", 26)
	panel.add_child(v)

	var t := Label.new()
	t.text = "暂　停"
	t.add_theme_font_size_override("font_size", 28)
	t.add_theme_color_override("font_color", Color(0.92, 0.84, 0.64))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	v.add_child(gap)

	for item in [["继 续 游 戏", resume_requested], ["设　　置", settings_requested],
			["返回主菜单", menu_requested], ["退 出 游 戏", quit_requested]]:
		var b := Button.new()
		b.text = item[0]
		b.custom_minimum_size = Vector2(0, 46)
		b.add_theme_font_size_override("font_size", 19)
		_style(b)
		var sig: Signal = item[1]
		b.pressed.connect(func() -> void: sig.emit())
		v.add_child(b)

	var hint := Label.new()
	hint.text = "ESC 返回游戏"
	hint.add_theme_font_size_override("font_size", 13)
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
