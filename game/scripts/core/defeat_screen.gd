extends CanvasLayer
## 战败只暂停本次单机世界。复用原主角与场景，不重载存档。
signal wake_requested
var _date: Label
var _wake: Button


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.025, 0.017, 0.012, 0.74)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.add_child(center)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	center.add_child(column)
	_date = _line(column, "", 16, Color("d0b989"))
	_line(column, "战　败", 46, Color("f7e7bd"))
	var divider := ColorRect.new()
	divider.custom_minimum_size = Vector2(280, 1)
	divider.color = Color("aa844a")
	column.add_child(divider)
	_line(column, "你在战斗中失去了意识。", 18, Color("efdfc5"))
	var wrap := CenterContainer.new()
	column.add_child(wrap)
	_wake = Button.new()
	_wake.name = "Wake"
	_wake.custom_minimum_size = Vector2(196, 48)
	_wake.text = "苏　醒"
	_wake.add_theme_font_size_override("font_size", 20)
	_wake.add_theme_color_override("font_color", Color("ffe8b5"))
	_wake.add_theme_color_override("font_focus_color", Color("ffe8b5"))
	for key in ["normal", "hover", "pressed", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("392a19") if key == "normal" else Color("60472c")
		style.border_color = Color("c6a569")
		style.set_border_width_all(1)
		style.draw_center = key != "focus"
		_wake.add_theme_stylebox_override(key, style)
	_wake.pressed.connect(func(): wake_requested.emit())
	wrap.add_child(_wake)
	_line(column, "按回车键或点击苏醒", 14, Color("cebea6"))


func _line(parent: Control, text: String, size: int, tint: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label


func open(date: String) -> void:
	if visible:
		return
	_date.text = date
	visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_wake.grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		get_viewport().set_input_as_handled()
		wake_requested.emit()
