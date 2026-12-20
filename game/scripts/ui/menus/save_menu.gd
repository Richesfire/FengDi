extends Control
## 主页和暂停共用一份存档列表。暂停期间不放行游戏输入。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Field := preload("res://scripts/ui/common/field_ink.gd")
const Calendar := preload("res://scripts/ui/common/world_calendar.gd")
const Saves := preload("res://scripts/world/world_save.gd")
signal closed
signal load_requested(slot: String)

var _store: Saves
var _saving := false
var _in_game := false
var _pending := ""
var _rows: Array[Dictionary] = []
var _index := -1
var _page: Control
var _heading: Label
var _count: Label
var _scroll: ScrollContainer
var _list: VBoxContainer
var _title: Label
var _name: LineEdit
var _info: Label
var _note: Label
var _ok: Button
var _remove: Button
var _back: Button


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = MOUSE_FILTER_STOP
	hide()
	Ink.fill(self)
	_page = Control.new()
	add_child(_page)
	_page.size = Vector2(1024, 595)
	_page.draw.connect(_ornament)
	_heading = Ink.label(_page, "", 46, Ink.PAPER, "script")
	Ink.at(_heading, 54, 12, 460, 80)
	_count = Ink.label(_page, "", 18, Ink.MUTED, "body", HORIZONTAL_ALIGNMENT_RIGHT)
	Ink.at(_count, 540, 28, 436, 55)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_page.add_child(_scroll)
	Ink.at(_scroll, 47, 123, 434, 365)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 3)
	_scroll.add_child(_list)
	_title = Ink.label(_page, "", 32, Ink.GOLD, "script")
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	Ink.at(_title, 548, 131, 422, 62)
	_name = LineEdit.new()
	_name.placeholder_text = "存档名（可留空）"
	_name.max_length = 20
	_name.add_theme_font_override("font", Ink.font())
	_name.add_theme_font_size_override("font_size", 20)
	_name.add_theme_color_override("font_color", Ink.PAPER)
	_name.add_theme_color_override("caret_color", Ink.GOLD)
	_name.text_submitted.connect(func(_s): _request("save"))
	_page.add_child(_name)
	Ink.at(_name, 548, 205, 416, 48)
	_info = Ink.label(_page, "", 20, Ink.TEXT)
	_info.add_theme_constant_override("line_spacing", 12)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note = Ink.label(_page, "", 17, Ink.MUTED)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	Ink.at(_note, 548, 412, 420, 74)
	_back = Field.action(_page, "返回", false)
	_remove = Field.action(_page, "删除", false)
	_ok = Field.action(_page, "载入")
	Ink.at(_back, 47, 521, 144, 49)
	Ink.at(_remove, 589, 521, 146, 49)
	Ink.at(_ok, 758, 521, 211, 49)
	_back.pressed.connect(_cancel)
	_remove.pressed.connect(_request.bind("delete"))
	_ok.pressed.connect(_submit)
	resized.connect(_arrange)
	_arrange()


func _arrange() -> void:
	Ink.cancel(_page)
	var k := minf(size.x/1110.0, size.y/681.0)
	_page.scale = Vector2.ONE * k
	_page.position = ((size - _page.size * k) * .5).round()
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("0a1011be"))
	Field.fade(self, Rect2(Vector2.ZERO, size), Color("0a0f0f21"), Color("060b0bcb"), true)


func _ornament() -> void:
	_page.draw_rect(Rect2(Vector2.ZERO, _page.size), Color("111a19f5"))
	Field.fade(_page, Rect2(0, 0, 1024, 100), Color("67412c55"), Color("13191800"), true)
	Field.seal(_page, Vector2(256, 30), "行记", .88)
	for y in [103, 501]:
		Field.divider(_page, Vector2(512, y), 468, 1)
	Ink.rule(_page, Vector2(508, 132), Vector2(508, 469), .68)


func open(store: Saves, saving: bool, in_game: bool) -> void:
	_store = store
	_saving = saving
	_in_game = in_game
	_heading.text = "保存游戏" if saving else "载入游戏"
	show()
	_refresh()
	Ink.show_in(_page, Vector2(0, 14), .18)


