extends Control
## 四个方向沿用原来的上、右、下、左编号。所有图形在当前分辨率绘制，打开时才取样场景。
const Palace := preload("res://scripts/core/palace_ui.gd")
const TITLES := ["技　能", "信　息", "地　图", "物　品"]
const DETAILS := ["四象　·　修习", "角色　·　部队　·　故交　·　行程", "天下　·　行旅", "行囊　·　身上装备"]
const AXES := [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]
const GOLD := Color("efc07a")
const PAPER := Color("fff0cc")
const SILK := Color("e1d6bc")
const BRONZE := Color("b89768")
const INK := Color("181713")
var selected := -1
var context := ""
var _t := 0.0
var _focus := [0.0, 0.0, 0.0, 0.0]
var _font: Font
var _k := 1.0
var _center := Vector2.ZERO
var _point := Vector2.ZERO
var _aim := Vector2.ZERO
var _veil: ShaderMaterial


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = Palace.font()
	var veil := ColorRect.new()
	veil.show_behind_parent = true
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/wheel_veil.gdshader")
	_veil = mat
	veil.material = mat
	add_child(veil)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)
	visibility_changed.connect(func(): set_process(visible and not Palace.reduced_motion))
	hide()


func open(heading: String) -> void:
	selected = -1
	_t = 1.0 if Palace.reduced_motion else 0.0
	_point = Vector2.ZERO
	_aim = Vector2.ZERO
	_veil.set_shader_parameter("progress",_t)
	_veil.set_shader_parameter("heading",_point)
	_focus.fill(0.0)
	context = heading
	show()
	queue_redraw()


func point_to(index: int) -> void:
	if index != selected:
		selected = index
		_aim = AXES[index] if index >= 0 and index < AXES.size() else Vector2.ZERO
		if Palace.reduced_motion:
			_point = _aim
			for j in 4:
				_focus[j] = 1.0 if j == index else 0.0
			_veil.set_shader_parameter("heading",_point)
		queue_redraw()


func _process(delta: float) -> void:
	if not visible:
		return
	var changed := _t < 1.0
	_t = minf(1.0, _t + delta * 4.55)
	if changed:
		_veil.set_shader_parameter("progress", 1.0 - pow(1.0 - _t, 3.0))
	if _point != _aim:
		_point = _point.lerp(_aim, 1.0-exp(-delta*18.0))
		if _point.distance_squared_to(_aim) < .0001:
			_point = _aim
		_veil.set_shader_parameter("heading",_point)
		changed = true
	for i in 4:
		var target := 1.0 if i == selected else 0.0
		if _focus[i] != target:
			_focus[i] = move_toward(_focus[i], target, delta * 8.0)
			changed = true
	if changed:
		queue_redraw()


func _text(caption: String, p: Vector2, px: float, tone: Color) -> void:
	var font_size := maxi(11, roundi(px * _k))
	var face := Palace.font("script") if px >= 24 else _font
	var w := face.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var origin := (_center + p * _k + Vector2(-w * 0.5, (face.get_ascent(font_size) - face.get_descent(font_size)) * 0.5)).round()
	draw_string(face, origin + Vector2(0, 2), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color("02080a99"))
	draw_string(face, origin, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, tone)


func _line(a: Vector2, b: Vector2, c: Color, w := 1.0) -> void:
	draw_line(a, b, c, w, true)


func _diamond(p: Vector2, r: float, c: Color) -> void:
	draw_colored_polygon(PackedVector2Array([p + Vector2.UP * r, p + Vector2.RIGHT * r,
			p + Vector2.DOWN * r, p + Vector2.LEFT * r]), c)


func _path(data: Array, color: Color, width := 1.7) -> void:
	var path := PackedVector2Array()
	for pos: Vector2 in data:
		path.append(pos)
	draw_polyline(path, color, width, true)


func _emblem(which: int, color: Color) -> void:
	match which:
		0:
			# 一弧星宿
			var stars := [Vector2(-20, 6),Vector2(-12,-7),Vector2(-2,0),Vector2(6,-13),Vector2(20,-6),Vector2(13,9),Vector2(0,14)]
			_path(stars, Color(color, 0.76), 1.3)
			for j in stars.size():
				draw_circle(stars[j], 3.1, INK)
				_diamond(stars[j], 4.0 if j in [1,3,5] else 2.7, color)
			_line(Vector2(-3,-15),Vector2(-3,-8),color)
			_line(Vector2(-6,-11.5),Vector2(0,-11.5),color)
		1:
			# 竹简与编绳
			for x in [-16,-8,0,8,16]:
				var y := -14.0 + absf(x) * 0.16
				draw_rect(Rect2(x - 2.7, y, 5.4, 28), color, false, 1.45, true)
			for y in [-7, 8]:
				_line(Vector2(-21,y),Vector2(21,y),color,1.6)
			_line(Vector2(18,10),Vector2(23,17),color,1.35)
		2:
			# 山形与地平线
			_path([Vector2(-23,11),Vector2(-11,-5),Vector2(-6,1),Vector2(3,-14),Vector2(18,9),Vector2(22,9)], color)
			_path([Vector2(-13,11),Vector2(3,-14),Vector2(6,0),Vector2(11,4)], color, 1.3)
			_line(Vector2(-24,14),Vector2(24,14),color,1.6)
			draw_arc(Vector2(-13,-9), 5, deg_to_rad(132), deg_to_rad(370), 20, color, 1.5, true)
		3:
			# 束口行囊
			_path([Vector2(-7,-9),Vector2(-13,-17),Vector2(-3,-14),Vector2(3,-17),Vector2(12,-16),
					Vector2(7,-9),Vector2(14,-3),Vector2(19,7),Vector2(16,14),Vector2(9,17),Vector2(-9,17),
					Vector2(-16,14),Vector2(-19,7),Vector2(-14,-3),Vector2(-7,-9)],color)
			_line(Vector2(-10,-8),Vector2(11,-8),color,2.4)
			_path([Vector2(-9,-7),Vector2(-4,0),Vector2(-4,4)],color,1.35)
			_path([Vector2(7,-7),Vector2(4,0),Vector2(8,5)],color,1.35)


