extends Control
## 文字列表和一枚可移动的游标。原生按钮负责焦点、手柄和点击。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
var items: Array[Button] = []
var current := 0
var title_style := false
var line_height := 58.0
var px := 28
var _cursor := 0.0
var _slide: Tween
var _shift := 0.0
var _ink := 1.0


func populate(captions: Array, callbacks: Array) -> void:
	mouse_filter = MOUSE_FILTER_PASS
	for i in captions.size():
		var b := Ink.button(self, captions[i], px, "script")
		if title_style:
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			var padding := StyleBoxEmpty.new()
			for state in ["normal","hover","pressed","hover_pressed","disabled"]:
				b.add_theme_stylebox_override(state,padding)
		b.pressed.connect(callbacks[i])
		b.focus_entered.connect(choose.bind(i))
		b.mouse_entered.connect(_hover.bind(i))
		b.add_theme_color_override("font_color", Color("c5b9a2"))
		b.add_theme_color_override("font_focus_color", Ink.PAPER)
		items.append(b)
	for i in items.size():
		var b := items[i]
		b.focus_neighbor_top = b.get_path_to(items[posmod(i-1, items.size())])
		b.focus_neighbor_bottom = b.get_path_to(items[(i+1) % items.size()])
	layout(line_height, px)
	choose(0)


func layout(step: float, font_size: int) -> void:
	line_height = step
	px = font_size
	size.y = step * items.size()
	for i in items.size():
		var b := items[i]
		Ink.at(b, 0, step * i, size.x, step)
		b.add_theme_font_size_override("font_size", px)
		if title_style:
			_pad(i)
	queue_redraw()


func _hover(index: int) -> void:
	if is_visible_in_tree():
		items[index].grab_focus()
		choose(index)


func choose(index: int) -> void:
	if current == index and is_equal_approx(_cursor, index):
		queue_redraw()
		return
	current = index
	if _slide:
		_slide.kill()
	if Ink.reduced_motion:
		_advance(float(index))
		return
	_slide = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_slide.tween_method(_advance, _cursor, float(index), .14).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _advance(v: float) -> void:
	_cursor = v
	if title_style:
		for i in items.size():
			_pad(i)
	queue_redraw()


func _pad(i: int) -> void:
	var weight := maxf(0.,1.-absf(_cursor-i)) if current==i else 0.
	var pad := 1.64 + .20*weight
	items[i].get_theme_stylebox("normal").content_margin_left = roundf(px*pad)


func restore_focus() -> void:
	if is_visible_in_tree() and not items.is_empty():
		items[current].grab_focus()


func _draw() -> void:
	if items.is_empty():
		return
	var cy := (_cursor + .5) * line_height
	var w := size.x
	var k := px / 28.0
	var alpha := 1.0 - minf(.45, absf(_cursor - current) * .38)
	if title_style:
		_draw_title(cy,k,alpha)
		return
	Ink.wash(self, Rect2(0, cy - line_height * .41, w, line_height*.82), Color("f8c57a1e"), .5)
	for sign_ in [-1, 1]:
		var center := Vector2(w*.5 + sign_ * minf(w*.337, 102.0*k), cy)
		var dir := Vector2(sign_, 0)
		var side := Vector2(0, 5.2*k)
		var tip := center - dir * 8.5*k
		draw_polyline(PackedVector2Array([center+side,tip,center-side]), Color(Ink.GOLD,alpha), 1.65*k, true)
		Ink.diamond(self, center + dir * 4*k, 2.6*k, Color(Ink.GOLD,alpha))
		draw_line(center+dir*9*k,center+dir*29*k,Color(Ink.BRASS,alpha*.72),1.0,true)


func _draw_title(cy: float,k: float,alpha: float) -> void:
	var w := size.x
	var gold := Color("f3cc87",alpha)
	for i in items.size():
		var at := Vector2(15*k,(i+.5)*line_height)
		# 字影跟随选中项的缩进，向下散开，保留字体原有笔锋。
		var b := items[i]
		var origin := Vector2(b.get_theme_stylebox("normal").content_margin_left,at.y)
		for offset in [Vector2(-1,1),Vector2(1,1),Vector2(0,2),Vector2(0,1)]:
			var strength := .49 if offset==Vector2(0,1) else .19
			Ink.text(self,b.text,origin+offset*k,px,Color("101412",strength),"script")
		draw_line(at-Vector2(0,line_height*.34),at+Vector2(0,line_height*.34),Color(Ink.BRASS,.5),1.,true)
	var point := Vector2(15*k,cy)
	Ink.diamond(self,point,8*k,Color("301713"))
	Ink.diamond(self,point,7*k,gold,true)
	Ink.diamond(self,point,4*k,Color("ec603f"))
	var start := Vector2(48*k,cy+19*k)
	draw_polyline_colors(PackedVector2Array([start,start+Vector2(w*.68,0)]),PackedColorArray([gold,Color(gold,0.)]),1.6*k,true)
