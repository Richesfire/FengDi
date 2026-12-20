extends Control
## 贴左沿的城镇签。进入实际城界才显示，展开时仍能看见街景。
signal chosen(page: String)
signal dismissed
const Palace := preload("res://scripts/ui/common/palace_ui.gd")
const OPTIONS := [
	["market", "市集", "选择商家"],
	["forge", "铁匠铺", "试装与打造"],
	["army", "军务", "名册与犒赏"],
	["inn", "客舍", "结识与邀约"],
	["post", "驿站", "收发书信"],
]
const STALLS := [
	["market", "行装铺", "衣甲与兵器"],
	["horses", "马贩", "马车与驮具"],
	["produce", "菜市", "采办军粮"],
	["back", "返回", "城镇事务"],
]
var in_market := false


func _entries() -> Array:
	return STALLS if in_market else OPTIONS


func _level(stalls: bool) -> void:
	var changing := _choices.visible and in_market != stalls
	in_market = stalls
	_cursor = 0
	var entries := _entries()
	_end_y = 65.0 + entries.size() * HEIGHT
	_choices.size.y = _end_y + 63.0
	_tip.position.y = _end_y + 4.0
	for i in _buttons.size():
		var b := _buttons[i]
		b.visible = i < entries.size()
		if b.visible:
			b.name = ("Stall_" if stalls else "Town_") + entries[i][0]
			b.queue_redraw()
	_choices.queue_redraw()
	if changing:
		Palace.show_in(_choices, Vector2(16 if stalls else -16, 0), .14)


const GOLD := Color("e3bb7c")
const TEXT := Color("f5ead1")
const FAINT := Color("cebc9b")
const PANEL := Color("161c1dea")
const RULE := Color("846844")
const HEIGHT := 48.0
var _end_y := 65.0 + OPTIONS.size() * HEIGHT
var expanded := false
var place_id := ""
var town_name := ""
var affiliation := ""
var kind := ""
var width_m := 0
var _ribbon_name := ""
var _ribbon_size := 21
var _arrival: Tween
var delivery := false
var _cursor := 0
var _buttons: Array[Button] = []
var _choices: Control
var _tip: Label
var _edge := 234.0


func _ready() -> void:
	theme = Theme.new()
	theme.default_font = Palace.font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(338, _end_y + 125.0)
	_choices = Control.new()
	add_child(_choices)
	_choices.position = Vector2(0,62)
	_choices.size = Vector2(314, _end_y + 63.0)
	_choices.mouse_filter = Control.MOUSE_FILTER_STOP
	_choices.draw.connect(_draw_panel)
	for i in OPTIONS.size():
		var b := Button.new()
		b.name = "Town_" + OPTIONS[i][0]
		_choices.add_child(b)
		b.size = Vector2(282, HEIGHT - 2)
		b.position = Vector2(16,65 + i * HEIGHT)
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for state in ["normal","hover","pressed","focus"]:
			b.add_theme_stylebox_override(state,StyleBoxEmpty.new())
		b.draw.connect(_draw_item.bind(i))
		b.mouse_entered.connect(_point.bind(i))
		b.pressed.connect(_choose.bind(i))
		_buttons.append(b)
	_tip = Label.new()
	_choices.add_child(_tip)
	_tip.position = Vector2(25, _end_y + 4.0)
	_tip.size = Vector2(273,49)
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip.add_theme_font_override("font",Palace.font())
	_tip.add_theme_font_size_override("font_size",14)
	_tip.add_theme_color_override("font_color",FAINT)
	_choices.hide()
	get_viewport().size_changed.connect(_layout)
	_layout()
	hide()


func _layout() -> void:
	var view := get_viewport().get_visible_rect().size
	scale = Vector2.ONE * clampf(minf(view.y / 630.0, view.x / 1030.0), 0.52, 1.1)
	position = Vector2(0,clampf(view.y*0.08,30,82))


