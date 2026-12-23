extends CanvasLayer
const Keys := preload("res://scripts/input/bindings.gd")
## 街头对话与首次出身选择。暂停、鼠标捕获和最终交易均由主世界负责。
signal hire_requested(selected: Array)
signal origin_selected(id: String)
signal cancelled

const Company := preload("res://scripts/ui/town/recruit_company.gd")
var company: Company
const Growth := preload("res://scripts/world/world_growth.gd")
const GOLD := Color("eac783")
const TEXT := Color("f2e2c4")
const DIM := Color("c6b18d")
const WARNING := Color("efa17c")
const LINE := Color("86663c")
const WIDTH := 760.0
const TIERS := ["", "一阶", "二阶", "三阶", "四阶", "五阶", "六阶"]
var _veil: ColorRect
var _panel: Panel
var _content: Control
var _origin := false
var _options: Array = []
var _chosen := -1
var root_id := "taiwei"
var _root_choices: Array[Button] = []
var _choices: Array[Button] = []
var _back: Button
var _action: Button
var _summary: Label
var _sent := false


func _ready() -> void:
	layer = 70
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_veil = ColorRect.new()
	_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_veil.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_veil)
	_panel = Panel.new()
	var paper := _style(Color("1e1811f9"), Color("ba9459"))
	paper.shadow_size = 12
	paper.shadow_color = Color(0, 0, 0, 0.4)
	_panel.add_theme_stylebox_override("panel", paper)
	_veil.add_child(_panel)
	_panel.draw.connect(_draw_trim)
	_veil.resized.connect(_layout)


