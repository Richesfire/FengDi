extends Control
const Keys := preload("res://scripts/input/bindings.gd")
## 贴左沿的城镇签。进入实际城界才显示，展开时仍能看见街景。
signal chosen(page: String)
signal dismissed
signal entered(kind: String, reference: String, speaker: String, index: int)
const Browser := preload("res://scripts/ui/town/venue_browser.gd")
var branch: Browser
var _anchor := -1
const Palace := preload("res://scripts/ui/common/palace_ui.gd")
const OPTIONS := [
	["official","当地长官"], ["market","集市"], ["forge","铁匠铺"],
	["tavern","酒肆"], ["inn","旅店"], ["post","驿站"],
]
const GOLD := Palace.GOLD
const TEXT := Palace.PAPER
const RED := Palace.SEAL
const BRASS := Palace.BRASS
const HEIGHT := 65.
const WIDTH := 252.
const ROW_H := 59.
const HEADER := 64.
const FIRST := 72.
const TIP := 27.
var expanded := false
var place_id := ""
var town_name := ""
var affiliation := ""
var kind := ""
var width_m := 0
var _ribbon_name := ""
var _ribbon_size := 23
var _arrival: Tween
var _drawer: Tween
var _openness := 0.
var _reveal := 0.
var delivery := false
var _cursor := 0
var _buttons: Array[Button] = []
var _choices: Control
var _tip: Label
const NAME_ROOM := WIDTH-149.
var _shapes: Array[StyleBoxFlat] = []
var _slides: Array[Tween] = []
var _pull := PackedFloat32Array()


func _tab_style(fill: Color, border: Color, shadow: int) -> StyleBoxFlat:
	var plate := StyleBoxFlat.new()
	plate.bg_color = fill
	plate.border_color = border
	plate.set_border_width_all(1)
	plate.corner_radius_top_right = 3
	plate.corner_radius_bottom_right = 3
	plate.shadow_color = Color("05070688")
	plate.shadow_offset = Vector2(1,2)
	plate.shadow_size = shadow
	return plate


func _ready() -> void:
	theme = Theme.new()
	theme.default_font = Palace.font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(WIDTH+TIP,FIRST+OPTIONS.size()*HEIGHT+76.)
	_shapes = [_tab_style(Color("141b1cf0"),Color("6e604a"),2),
			_tab_style(Color("403426f5"),GOLD,3),
			_tab_style(Color("2c211cf7"),BRASS,3)]
	_choices = Control.new()
	add_child(_choices)
	_choices.position = Vector2(0,FIRST)
	_choices.size = Vector2(WIDTH,OPTIONS.size()*HEIGHT-7.)
	_choices.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pull.resize(OPTIONS.size())
	_slides.resize(OPTIONS.size())
	for i in OPTIONS.size():
		var b := Button.new()
		b.name = "Town_" + OPTIONS[i][0]
		b.accessibility_name = OPTIONS[i][1]
		_choices.add_child(b)
		b.size = Vector2(WIDTH,ROW_H)
		b.position = Vector2(0,i*HEIGHT)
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
	_tip.position = Vector2(18.,_choices.size.y+10.)
	_tip.size = Vector2(WIDTH-10.,61.)
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip.add_theme_font_override("font",Palace.font())
	_tip.add_theme_font_size_override("font_size",16)
	_tip.add_theme_color_override("font_color",Palace.TEXT)
	_tip.add_theme_color_override("font_outline_color",Color("19120dee"))
	_tip.add_theme_constant_override("outline_size",5)
	_choices.hide()
	get_viewport().size_changed.connect(_layout)
	_layout()
	hide()


func _layout() -> void:
	var view := get_viewport().get_visible_rect().size
	# 宽屏留六列，窄屏让卡片折行，左侧条签不随格数改变宽度。
	scale = Vector2.ONE*minf(view.y/900.,view.x/1176.)
	position = Vector2(0,roundf(view.y*.128))
	if is_instance_valid(branch):
		branch.adjust()
	queue_redraw()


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
	_buttons[-1].visible = delivery
	_choices.size.y = active_count()*HEIGHT-7.
	_tip.position.y = _choices.size.y+10.
	if _cursor>=active_count():
		_point(0)
	_wrap_name()
	if entered:
		_move_ribbon(false,true)
	elif id.is_empty():
		_stop_ribbon()
		_set_reveal(0.)
		if _drawer and _drawer.is_valid(): _drawer.kill()
		_set_drawer(0.)
	queue_redraw()
	for b in _buttons:
		b.queue_redraw()


func active_count() -> int:
	return OPTIONS.size() if delivery else OPTIONS.size()-1