func mark(place: Dictionary, can_deliver: bool, span_m: int) -> void:
	var id: String = place.get("id","")
	if id == place_id and can_deliver == delivery and span_m == width_m:
		return
	if expanded and id != place_id:
		dismissed.emit()
	var entered := id != "" and id != place_id
	place_id = id
	width_m = span_m
	kind = {"都":"都城", "城":"城池", "县治":"镇"}.get(place.get("kind", ""), "")
	town_name = place.get("name","")
	var names := PackedStringArray()
	for part in ["country", "parent"]:
		var value: String = place.get(part,"")
		if value != "" and value != town_name and value not in names:
			names.append(value)
	affiliation = "　·　".join(names) if not names.is_empty() else "归属未明"
	delivery = can_deliver
	var font := get_theme_default_font()
	var width := font.get_string_size(town_name,HORIZONTAL_ALIGNMENT_LEFT,-1,21).x
	_edge = clampf(178.0 + width,224.0,294.0)
	_ribbon_name = town_name
	_ribbon_size = 21
	# 少数外域地名很长。按实际字宽折成两行，给右侧按键留出固定空间。
	if width > _edge - 168.0:
		var cut := 1
		var nearest := INF
		for i in range(1,town_name.length()):
			var diff := absf(font.get_string_size(town_name.left(i),HORIZONTAL_ALIGNMENT_LEFT,-1,21).x - width*0.5)
			if diff < nearest:
				cut = i
				nearest = diff
		var first := town_name.left(cut).strip_edges()
		var second := town_name.substr(cut).strip_edges()
		_ribbon_size = 16
		while _ribbon_size > 9 and maxf(font.get_string_size(first,HORIZONTAL_ALIGNMENT_LEFT,-1,_ribbon_size).x,
				font.get_string_size(second,HORIZONTAL_ALIGNMENT_LEFT,-1,_ribbon_size).x) > _edge - 168.0:
			_ribbon_size -= 1
		_ribbon_name = first + "\n" + second
	if entered:
		_finish_arrival()
	if entered and not Palace.reduced_motion:
		position.x = -minf(_edge * scale.x, 132.0)
		modulate.a = 0.15
		_arrival = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_arrival.tween_property(self, "position:x", 0.0, 0.22)
		_arrival.tween_property(self, "modulate:a", 1.0, 0.18)
	queue_redraw()
	_choices.queue_redraw()
	for b in _buttons:
		b.queue_redraw()


func _finish_arrival() -> void:
	if _arrival != null and _arrival.is_valid():
		_arrival.kill()
	position.x = 0.0
	modulate.a = 1.0


func set_guide(hint: String) -> void:
	if _tip.text != hint:
		_tip.text = hint


func open(hint: String) -> void:
	_finish_arrival()
	expanded = true
	_level(false)
	set_guide(hint)
	_choices.show()
	Palace.show_in(_choices, Vector2(-52,0), .16)
	queue_redraw()
	for b in _buttons:
		b.queue_redraw()


func close() -> void:
	expanded = false
	Palace.cancel(_choices)
	_choices.hide()
	queue_redraw()


func _point(index: int) -> void:
	if index == _cursor:
		return
	_buttons[_cursor].queue_redraw()
	_cursor = index
	_buttons[index].queue_redraw()


func _choose(index: int) -> void:
	if not expanded or index < 0 or index >= _entries().size():
		return
	if not in_market and index == 0:
		_level(true)
	elif _entries()[index][0] == "back":
		_level(false)
	else:
		chosen.emit(_entries()[index][0])


func _input(event: InputEvent) -> void:
	if not expanded:
		return
	if event is InputEventKey:
		get_viewport().set_input_as_handled()
		if not event.pressed:
			return
		if event.keycode in [KEY_DOWN,KEY_UP]:
			_point(posmod(_cursor + (1 if event.keycode == KEY_DOWN else -1),_entries().size()))
		elif not event.echo:
			if in_market and event.keycode in [KEY_ESCAPE,KEY_LEFT]:
				_level(false)
			elif event.keycode in [KEY_ESCAPE,KEY_TAB,KEY_F]:
				dismissed.emit()
			elif event.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]:
				_choose(_cursor)
			elif event.keycode == KEY_RIGHT and _cursor == 0 and not in_market:
				_level(true)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			get_viewport().set_input_as_handled()
			_point(posmod(_cursor + (1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1),_entries().size()))
		elif event.button_index == MOUSE_BUTTON_RIGHT or (event.button_index == MOUSE_BUTTON_LEFT and not _choices.get_global_rect().has_point(event.position)):
			get_viewport().set_input_as_handled()
			if in_market and event.button_index == MOUSE_BUTTON_RIGHT:
				_level(false)
			else:
				dismissed.emit()


