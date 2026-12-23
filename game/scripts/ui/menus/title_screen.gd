extends Control
const Keys := preload("res://scripts/input/bindings.gd")
## 四地风物。保留启动方式、设置共享路径和主创署名。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Scape := preload("res://scripts/ui/menus/ink_landscape.gd")
const Choices := preload("res://scripts/ui/common/ink_choices.gd")
signal start_requested
signal load_requested
signal continue_requested
var has_saves := false
signal settings_requested
signal quit_requested

var nav: Choices
var _land: Scape
var _views: Control
var _modes: Array[Button] = []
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
	_place = Ink.label(_lettering, "天下之兵　｜　关中咸阳渭水之北", 18, Color("d1b789"), "script", HORIZONTAL_ALIGNMENT_CENTER)
	_build_nav()
	_keys = Ink.label(self, "", 15, Color("baa989"))
	_by = Ink.label(self, "该游戏由沙漠蝗虫牛闪闪倾情打造　｜　Godot 4.8", 14, Color("a99b83"), "body", HORIZONTAL_ALIGNMENT_RIGHT)
	_views = Control.new()
	_views.name = "Landscapes"
	_views.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_views)
	for i in Scape.VIEWS.size():
		var b := Ink.button(_views,"",18,"script")
		b.name = "Scene%d" % i
		b.pressed.connect(_set_scene.bind(i))
		b.add_theme_color_override("font_outline_color",Color("100f0de8"))
		b.add_theme_constant_override("outline_size",4)
		b.add_theme_color_override("font_hover_color",Ink.GOLD)
		_modes.append(b)
	_set_scene(0)
	for i in _modes.size():
		var b := _modes[i]
		b.focus_neighbor_top = b.get_path_to(_modes[posmod(i-1,_modes.size())])
		b.focus_neighbor_bottom = b.get_path_to(_modes[(i+1)%_modes.size()])
		b.focus_neighbor_left = b.get_path_to(nav.items[0])
	resized.connect(_arrange)
	visibility_changed.connect(_wake)
	_arrange()
	_wake()


func _build_nav() -> void:
	nav = Choices.new()
	_lettering.add_child(nav)
	var captions := ["新游戏", "载入游戏", "设　　置", "演武预览", "退出游戏"]
	var callbacks := [start_requested.emit, load_requested.emit, _settings, _preview, quit_requested.emit]
	if has_saves:
		captions.push_front("继续游戏")
		callbacks.push_front(continue_requested.emit)
	nav.populate(captions, callbacks)


func show_saves() -> void:
	for part in [_views, _lettering, _keys, _by]:
		part.hide()


func leave_saves(available: bool) -> void:
	if available != has_saves:
		has_saves = available
		nav.hide()
		nav.queue_free()
		_build_nav()
		for b in _modes:
			b.focus_neighbor_left = b.get_path_to(nav.items[0])
		_set_scene(_land.scene_index)
		_arrange()
	restore_focus()


func _set_scene(index: int) -> void:
	_land.select_scene(index)
	var selected := _land.scene_index
	_place.text = "天下之兵　｜　" + str(Scape.VIEWS[selected][1])
	for i in _modes.size():
		var b := _modes[i]
		b.text = ("◆  " if selected==i else "◇  ") + str(Scape.VIEWS[i][0])
		b.add_theme_color_override("font_color",Ink.PAPER if selected==i else Color("d0c1a4"))
	for item in nav.items:
		item.focus_neighbor_right = item.get_path_to(_modes[selected])


func _arrange() -> void:
	Ink.cancel(_lettering)
	_k = clampf(minf(size.x / 1280.0, size.y / 866.0), .48, 2.3)
	var k := _k
	var w := 452 * k
	var cx := clampf(size.x * .216, w * .53, size.x * .39)
	Ink.at(_lettering, cx - w * .5, size.y*.466 - 268*k, w, 565*k)
	_title.add_theme_font_size_override("font_size", roundi(160*k))
	Ink.at(_title, -10*k, -5*k, w, 178*k)
	_place.add_theme_font_size_override("font_size", maxi(13,roundi(18*k)))
	Ink.at(_place, 0, 166*k, w, 40*k)
	Ink.at(nav, 42*k, 251*k, w-84*k, 248*k)
	nav.layout((51 if has_saves else 56)*k, maxi(18,roundi(29*k)))
	_lettering.queue_redraw()
	var opt := clampf(k,.78,1.86)
	var step := 43.0*opt
	Ink.at(_views,size.x-147*opt,size.y*.48-step*_modes.size()*.5,122*opt,step*_modes.size())
	for i in _modes.size():
		Ink.at(_modes[i],0,step*i,116*opt,step)
		_modes[i].add_theme_font_size_override("font_size",maxi(15,roundi(19*opt)))
	var small := size.x < 960
	var gap := maxf(18.0, size.x * .037)
	var h := roundf(clampf(24*k, 23, 42))
	_keys.add_theme_font_size_override("font_size", maxi(12,roundi(15*k)))
	_by.add_theme_font_size_override("font_size", maxi(11,roundi(13*k)))
	Ink.at(_keys, gap, size.y - gap * .58 - h * (2 if small else 1), size.x - 2*gap, h)
	_by.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if small else HORIZONTAL_ALIGNMENT_RIGHT
	Ink.at(_by, gap, size.y - gap * .58 - h, size.x - 2*gap, h)


func refresh_keys() -> void:
	if is_instance_valid(_keys):
		_keys.text = "%s  互动　　　　长按 %s  轮盘　　　　城内短按 %s  城务" % [Keys.caption("interact"),Keys.caption("wheel"),Keys.caption("wheel")]


func _wake() -> void:
	refresh_keys()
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
	var script := load("res://scripts/ui/character/practice_gallery.gd") as GDScript
	if not script or not script.can_instantiate():
		return
	_gallery = script.new()
	_cover(true)
	_gallery.closed.connect(_leave_preview)
	add_child(_gallery)


func _cover(active: bool) -> void:
	# 隔离菜单焦点，不在遮住的标题页继续刷新视差。
	for pane in [_lettering, _land, _keys, _by, _views]:
		pane.visible = not active


func _leave_preview() -> void:
	_gallery = null
	restore_focus()


func restore_focus() -> void:
	if is_instance_valid(_gallery):
		return
	_cover(false)
	refresh_keys()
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