func _style(fill: Color, line: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = line
	box.set_border_width_all(1)
	box.set_corner_radius_all(2)
	return box


func _draw_trim() -> void:
	var h := _panel.size.y
	_panel.draw_rect(Rect2(5, 5, WIDTH - 10, h - 10), Color("71542e"), false)
	for x in [10.0, WIDTH - 10.0]:
		for y in [10.0, h - 10.0]:
			var point := Vector2(x, y)
			var end := Vector2(1 if x < 20 else -1, 1 if y < 20 else -1)
			_panel.draw_line(point, point + Vector2(18 * end.x, 0), GOLD)
			_panel.draw_line(point, point + Vector2(0, 18 * end.y), GOLD)
	_panel.draw_line(Vector2(32, 76), Vector2(WIDTH - 32, 76), LINE)
	_panel.draw_rect(Rect2(32, 24, 38, 38), Color("883d2b"))
	_panel.draw_rect(Rect2(35, 27, 32, 32), Color("db9c67"), false)


func _layout() -> void:
	if is_instance_valid(company):
		company.fit()
		return
	var area := _veil.size
	if _panel.size.y <= 0:
		return
	var factor := minf(1.0, minf(area.x / (WIDTH + 28), area.y / (_panel.size.y + 36)))
	_panel.scale = Vector2.ONE * factor
	var room := area - _panel.size * factor
	_panel.position = Vector2(room.x * 0.5, room.y * 0.5 if _origin else room.y - minf(room.y * 0.5, area.y * 0.045)).round()


func _begin(origin: bool, height: float) -> void:
	_origin = origin
	_sent = false
	_choices.clear()
	_chosen = -1
	_options.clear()
	if _content != null:
		_panel.remove_child(_content)
		_content.queue_free()
	_content = Control.new()
	_panel.add_child(_content)
	_panel.size = Vector2(WIDTH, height)
	_content.size = _panel.size
	_veil.color = Color(0.04, 0.03, 0.02, 0.53 if origin else 0.12)
	_label("籍" if origin else "募", 32, 24, 38, 38, 23, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_back = _button("Back", "返 回", Rect2(420, height - 68, 126, 42), false)
	_back.pressed.connect(_cancel)
	visible = true
	_layout()
	_panel.queue_redraw()


func _label(caption: String, x: int, y: int, w: int, h: int, px: int, tint: Color,
		align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = caption
	l.position = Vector2(x, y)
	l.size = Vector2(w, h)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.horizontal_alignment = align
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", tint)
	_content.add_child(l)
	return l


func _button(node_name: String, caption: String, bounds: Rect2, accent: bool) -> Button:
	var b := Button.new()
	b.name = node_name
	b.text = caption
	b.position = bounds.position
	b.size = bounds.size
	b.add_theme_font_size_override("font_size", 17)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_focus_color", GOLD)
	b.add_theme_color_override("font_hover_color", Color("fff0c9"))
	b.add_theme_color_override("font_pressed_color", Color("fff0c9"))
	b.add_theme_color_override("font_disabled_color", Color("978973"))
	b.add_theme_stylebox_override("normal", _style(Color("6c3523") if accent else Color("33271a"), LINE))
	b.add_theme_stylebox_override("hover", _style(Color("79422a") if accent else Color("45341f"), GOLD))
	b.add_theme_stylebox_override("pressed", _style(Color("62401f"), GOLD))
	b.add_theme_stylebox_override("disabled", _style(Color("272018"), Color("59462f")))
	var focus := _style(Color.TRANSPARENT, GOLD)
	focus.draw_center = false
	b.add_theme_stylebox_override("focus", focus)
	_content.add_child(b)
	return b


func open_offer(book, speaker: Node3D, plate: Label3D, rows: Array, town: String) -> void:
	_end_company()
	_origin = false
	_sent = false
	visible = true
	_panel.hide()
	_veil.color = Color.TRANSPARENT
	company = Company.new()
	_veil.add_child(company)
	company.start(book,speaker,plate,rows,town)
	company.chosen.connect(_reply)


func _reply(action: String) -> void:
	if _sent or not visible:
		return
	if action=="hire":
		_sent = true
		hire_requested.emit(company.tickets())
	else:
		_cancel()


func _end_company() -> void:
	if is_instance_valid(company):
		company.finish()
		_veil.remove_child(company)
		company.queue_free()
		company = null
	_panel.show()


func open_origin(options: Array) -> void:
	_end_company()
	var count := mini(options.size(), 3)
	_root_choices.clear()
	var bottom := 137 + count * 68 + 107
	_begin(true, bottom + 90)
	_options = options.duplicate(true)
	_label("你的出身", 88, 21, 368, 44, 24, GOLD)
	_label("初始行装与盘缠", 500, 24, 224, 38, 16, DIM, HORIZONTAL_ALIGNMENT_RIGHT)
	_label("出身决定启程时的行装与盘缠。确认后随本次存档保留。", 34, 83, 696, 37, 16, TEXT)
	for i in count:
		var row: Dictionary = _options[i]
		var y := 129 + 68 * i
		var b := _button("Origin%d" % i, "", Rect2(34, y, 692, 58), false)
		b.toggle_mode = true
		b.pressed.connect(_choose.bind(i))
		_choices.append(b)
		_label(str(row.name), 52, y, 144, 58, 18, GOLD)
		var note := _label(str(row.get("kit", "")), 163, y + 2, 409, 30, 17, TEXT)
		note.tooltip_text = note.text
		_label(str(row.get("desc", "")), 163, y + 30, 409, 24, 14, DIM)
		_label("%d 钱" % int(row.gold), 572, y, 132, 58, 18, GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	_label("根骨　只影响学习速度和专长，四象与技能靠实践增长。", 34, bottom - 108, 695, 30, 15, DIM)
	for i in Growth.ROOTS.size():
		var talent: Dictionary = Growth.ROOTS[i]
		var line := "%s　%s　×%.1f" % [talent.name, talent.focus, talent.speed]
		var b := _button("Root%d" % i, line, Rect2(34 + i * 234, bottom - 69, 224, 46), false)
		b.toggle_mode = true
		b.button_pressed = talent.id == root_id
		b.pressed.connect(_pick_root.bind(i))
		_root_choices.append(b)
	_summary = _label("请选择一项出身", 34, bottom + 22, 370, 42, 16, DIM)
	_action = _button("ConfirmOrigin", "确认出身", Rect2(560, bottom + 22, 166, 42), true)
	_action.disabled = true
	_action.pressed.connect(_submit)
	if not _choices.is_empty():
		_choices[0].grab_focus()
	else:
		_back.grab_focus()


func _pick_root(index: int) -> void:
	root_id = Growth.ROOTS[index].id
	for i in _root_choices.size():
		_root_choices[i].set_pressed_no_signal(i == index)


func _choose(index: int) -> void:
	if _sent or not _origin or index < 0 or index >= _choices.size():
		return
	_chosen = index
	for i in _choices.size():
		_choices[i].set_pressed_no_signal(i == index)
	_action.disabled = false
	var row: Dictionary = _options[index]
	_summary.text = "已选　%s　·　%d 钱" % [row.name, int(row.gold)]
	_action.grab_focus()


func _submit() -> void:
	if not visible or _sent or _action.disabled:
		return
	_sent = true
	origin_selected.emit(str(_options[_chosen].id))


func _cancel() -> void:
	if not visible or _sent:
		return
	_sent = true
	cancelled.emit()


func close() -> void:
	_end_company()
	if visible:
		visible = false
		_sent = true


func _input(event: InputEvent) -> void:
	if visible and is_instance_valid(company):
		company.handle(event)
		return
	if not visible or not event is InputEventKey:
		return
	if Keys.code(event) == KEY_F:
		get_viewport().set_input_as_handled()
		return
	if event.keycode not in [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER]:
		return
	get_viewport().set_input_as_handled()
	if not event.pressed or event.echo:
		return
	var focused := get_viewport().gui_get_focus_owner()
	if event.keycode == KEY_ESCAPE or focused == _back:
		_cancel()
	elif _origin and focused in _root_choices:
		_pick_root(_root_choices.find(focused))
	elif _origin and focused in _choices:
		_choose(_choices.find(focused))
	elif focused == _action:
		_submit()