func _draw_item(i: int) -> void:
	var b := _buttons[i]
	var current := _cursor == i
	var font := get_theme_default_font()
	if i >= _entries().size():
		return
	var entry: Array = _entries()[i]
	var note: String = "可交信" if delivery and entry[0] == "post" else entry[2]
	if current:
		Palace.wash(b, Rect2(-14,0,299,46),Color("9a4d32a9"),.26)
		b.draw_rect(Rect2(0,0,3,46),GOLD)
	else:
		b.draw_line(Vector2(6,46),Vector2(276,46),Color("504535"))
	Palace.diamond(b,Vector2(22,23),5.0 if current else 3.0,GOLD if current else RULE,not current)
	b.draw_string(Palace.font("script"),Vector2(43,30),entry[1],HORIZONTAL_ALIGNMENT_LEFT,-1,22,TEXT)
	b.draw_string(font,Vector2(121,29),note,HORIZONTAL_ALIGNMENT_RIGHT,125,15,GOLD if current or note=="可交信" else FAINT)
	if current:
		b.draw_polyline(PackedVector2Array([Vector2(262,17),Vector2(268,23),Vector2(262,29)]),GOLD,1.6,true)


func _draw_panel() -> void:
	var panel := _choices
	var font := get_theme_default_font()
	panel.draw_rect(Rect2(0,0,314,_end_y + 61.0),PANEL)
	panel.draw_rect(Rect2(-1,0,315,_end_y + 61.0),RULE,false,1.0)
	panel.draw_line(Vector2(18, _end_y + 1.0),Vector2(297, _end_y + 1.0),RULE)
	panel.draw_string(font,Vector2(26,26),"市集" if in_market else "城镇事务",HORIZONTAL_ALIGNMENT_LEFT,-1,16,GOLD)
	var extent := "%d 公里" % (width_m / 1000) if width_m >= 1000 and width_m % 1000 == 0 else "%d 米" % width_m
	var what := "街长" if kind == "镇" else "城宽"
	panel.draw_string(font,Vector2(106,26),"%s　·　%s %s" % [kind,what,extent],HORIZONTAL_ALIGNMENT_RIGHT,181,14,FAINT)
	panel.draw_string(font,Vector2(26,50),"辖属　" + affiliation,HORIZONTAL_ALIGNMENT_LEFT,265,14,FAINT)


func _draw() -> void:
	if place_id == "":
		return
	var font := get_theme_default_font()
	var w := 294.0 if expanded else _edge
	var ribbon := PackedVector2Array([Vector2(-1,0),Vector2(w,0),Vector2(w+20,28),Vector2(w,56),Vector2(-1,56)])
	draw_colored_polygon(ribbon,PANEL)
	draw_polyline(ribbon,GOLD,1.1,true)
	draw_rect(Rect2(0,1,5,54),Color("a64f33"))
	for a in [0,1]:
		var dx: float = w - 4.0 + a*6.0
		var tip := dx + 7.0
		if expanded:
			dx += 7.0
			tip -= 7.0
		draw_polyline(PackedVector2Array([Vector2(dx,19),Vector2(tip,28),Vector2(dx,37)]),GOLD,1.5,true)
	# 城阙小印
	draw_rect(Rect2(21,12,32,32),Color("823c2c"))
	draw_rect(Rect2(23,14,28,28),Color("cc8c5e"),false)
	draw_polyline(PackedVector2Array([Vector2(26,24),Vector2(31,22),Vector2(35,19),Vector2(39,19),Vector2(43,22),Vector2(48,24)]),TEXT,1.6,true)
	draw_line(Vector2(27,26),Vector2(47,26),TEXT,1.5)
	draw_polyline(PackedVector2Array([Vector2(29,27),Vector2(28,36),Vector2(34,36),Vector2(34,30),Vector2(40,30),Vector2(40,36),Vector2(46,36),Vector2(45,27)]),TEXT,1.5,true)
	if _ribbon_size == 21:
		draw_string(font,Vector2(64,35),_ribbon_name,HORIZONTAL_ALIGNMENT_LEFT,w-168,21,TEXT)
	else:
		var lines := _ribbon_name.split("\n")
		for i in lines.size():
			draw_string(font,Vector2(64,23+i*21),lines[i],HORIZONTAL_ALIGNMENT_LEFT,w-168,_ribbon_size,TEXT)
	draw_rect(Rect2(w-94,16,40,24),Color("b9a583"),false,1.0)
	draw_string(font,Vector2(w-94,33),"Tab",HORIZONTAL_ALIGNMENT_CENTER,40,14,TEXT)
	draw_string(font,Vector2(w-47,34),"收起" if expanded else "城务",HORIZONTAL_ALIGNMENT_LEFT,-1,15,GOLD)
	if delivery and not expanded:
		draw_circle(Vector2(w+18,7),5.5,Color("ab442b"))
		draw_arc(Vector2(w+18,7),5.5,0,TAU,24,GOLD,1.0,true)