func _refresh() -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_rows = _store.catalog(_saving)
	_count.text = ("手动存档" if _saving else "全部存档") + "　%d" % _rows.size()
	if _saving:
		_rows.push_front({"id":"", "name":"新建存档", "issue":"", "removable":false})
	_index = -1
	_pending = ""
	_scroll.scroll_vertical = 0
	for i in _rows.size():
		var row := _rows[i]
		var caption: String = row.name
		if row.id == "":
			caption = "＋　新建存档"
		elif row.issue != "":
			caption += "　·　无法载入"
		else:
			caption += "　·　" + str(row.origin) + "\n" + _date(row.stamp)
		var b := Ink.button(_list, caption, 19)
		b.name = "Slot%d" % i
		b.clip_text = true
		b.custom_minimum_size.y = 69
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.flat = false
		for style in ["normal", "hover", "focus", "pressed", "disabled"]:
			var box := StyleBoxFlat.new()
			box.content_margin_left = 18
			box.bg_color = Color("242d29") if style in ["hover","pressed"] else Color.TRANSPARENT
			if style == "focus":
				box.border_color = Ink.GOLD
				box.border_width_left = 3
			b.add_theme_stylebox_override(style, box)
		b.focus_entered.connect(_select.bind(i))
		b.pressed.connect(_select.bind(i))
		b.draw.connect(_highlight.bind(b, i))
	if _rows.is_empty():
		_title.text = "尚无存档"
		_info.text = "选择新游戏并确认出身后，\n这里会出现第一份自动存档。"
		Ink.at(_info, 548, 205, 422, 175)
		_name.hide()
		_remove.hide()
		_ok.hide()
		_back.text = "返回"
		message("Esc　返回")
		_back.grab_focus()
	else:
		_select(0)
		_list.get_child(0).grab_focus()


func _highlight(button: Button, i: int) -> void:
	if _index == i:
		Ink.wash(button, Rect2(Vector2.ZERO, button.size), Color("ebbc6a23"), .3)


func _date(stamp: int) -> String:
	var offset := int(Time.get_time_zone_from_system().bias) * 60
	return Time.get_datetime_string_from_unix_time(stamp / 1000 + offset, true)


func _select(i: int) -> void:
	if _pending != "" or _index == i:
		return
	if _index >= 0:
		_list.get_child(_index).queue_redraw()
	_index = i
	_list.get_child(i).queue_redraw()
	var row := _rows[i]
	_title.text = row.name
	_name.text = row.name if _saving and row.id != "" and row.name != "手动存档" else ""
	Ink.at(_info, 548, 263 if _saving else 196, 422, 141 if _saving else 200)
	if row.id == "":
		_info.text = "保存当前进度，保留已有的所有存档。"
	elif row.issue != "":
		_info.text = row.issue
	else:
		var place := str(row.place)
		var summary := "%s　·　%d 钱　·　%s" % [row.origin, row.gold, place if place != "" else "野外"]
		_info.text = "%s\n%s\n%s存档　%s" % [Calendar.clock_text(row.minute), summary, row.kind, _date(row.stamp)]
		if row.defeated:
			_info.text += "　战败"
	_actions()


func _actions() -> void:
	var row := _rows[_index]
	var asking := _pending != ""
	_back.text = "取消" if asking else "返回"
	_remove.visible = row.removable and not asking
	_name.visible = _saving and row.issue == ""
	_name.editable = not asking
	_ok.visible = asking or row.issue == ""
	_ok.text = ("新建存档" if row.id == "" else "覆盖存档") if _saving else "载入游戏"
	for b in _list.get_children():
		b.disabled = asking
	if asking:
		_ok.text = {"delete":"确认删除", "load":"确认载入", "save":"确认覆盖"}[_pending]
		message({"delete":"删除后无法恢复。确定删除所选存档？", "load":"未保存的进度会丢失。确定载入所选存档？",
				"save":"此操作将覆盖所选手动档。是否继续？"}[_pending], true)
		_back.grab_focus()
	else:
		message("↑ ↓　选择存档　　　Enter　确认　　　Esc　返回" if row.issue == "" else "原文件已保留，可选择其他存档。")


func message(value: String, warning := true) -> void:
	_note.text = value
	_note.add_theme_color_override("font_color", Color("f0b18b") if warning else Ink.MUTED)


func _request(action: String) -> void:
	if _index < 0 or _pending != "":
		return
	if action == "delete" or (action == "save" and _rows[_index].id != "") or (action == "load" and _in_game):
		_pending = action
		_actions()
	else:
		_perform(action)


func _submit() -> void:
	if _pending == "":
		_request("save" if _saving else "load")
	else:
		_perform(_pending)


func _perform(action: String) -> void:
	var slot: String = _rows[_index].id
	_pending = ""
	_actions()
	if action == "load":
		load_requested.emit(slot)
		return
	var success := _store.remove(slot) if action == "delete" else _store.manual(slot, _name.text)
	if not success:
		message(_store.error)
		return
	_refresh()
	message("已删除存档。" if action == "delete" else "保存成功。", false)


func _cancel() -> void:
	if _pending != "":
		_pending = ""
		_actions()
		_list.get_child(_index).grab_focus()
	else:
		hide()
		closed.emit()


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_cancel()
	elif event.keycode in [KEY_ENTER, KEY_KP_ENTER] and _pending == "" and _ok.visible and _list.is_ancestor_of(get_viewport().gui_get_focus_owner()):
		get_viewport().set_input_as_handled()
		_submit()
