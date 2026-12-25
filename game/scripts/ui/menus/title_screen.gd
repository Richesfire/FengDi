extends Control
## 实景主页。保留启动方式、设置共享路径和主创署名。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Scape := preload("res://scripts/ui/menus/title_vistas.gd")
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
var _splash: Control
var _intro: Tween
var _by: Label
var _k := 1.0
var _gallery: Control
var _shade: ShaderMaterial
var _tab: Control
var _drawer := 0.0
var _keyboard := false
var _edge := 0.0


func _ready() -> void:
	Ink.fill(self)
	mouse_filter = MOUSE_FILTER_STOP
	clip_contents = true
	var base := ColorRect.new()
	base.color = Color("151d1e")
	base.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(base)
	Ink.fill(base)
	_land = Scape.new()
	add_child(_land)
	var shade := ColorRect.new()
	_shade = ShaderMaterial.new()
	_shade.shader = preload("res://scenes/showcase/letter_shade.gdshader")
	shade.material = _shade
	shade.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(shade)
	Ink.fill(shade)
	_lettering = Control.new()
	_lettering.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_lettering)
	_build_nav()
	_by = Ink.label(self, "沙漠蝗虫牛闪闪　制", 14, Color("a99b83"), "body", HORIZONTAL_ALIGNMENT_RIGHT)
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
		b.focus_entered.connect(_side_focus.bind(i))
	_tab = Control.new()
	_tab.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_tab)
	_tab.draw.connect(_draw_tab)
	_land.glance.connect(_glance)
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
	nav.title_style = true
	_lettering.add_child(nav)
	var captions := ["新游戏", "载入游戏", "设置", "演武预览", "退出游戏"]
	var callbacks := [start_requested.emit, load_requested.emit, _settings, _preview, quit_requested.emit]
	if has_saves:
		captions.push_front("继续游戏")
		callbacks.push_front(continue_requested.emit)
	nav.populate(captions, callbacks)
	for button in nav.items:
		button.focus_entered.connect(_main_focus)
		button.add_theme_color_override("font_color",Color("e4dbc8"))
		button.add_theme_color_override("font_focus_color",Color("ffe3a2"))
		button.add_theme_color_override("font_hover_color",Color("ffe3a2"))
		button.add_theme_constant_override("outline_size",0)


func show_saves() -> void:
	_land.hold(true)
	for part in [_views, _lettering, _by, _tab]:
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
	for i in _modes.size():
		var b := _modes[i]
		b.text = ("◆  " if selected==i else "◇  ") + str(Scape.VIEWS[i][0])
		b.add_theme_color_override("font_color",Ink.GOLD if selected==i else Ink.TEXT)
	for item in nav.items:
		item.focus_neighbor_right = item.get_path_to(_modes[selected])


func _arrange() -> void:
	Ink.cancel(_lettering)
	_k = clampf(minf(size.x / 1280.0, size.y / 866.0), .48, 2.3)
	var k := _k
	# 五、六项菜单共用左下基线，增减继续游戏时末项不跳动。
	var step_y := maxf(28.,57*k)
	var height := step_y*nav.items.size()
	var left := clampf(size.x*49./1600.,20*k,68*k)
	var top := maxf(8.,size.y-height-clampf(size.y*.068,22.,84.*k))
	Ink.at(_lettering,left,roundf(top),260*k,height)
	Ink.at(nav,0,0,260*k,height)
	nav.layout(step_y,maxi(17,roundi(29*k)))
	var opt := clampf(k,.79,1.86)
	var step := 47.*opt
	Ink.at(_views,0.,size.y*.5-step*_modes.size()*.5,159*opt,step*_modes.size())
	Ink.at(_tab,size.x-45*opt,size.y*.5-70*opt,43*opt,140*opt)
	_tab.queue_redraw()
	for i in _modes.size():
		Ink.at(_modes[i],0,step*i,148*opt,step)
		_modes[i].add_theme_font_size_override("font_size",maxi(15,roundi(19*opt)))
	_drawer_pose()
	var gap := maxf(18.0, size.x * .037)
	var h := roundf(clampf(24*k, 23, 42))
	_by.add_theme_font_size_override("font_size", maxi(11,roundi(13*k)))
	Ink.at(_by, gap, size.y - gap * .58 - h, size.x - 2*gap, h)


func _wake() -> void:
	if not is_visible_in_tree():
		Ink.cancel(_lettering)
		return
	nav.restore_focus.call_deferred()
	Ink.show_in(_lettering,Vector2(-25*_k,0),.43)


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
	for pane in [_lettering, _land, _by, _views, _tab]:
		pane.visible = not active


func _leave_preview() -> void:
	_gallery = null
	restore_focus()


func restore_focus() -> void:
	if is_instance_valid(_gallery):
		return
	_cover(false)
	nav.restore_focus()
	_land.hold(false)


func play_intro(cover: Control) -> void:
	# 沿用加载时的原节点，只淡出一次，不重复播放或额外等待。
	_splash = cover
	add_child(_splash)
	Ink.fill(_splash)
	_enter_home()


func _enter_home() -> void:
	_lettering.show()
	_views.show()
	if Ink.reduced_motion:
		_finish_intro()
		return
	Ink.show_in(_lettering,Vector2(-22*_k,0),.38)
	var fade := create_tween()
	_intro = fade
	fade.tween_property(_splash,"modulate:a",0.,.44)
	fade.tween_callback(_finish_intro)


func _finish_intro() -> void:
	if not is_instance_valid(_splash): return
	_splash.hide()
	_splash.queue_free()
	_splash = null
	_lettering.show()
	_views.show()
	nav.restore_focus()


func _draw_tab() -> void:
	var c := _tab
	var k := c.size.x/43.
	var mid := c.size*.5
	for sign_ in [-1.,1.]:
		c.draw_line(mid+Vector2(0,14*sign_)*k,mid+Vector2(0,56*sign_)*k,Color(Ink.GOLD,.7),1.,true)
	Ink.diamond(c,mid,10*k,Color("181c1eaa"))
	Ink.diamond(c,mid,10*k,Ink.GOLD,true)
	Ink.diamond(c,mid,3*k,Ink.PAPER)


func _glance(value:float) -> void:
	_edge = value
	_drawer_pose()


func _side_focus(index: int) -> void:
	_keyboard = true
	_modes[index].focus_neighbor_left = _modes[index].get_path_to(nav.items[nav.current])
	_drawer_pose()


func _main_focus() -> void:
	_keyboard = false
	if _tab:
		_drawer_pose()


func _input(event:InputEvent) -> void:
	if is_instance_valid(_splash) and is_visible_in_tree():
		if event.is_pressed() and not event.is_echo() and (event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton):
			if _intro: _intro.kill()
			_finish_intro()
		get_viewport().set_input_as_handled()
		return
	if not is_visible_in_tree() or not _views.visible:
		return
	if event is InputEventMouseMotion:
		if _keyboard and event.position.x < size.x - _views.size.x - 26.:
			nav.restore_focus()
	elif event.is_action_pressed("ui_left") and _keyboard:
		nav.restore_focus()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_right") and not _keyboard:
		_modes[_land.scene_index].grab_focus()
		get_viewport().set_input_as_handled()


func _drawer_pose() -> void:
	_drawer = 1. if _keyboard else smoothstep(.045,.42,_edge)
	if Ink.reduced_motion:
		_drawer = float(_keyboard or _edge > .1)
	_views.position.x = roundf(size.x+6.-(_views.size.x+18.)*_drawer)
	_views.modulate.a = _drawer
	_tab.modulate.a = 1.-_drawer
	_shade.set_shader_parameter("reveal",_drawer)
