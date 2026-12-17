extends Control
## 关中日暮。保留启动方式、设置共享路径和主创署名。
const Ink := preload("res://scripts/core/palace_ui.gd")
const Scape := preload("res://scripts/core/ink_landscape.gd")
const Choices := preload("res://scripts/core/ink_choices.gd")
signal start_requested
signal settings_requested
signal quit_requested

var nav: Choices
var _land: Scape
var _lettering: Control
var _title: Label
var _place: Label
var _by: Label
var _keys: Label
var _k := 1.0
var _fade := 0.0
var _entry: Tween
var _gallery: Control


func _ready() -> void:
	Ink.fill(self)
	mouse_filter = MOUSE_FILTER_STOP
	_land = Scape.new()
	add_child(_land)
	_lettering = Control.new()
	_lettering.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_lettering)
	_lettering.draw.connect(_ornament)
	_title = Ink.label(_lettering, "锋镝", 156, Color("f4deb6"), "title", HORIZONTAL_ALIGNMENT_CENTER)
	_title.add_theme_color_override("font_shadow_color",Color("090a08b5"))
	_title.add_theme_constant_override("shadow_offset_x",2)
	_title.add_theme_constant_override("shadow_offset_y",5)
	_place = Ink.label(_lettering, "天下之兵　｜　渭水之北，关中咸阳", 18, Color("d1b789"), "script", HORIZONTAL_ALIGNMENT_CENTER)
	nav = Choices.new()
	_lettering.add_child(nav)
	nav.populate(["开始游戏", "设　　置", "演武预览", "退出游戏"], [start_requested.emit, _settings, _preview, quit_requested.emit])
	_keys = Ink.label(self, "WASD  行走　　　　长按 F  轮盘　　　　进城 Tab  城镇事务", 15, Color("baa989"))
	_by = Ink.label(self, "该游戏由沙漠蝗虫牛闪闪倾情打造　｜　Godot 4.7", 14, Color("a99b83"), "body", HORIZONTAL_ALIGNMENT_RIGHT)
	resized.connect(_arrange)
	visibility_changed.connect(_wake)
	_arrange()
	_wake()


func _arrange() -> void:
	Ink.cancel(_lettering)
	_k = clampf(minf(size.x / 1280.0, size.y / 866.0), .48, 2.3)
	var k := _k
	var w := 452 * k
	var cx := clampf(size.x * .216, w * .53, size.x * .39)
	Ink.at(_lettering, cx - w * .5, size.y*.466 - 242*k, w, 505*k)
	_title.add_theme_font_size_override("font_size", roundi(160*k))
	Ink.at(_title, -10*k, -5*k, w, 178*k)
	_place.add_theme_font_size_override("font_size", maxi(13,roundi(18*k)))
	Ink.at(_place, 0, 166*k, w, 40*k)
	Ink.at(nav, 42*k, 251*k, w-84*k, 248*k)
	nav.layout(57*k, maxi(18,roundi(30*k)))
	_lettering.queue_redraw()
	var small := size.x < 960
	var gap := maxf(18.0, size.x * .037)
	var h := roundf(clampf(24*k, 23, 42))
	_keys.add_theme_font_size_override("font_size", maxi(12,roundi(15*k)))
	_by.add_theme_font_size_override("font_size", maxi(11,roundi(13*k)))
	Ink.at(_keys, gap, size.y - gap * .58 - h * (2 if small else 1), size.x - 2*gap, h)
	_by.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if small else HORIZONTAL_ALIGNMENT_RIGHT
	Ink.at(_by, gap, size.y - gap * .58 - h, size.x - 2*gap, h)


func _wake() -> void:
	if not is_visible_in_tree():
		Ink.cancel(_lettering)
		return
	nav.restore_focus.call_deferred()
	Ink.show_in(_lettering,Vector2(-25*_k,0),.43)
	if _entry:
		_entry.kill()
	if Ink.reduced_motion:
		_reveal(1.0)
		return
	_entry=create_tween()
	_entry.tween_method(_reveal, 0.0, 1.0, .48).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _settings() -> void:
	_cover(true)
	settings_requested.emit()


func _preview() -> void:
	if is_instance_valid(_gallery):
		return
	var script := load("res://scripts/core/practice_gallery.gd") as GDScript
	if not script or not script.can_instantiate():
		return
	_gallery = script.new()
	_cover(true)
	_gallery.closed.connect(_leave_preview)
	add_child(_gallery)


func _cover(active: bool) -> void:
	# 隔离菜单焦点，不在遮住的标题页继续刷新视差。
	for pane in [_lettering, _land, _keys, _by]:
		pane.visible = not active


func _leave_preview() -> void:
	_gallery = null
	restore_focus()


func restore_focus() -> void:
	if is_instance_valid(_gallery):
		return
	_cover(false)
	nav.restore_focus()
	_land._wake()


func _reveal(v: float) -> void:
	_fade = v
	_lettering.queue_redraw()


func _ornament() -> void:
	var c := _lettering
	var k := _k
	var x := c.size.x * .5
	var y := 226*k
	for sg in [-1,1]:
		var start := Vector2(x+sg*15*k,y)
		var end := start + Vector2(sg*148*k*_fade,0)
		c.draw_line(start,end, Color(Ink.BRASS,.69),1,true)
		Ink.diamond(c,end,2.7*k,Ink.BRASS)
	Ink.diamond(c,Vector2(x,y),8.2*k,Ink.GOLD,true)
	Ink.diamond(c,Vector2(x,y),3.35*k,Ink.GOLD)
	# 朱文小印
	var seal := Vector2(x+157*k,62*k)
	c.draw_rect(Rect2(seal,Vector2(27,51)*k), Color("a2422c"))
	c.draw_rect(Rect2(seal+Vector2(2,2)*k,Vector2(23,47)*k), Color("f9d19d"), false, 1.0)
	Ink.text(c,"秦",seal+Vector2(0,15*k),18*k,Color("ffe0ac"),"script",HORIZONTAL_ALIGNMENT_CENTER,27*k)
	Ink.text(c,"末",seal+Vector2(0,35*k),18*k,Color("ffe0ac"),"script",HORIZONTAL_ALIGNMENT_CENTER,27*k)