func _wrap_name() -> void:
	var font := Palace.font("script")
	_ribbon_name = town_name
	_ribbon_size = 23
	var room := NAME_ROOM
	if font.get_string_size(town_name,HORIZONTAL_ALIGNMENT_LEFT,-1,_ribbon_size).x<=room:
		return
	var split := maxi(1,ceili(town_name.length()*.5))
	var first := town_name.left(split).strip_edges()
	var last := town_name.substr(split).strip_edges()
	_ribbon_size = 18
	while _ribbon_size>8 and maxf(font.get_string_size(first,HORIZONTAL_ALIGNMENT_LEFT,-1,_ribbon_size).x,
			font.get_string_size(last,HORIZONTAL_ALIGNMENT_LEFT,-1,_ribbon_size).x)>room:
		_ribbon_size -= 1
	_ribbon_name = first+"\n"+last


func _set_reveal(t: float) -> void:
	_reveal = t
	queue_redraw()


func _stop_ribbon() -> void:
	if _arrival!=null and _arrival.is_valid():
		_arrival.kill()


func _move_ribbon(full: bool, entering := false) -> void:
	_stop_ribbon()
	if Palace.reduced_motion:
		_set_reveal(1. if full else 0.)
		return
	_arrival = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if full or entering:
		_arrival.tween_method(_set_reveal,_reveal,1.,.19)
	if entering:
		_arrival.tween_interval(2.05)
	if not full:
		_arrival.tween_method(_set_reveal,1. if entering else _reveal,0.,.24)


func _set_pull(fraction: float, index: int) -> void:
	_pull[index] = fraction
	_buttons[index].size.x = WIDTH-56.*fraction
	_buttons[index].queue_redraw()


func _pull_item(index: int, on: bool) -> void:
	if index<0: return
	var tween := _slides[index]
	if tween and tween.is_valid(): tween.kill()
	var dest := 1. if on else 0.
	if Palace.reduced_motion or not expanded:
		_set_pull(dest,index)
		return
	tween = _buttons[index].create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_slides[index] = tween
	tween.tween_method(_set_pull.bind(index),_pull[index],dest,.205)


func set_guide(hint: String) -> void:
	if _tip.text != hint:
		_tip.text = hint


func _set_drawer(t: float) -> void:
	_openness = t
	_choices.position.x = (t-1.)*(WIDTH+6.)
	_choices.modulate.a = minf(1.,t*1.6)
	if t<=0. and not expanded:
		_choices.hide()


func _move_drawer(on: bool) -> void:
	if _drawer and _drawer.is_valid():
		_drawer.kill()
	_choices.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED if on else Control.MOUSE_BEHAVIOR_DISABLED
	var target := 1. if on else 0.
	if Palace.reduced_motion or is_equal_approx(_openness,target):
		_set_drawer(target)
		return
	_drawer = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	var seconds := (.21 if on else .145)*sqrt(absf(target-_openness))
	_drawer.tween_method(_set_drawer,_openness,target,seconds).set_trans(Tween.TRANS_CUBIC if on else Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT if on else Tween.EASE_IN)


func open(hint: String) -> void:
	_move_ribbon(true)
	expanded = true
	_cursor = 0
	set_guide(hint)
	_choices.show()
	_move_drawer(true)
	queue_redraw()
	for b in _buttons:
		b.queue_redraw()


func unfold(book, game, sites: Array, which: String, index := 0) -> void:
	fold()
	if not expanded: return
	for i in OPTIONS.size():
		if OPTIONS[i][0]==which:
			_point(i)
			_anchor = i
			break
	if _anchor<0: return
	branch = Browser.new()
	add_child(branch)
	branch.unfold(self,book,game,sites,which,index)
	branch.chosen.connect(entered.emit)
	_buttons[_anchor].queue_redraw()
	_pull_item(_anchor,true)


func fold() -> void:
	if not is_instance_valid(branch): return
	var previous := branch
	branch = null
	previous.chosen.disconnect(entered.emit)
	previous.retire()
	if _anchor>=0:
		_pull_item(_anchor,false)
		_point(_anchor)
		_buttons[_anchor].queue_redraw()
	_anchor = -1


func close() -> void:
	expanded = false
	fold()
	_move_ribbon(false)
	_move_drawer(false)
	queue_redraw()


func _point(index: int) -> void:
	if index == _cursor:
		return
	_buttons[_cursor].queue_redraw()
	_cursor = index
	_buttons[index].queue_redraw()


func _choose(index: int) -> void:
	if not expanded or index < 0 or index >= active_count():
		return
	if index==_anchor:
		fold()
		return
	chosen.emit(OPTIONS[index][0])


