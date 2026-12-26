extends Control
## 演武的兵器目录。搜索和行装铺共用匹配规则，输入时不把字母传给角色或时间轴。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
const Art := preload("res://scripts/ui/common/equipment_art.gd")
signal picked(id: String)
var query := LineEdit.new()
var results := ItemList.new()
var _panel := Panel.new()
var _title: Label
var _count: Label
var _hint: Label
var _empty: Label
var _detail: Label
var _keys: Array[String] = []
var _at := -1


func _box(background: Color, line: Color, border := 1) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = background
	box.set_border_width_all(border)
	box.border_color = line
	box.set_content_margin_all(7.0)
	return box


func _ready() -> void:
	name = "WeaponCatalog"
	Ink.fill(self)
	mouse_filter = MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color("07090685")
	shade.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(shade)
	Ink.fill(shade)
	add_child(_panel)
	_panel.add_theme_stylebox_override("panel", _box(Color("111714fc"), Ink.BRASS))
	_title = Ink.label(_panel, "兵 器 谱", 26, Ink.GOLD, "script")
	_count = Ink.label(_panel, "", 16, Ink.MUTED, "body", HORIZONTAL_ALIGNMENT_RIGHT)
	_panel.add_child(query)
	query.name = "WeaponQuery"
	query.placeholder_text = "名称、阶位、标签，如「四阶 架矛」"
	query.clear_button_enabled = true
	query.add_theme_font_override("font", Ink.font())
	query.add_theme_color_override("font_color", Ink.PAPER)
	query.add_theme_color_override("font_placeholder_color", Ink.MUTED)
	query.add_theme_stylebox_override("normal", _box(Color("1e211d"), Ink.RULE))
	query.add_theme_stylebox_override("focus", _box(Color("24241e"), Ink.GOLD))
	query.text_changed.connect(_filter)
	query.text_submitted.connect(func(_value: String): _pick(_at))
	_panel.add_child(results)
	results.name = "SearchResults"
	results.allow_reselect = true
	results.auto_height = false
	results.add_theme_font_override("font", Ink.font())
	results.add_theme_color_override("font_color", Ink.TEXT)
	results.add_theme_color_override("font_selected_color", Ink.GOLD)
	results.add_theme_stylebox_override("panel", _box(Color("121814"), Ink.RULE, 0))
	results.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for state in ["selected","selected_focus","hovered_selected","hovered_selected_focus"]:
		results.add_theme_stylebox_override(state, _box(Color("483b27"),Ink.RULE,0))
	results.add_theme_stylebox_override("hovered", _box(Color("302c21"),Ink.RULE,0))
	results.item_clicked.connect(_clicked)
	results.item_activated.connect(_pick)
	_detail = Ink.label(_panel, "", 15, Ink.TEXT)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.clip_text = true
	_detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_detail.mouse_filter = MOUSE_FILTER_PASS
	_empty = Ink.label(_panel, "没有符合条件的兵器", 17, Ink.MUTED, "body", HORIZONTAL_ALIGNMENT_CENTER)
	_hint = Ink.label(_panel, "↑ ↓ 选择　　回车 试持　　Esc 返回", 14, Ink.MUTED, "body", HORIZONTAL_ALIGNMENT_CENTER)
	resized.connect(_layout)
	_layout()
	hide()


func _layout() -> void:
	var k := clampf(minf(size.x / 1280.0, size.y / 720.0), 0.68, 2.4)
	var w := minf(505.0 * k, size.x - 28.0)
	var h := minf(576.0 * k, size.y - 26.0)
	var pad := 23.0 * k
	var width := w - pad * 2.0
	Ink.at(_panel, minf(70.0*k,(size.x-w)*0.5), (size.y-h)*0.5, w, h)
	for node in [_title,_count,query,results,_empty,_hint,_detail]:
		var px := 27 if node == _title else (15 if node in [_count,_hint,_detail] else 18)
		node.add_theme_font_size_override("font_size",maxi(12, roundi(px*k)))
	Ink.at(_title,pad,8*k,width*0.55,54*k)
	Ink.at(_count,pad+width*0.55,8*k,width*0.45,54*k)
	Ink.at(query,pad,67*k,width,maxf(35.0,43*k))
	var top := query.get_rect().end.y + 12*k
	var bottom := h - 135*k
	Ink.at(results,pad,top,width,bottom-top)
	Ink.at(_empty,pad,top,width,bottom-top)
	Ink.at(_detail,pad,bottom+5*k,width,80*k)
	Ink.at(_hint,pad,h-48*k,width,42*k)
	results.fixed_icon_size = Vector2i.ONE * maxi(23,roundi(36*k))
	results.add_theme_constant_override("v_separation", maxi(5, roundi(7*k)))


func open() -> void:
	query.clear()
	show()
	_filter("")
	query.grab_focus()
	Ink.show_in(_panel,Vector2.ZERO,0.12)


func _filter(words: String) -> void:
	_keys = Profile.catalog(words)
	results.clear()
	_count.text = "%d 件" % _keys.size()
	_empty.visible = _keys.is_empty()
	_detail.text = ""
	_detail.tooltip_text = ""
	for id: String in _keys:
		var label := "%s　 %s　·　%s" % [Profile.tier(id),Profile.title(id),Profile.CLASSES.get(Profile.style(id),"")]
		var i := results.add_item(label,Art.texture(id))
		results.set_item_tooltip(i, id + "\n" + Profile.description(id))
	_at = -1
	if not _keys.is_empty():
		_move(0)


func _move(index: int) -> void:
	if _keys.is_empty():
		return
	_at = posmod(index, _keys.size())
	var id := _keys[_at]
	_detail.text = Profile.summary(id) + "\n" + (Profile.note(id) if Profile.note(id) != "" else Profile.description(id))
	_detail.tooltip_text = id + "\n" + Profile.description(id)
	results.select(_at)
	results.ensure_current_is_visible()


func _clicked(index: int, _pos: Vector2, button: int) -> void:
	if button == MOUSE_BUTTON_LEFT:
		_pick(index)


func _pick(index: int) -> void:
	if index >= 0 and index < _keys.size() and visible:
		hide()
		picked.emit(_keys[index])


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton and event.pressed and (
			event.button_index == MOUSE_BUTTON_RIGHT or
			(event.button_index == MOUSE_BUTTON_LEFT and not _panel.get_global_rect().has_point(event.position)))):
		get_viewport().set_input_as_handled()
		hide()
	elif event is InputEventKey and event.pressed and event.keycode in [KEY_UP, KEY_DOWN]:
		_move(_at + (-1 if event.keycode == KEY_UP else 1))
		get_viewport().set_input_as_handled()