func _dial() -> void:
	var center := Vector2.ZERO
	draw_circle(center, 78, Color("141514c0"), true, -1, true)
	for r in [32.0,38.0,69.0,77.0,98.0]:
		draw_arc(center, r, 0, TAU, 128, Color(BRONZE, 0.84 if r == 77 else 0.44), 1.0, true)
	for i in 64:
		var u := Vector2.RIGHT.rotated(TAU * i / 64.0)
		var major := i % 4 == 0
		_line(u * (84.0 if major else 91.0), u * 95, Color(BRONZE, 0.88 if major else 0.43), 1.25 if major else 0.9)
	for i in 4:
		var u: Vector2 = AXES[i]
		var v := u.orthogonal()
		var f: float = _focus[i]
		var a := u.angle()
		var color := BRONZE.lerp(GOLD, f)
		var end := 112.0 + 18.0 * f
		var front := u * end
		var right := v * (10.0 + 4.0 * f)
		var pts := PackedVector2Array([u * 41.0, u * 62.0 + right, front, u * 62.0 - right])
		draw_colored_polygon(pts, Color("2c302af2").lerp(Color("b24c2e"), f))
		draw_colored_polygon(PackedVector2Array([u * 41.0, u * 62.0 + right, front]), Color(color, 0.33 + 0.33 * f))
		_path([pts[0],pts[1],pts[2],pts[3],pts[0]],color,1.35)
		_line(u*66, front, color)
		_diamond(u * 62.0, 3.5, color)
		for side in [-1,1]:
			var slant := u.rotated(side * PI * 0.25)
			_line(slant * 39, slant * 60, Color(BRONZE,0.74))
			_diamond(slant * 65, 2.9, BRONZE)
		if f > 0.0:
			draw_arc(center, 101, a - 0.46 * f, a + 0.46 * f, 32, Color(GOLD,0.9 * f), 2.1, true)
			_path([front - u * 2 + v * 10, front + u * 7, front - u * 2 - v * 10], Color(GOLD,f), 1.8)
	_diamond(center, 31, Color("673527"))
	_diamond(center, 28.7, GOLD)
	_diamond(center, 27, Color("783724"))


func _draw() -> void:
	if size.x < 1 or size.y < 1:
		return
	_k = minf(size.x / 1000.0, size.y / 710.0)
	_center = (size * Vector2(0.5,0.49)).round()
	var opening := 1.0 - pow(1.0 - _t, 3.0)
	var travel := 1.0 - opening
	_center += _point * 3.5 * _k
	draw_set_transform(_center, -.34*travel, Vector2.ONE * _k * (.59+opening*.41))
	for i in 4:
		var u:Vector2 = AXES[i]
		var a:=u.angle()
		draw_arc(Vector2.ZERO,107.0+12.0*travel,a+.23,a+PI*.5-.23,26,Color(BRONZE,.47*opening),1.0,true)
		_diamond(u.rotated(PI*.25)*(107.0+12.0*travel),3.0,Color(GOLD,.7*opening))
	draw_set_transform(_center, 0.0, Vector2.ONE * _k * (0.55 + opening * 0.45))
	_dial()
	for i in 4:
		var f: float = _focus[i]
		var h := i % 2 == 1
		var u: Vector2 = AXES[i]
		var p: Vector2 = u * ((292.0 if h else 199.0) + 13.0*f - (66.0 if h else 41.0)*travel)
		var color := SILK.lerp(GOLD, f)
		color.a = clampf(opening*1.4,0.0,1.0)
		draw_set_transform(_center, 0.0, Vector2.ONE * _k)
		if h:
			var dist := lerpf(134.0,191.0,opening)
			_line(u*134, u*dist, Color(color,0.58*opening))
			_diamond(u*(dist+3), 2.5 + f, color)
		if f>.001:
			var accent := Color(GOLD,f*.87)
			for side: int in [-1,1]:
				var mark := p+Vector2(side*(88.0-16.0*f),5)
				_path([mark+Vector2(side*7,-6),mark,mark+Vector2(side*7,6)],accent,1.6)
				_diamond(mark+Vector2(side*13,0),2.7,accent)
		var y := p.y + 28
		for sign_ in [-1, 1]:
			_line(Vector2(p.x + sign_*6, y),Vector2(p.x + sign_*(46 + f*18),y),Color(color,0.6+0.4*f))
		_diamond(Vector2(p.x,y),3.2+f,color)
		draw_set_transform(_center + (p + Vector2(0,-33))*_k, 0.0, Vector2.ONE * _k * (1.0+0.12*f))
		_emblem(i,color)
		draw_set_transform(Vector2.ZERO)
		_text(TITLES[i], p + Vector2(0,6), 29.0+4.0*f, Color(SILK.lerp(PAPER,f),opening))
		_text(DETAILS[i], p + Vector2(0,48), 14.0, Color(Color("d5c8ae").lerp(GOLD, f),opening))
	_text("F",Vector2(0,-1),21,PAPER)
	_text(context, Vector2(0,-300), 15, Color("ded3b9"))
	var hint: String = "移动鼠标或按方向键选择" if selected < 0 else "松开 F 进入" + TITLES[selected].replace("　","")
	_text(hint + "　　　Esc 取消", Vector2(0,304), 16, SILK)