func _input(event: InputEvent) -> void:
	if not expanded:
		return
	if event is InputEventKey:
		get_viewport().set_input_as_handled()
		if not event.pressed:
			return
		var key := Keys.code(event)
		if key==KEY_TAB:
			if not event.echo: dismissed.emit()
			return
		if is_instance_valid(branch):
			if event.echo and key not in [KEY_DOWN,KEY_UP,KEY_LEFT,KEY_RIGHT]: return
			if not branch.navigate(key):
				fold()
			return
		if key in [KEY_DOWN,KEY_UP]:
			_point(posmod(_cursor + (1 if key==KEY_DOWN else -1),active_count()))
		elif not event.echo:
			if key in [KEY_ESCAPE,KEY_F,KEY_LEFT]:
				dismissed.emit()
			elif key in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE,KEY_RIGHT]:
				_choose(_cursor)
	elif event is InputEventMouseButton and event.pressed:
		var inside := is_instance_valid(branch) and branch.contains_card(event.position)
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			get_viewport().set_input_as_handled()
			var step := 1 if event.button_index==MOUSE_BUTTON_WHEEL_DOWN else -1
			if inside:
				branch._mark(branch._selection+step)
			else:
				fold()
				_point(posmod(_cursor+step,active_count()))
		elif event.button_index==MOUSE_BUTTON_RIGHT:
			get_viewport().set_input_as_handled()
			if is_instance_valid(branch):
				fold()
			else:
				dismissed.emit()
		elif event.button_index==MOUSE_BUTTON_LEFT and not inside and not _buttons.any(func(b):return b.visible and b.get_global_rect().has_point(event.position)):
			get_viewport().set_input_as_handled()
			dismissed.emit()


func _draw_item(i: int) -> void:
	var b := _buttons[i]
	var selected := _anchor==i
	var focus := _cursor==i
	var w := b.size.x
	var middle := ROW_H*.5
	var ink := GOLD if focus or selected or OPTIONS[i][0]=="post" else TEXT
	b.draw_style_box(_shapes[2 if selected else 1 if focus else 0],Rect2(-7,0,w+7,ROW_H))
	if selected or focus:
		Palace.wash(b,Rect2(0,2,w-2,ROW_H-4),Color(RED,.54 if selected else .21),.16)
		b.draw_rect(Rect2(1,5,3,ROW_H-10),RED if selected else GOLD)
	var x := 34.-12.*_pull[i]
	Palace.text(b,OPTIONS[i][1],Vector2(x,middle),26,ink,"script",HORIZONTAL_ALIGNMENT_LEFT,w-x-32)
	if focus or selected:
		Palace.diamond(b,Vector2(w-26.,middle),5.,ink,not selected)
		Palace.diamond(b,Vector2(w-26.,middle),9.,Color(GOLD,.45),true)
	elif i==OPTIONS.size()-1:
		Palace.diamond(b,Vector2(w-26.,middle),5.,RED)
	else:
		b.draw_polyline(PackedVector2Array([Vector2(w-30,middle-5),Vector2(w-25,middle),Vector2(w-30,middle+5)]),Color(BRASS,.85),1.3,true)


func _draw() -> void:
	if place_id.is_empty(): return
	var x := (_reveal-1.)*WIDTH
	draw_set_transform(Vector2(x,0))
	var ink := Color("101818")
	var font := Palace.font("script")
	var key := Keys.caption("wheel")
	var small := Palace.font("serif")
	var kw := maxf(40.,small.get_string_size(key,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x+14.)
	var lines := _ribbon_name.split("\n")
	var span := 0.
	for line in lines:
		span = maxf(span,font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,_ribbon_size).x)
	var key_x := minf(WIDTH-kw-6.,65.+span+18.)
	var reach := key_x+kw+36.
	const Common = preload("res://scripts/ui/common/field_ink.gd")
	Common.fade(self,Rect2(-2,0,reach,64),Color(ink,.84),Color(ink,0))
	Common.fade(self,Rect2(21,57,reach-24,1.3),GOLD,Color(GOLD,0))
	if _reveal>.002:
		draw_rect(Rect2(21,15,30,34),RED)
		draw_rect(Rect2(23,17,26,30),Color(GOLD,.8),false,1.)
		draw_string(font,Vector2(21,39),kind.left(1) if kind!="" else "城",HORIZONTAL_ALIGNMENT_CENTER,30,20,TEXT)
		for i in lines.size():
			var at := Vector2(61,40 if lines.size()==1 else 28+i*21)
			draw_string_outline(font,at,lines[i],HORIZONTAL_ALIGNMENT_LEFT,NAME_ROOM,_ribbon_size,4,Color(ink,.72))
			draw_string(font,at,lines[i],HORIZONTAL_ALIGNMENT_LEFT,NAME_ROOM,_ribbon_size,TEXT)
		var box := StyleBoxFlat.new()
		box.set_corner_radius_all(5)
		box.set_border_width_all(1)
		box.bg_color = Color(ink,.65)
		box.border_color = Color(GOLD,.75)
		draw_style_box(box,Rect2(key_x,20,kw,25))
		draw_string(small,Vector2(key_x,38),key,HORIZONTAL_ALIGNMENT_CENTER,kw,15,TEXT)
	if _reveal<1.:
		var a := 1.-_reveal
		draw_rect(Rect2(WIDTH,15,21,34),Color(ink,.76*a))
		draw_polyline(PackedVector2Array([Vector2(WIDTH+6,26),Vector2(WIDTH+12,32),Vector2(WIDTH+6,38)]),Color(GOLD,a),1.6,true)
	if delivery:
		draw_circle(Vector2(WIDTH+6,11),6.,RED)
		draw_arc(Vector2(WIDTH+6,11),6.,0,TAU,24,GOLD,1.0,true)
	draw_set_transform(Vector2.ZERO)
