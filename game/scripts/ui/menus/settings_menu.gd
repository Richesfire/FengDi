extends Control
const Keys := preload("res://scripts/input/bindings.gd")
## 全屏设置共用一份状态。鼠标、键盘和手柄均可操作，退出时写入原配置。
signal closed
signal environment_changed(level: int)
signal preview_requested(id: String)
signal volume_changed(key: String)
const Music := preload("res://scripts/audio/music_catalog.gd")
const WorldSky := preload("res://scripts/world/world_sky.gd")
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Scape := preload("res://scripts/ui/menus/ink_landscape.gd")
const OptionRow := preload("res://scripts/ui/common/palace_option.gd")
const CFG_PATH := "user://settings.cfg"
const KeyPanel := preload("res://scripts/ui/menus/key_panel.gd")
const TABS := ["显示", "画面", "音频", "操作", "按键操作"]
const TAB_HINTS := ["显示方式与性能", "视野与环境画质", "声音与音乐", "镜头与菜单","按键操作"]
const SPECS := [
	[
		{"key":"fullscreen","label":"显示模式","choices":[false,true],"labels":["窗口","全屏"],"hint":"选择窗口或全屏显示。切换后立即生效，界面会跟随屏幕尺寸重新排布。"},
		{"key":"vsync","label":"垂直同步","choices":[false,true],"labels":["关闭","开启"],"hint":"让画面更新与显示器刷新同步，减少转动视角时的画面撕裂。"},
		{"key":"fps_cap","label":"帧率上限","choices":[0,60,90,120,144],"labels":["不限","60 帧","90 帧","120 帧","144 帧"],"hint":"限制每秒绘制的画面数。降低上限可减少显卡负载与发热。"},
		{"key":"render_scale","label":"渲染比例","min":.5,"max":1.0,"step":.05,"unit":"%","hint":"降低三维场景的绘制分辨率可提高帧率。菜单和文字仍按屏幕分辨率显示。"}
	],
	[
		{"key":"fov","label":"视野范围","min":55.0,"max":95.0,"step":1.0,"unit":"°","hint":"调整镜头能看见的范围。视野越广，两侧能看到的场景越多，远处的目标也会显得更小。"},
		{"key":"auto_exposure","label":"自动曝光","choices":[false,true],"labels":["关闭","开启"],"hint":"在背光处、阴影下和开阔地之间移动时，镜头逐渐适应环境明暗。关闭后使用固定曝光。"},
		{"key":"environment_detail","label":"环境品质","choices":[0,1,2],"labels":["流畅","均衡","精细"],"hint":"流畅模式简化云层、地表、水面倒影和阴影。均衡模式保留更多细节。精细模式让远处的树木和屋檐也能投下柔和的影子。"},
		{"key":"edge_filter","label":"抗锯齿","choices":[0,1,2],"labels":["关闭","FXAA","SMAA"],"hint":"平滑屋檐、树枝和兵刃的边缘。FXAA 耗费较低，SMAA 能保留更多纹理细节。"}
	],
	[
		{"key":"master_volume","label":"主音量","min":0.0,"max":1.0,"step":.05,"unit":"%","hint":"同时控制所有游戏声音。调到零时静音。"},
		{"key":"music_volume","label":"音乐音量","min":0.0,"max":1.0,"step":.05,"unit":"%","hint":"单独调整背景音乐，不影响交谈、脚步和兵器声。"},
		{"key":"effects_volume","label":"音效音量","min":0.0,"max":1.0,"step":.05,"unit":"%","hint":"调整脚步、马蹄、兵器、交易和界面操作的声音。"},
		{"key":"ambience_volume","label":"环境音量","min":0.0,"max":1.0,"step":.05,"unit":"%","hint":"调整风声、林间鸟鸣、夜虫、流水和城镇街声。"},
		{"key":"music_spacing","label":"探索曲间隔","choices":[0,1,2],"labels":["连续播放","约一分钟","约两分钟"],"hint":"调整探索与城镇曲目之间的留白。主菜单和交战时的音乐始终连续播放。"},
		{"key":"music_preview","label":"曲目试听","hint":"左右选择乐曲。切换分类或退出设置时，接着播放原来的音乐。"}
	],
	[
		{"key":"mouse_sens","label":"鼠标灵敏度","min":.2,"max":3.0,"step":.05,"hint":"调整转动视角时的跟随速度。数值越大，同样的鼠标位移转过的角度越大。"},
		{"key":"invert_y","label":"反转上下视角","choices":[false,true],"labels":["关闭","开启"],"hint":"开启后向前移动鼠标会让镜头向下看。"},
		{"key":"marker_opacity","label":"友军旗标不透明度","min":0.0,"max":1.0,"step":.05,"unit":"%","hint":"控制直属和盟军头顶的旗徽，调至零可完全隐藏。城内姓名另由按键控制。"},
		{"key":"less_motion","label":"减少动效","choices":[false,true],"labels":["关闭","开启"],"hint":"关闭界面滑动、渐变、背景视差和轮盘展开。不会改变战斗速度或操作时机。"}
	]
]
var marker_opacity := .78
var _binding: KeyPanel
var fullscreen := false
var vsync := true
var fps_cap := 0
var auto_exposure := true
var environment_detail := 1
var edge_filter := 2
var render_scale := 1.0
var fov := 75.0
var mouse_sens := 1.0
var invert_y := false
var master_volume := .8
var music_volume := .8
var effects_volume := .85
var ambience_volume := .7
var music_spacing := 1
var music_preview := ""
var _now_playing: Label
var less_motion := false
var _built := false
var _player: Node
var _tab := 0
var _selected := 0
var _tabs: Array[Button] = []
var _rows: Array[OptionRow] = []
var _land: Scape
var _page: Control
var _body: Control
var _title: Label
var _section: Label
var _tag: Label
var _help: Label
var _help_head: Label
var _tips: Label
var _default: Button
var _back: Button
var _k := 1.0
var _bounds := Rect2()
var _divide := 0.0
var _line_y := 0.0
var _tab_y := 0.0
var _tab_h := 0.0
var _cursor := 0.0
var _tab_anim: Tween
var _return_focus: Control


func setup(player_ref: Node) -> void:
	_player = player_ref
	if not _built:
		add_to_group(&"player_view_settings")
		_build()
		_built = true
		load_cfg()
		_build_rows()
	apply_all()


func _build() -> void:
	Ink.fill(self)
	mouse_filter = MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	hide()
	_land = Scape.new()
	_land.quiet = true
	add_child(_land)
	_land.modulate = Color("837565")
	var black := ColorRect.new()
	black.name = "InkVeil"
	black.color = Color("0f1314ce")
	black.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(black)
	Ink.fill(black)
	_page = Control.new()
	_page.name = "SettingsSurface"
	_page.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_page)
	Ink.fill(_page)
	_page.draw.connect(_guides)
	_title = Ink.label(_page,"设　置",52,Ink.PAPER,"script")
	_tag = Ink.label(_page,"锋　镝",20,Ink.BRASS,"script",HORIZONTAL_ALIGNMENT_RIGHT)
	for i in TABS.size():
		var b := Ink.button(_page,TABS[i] if i==4 else TABS[i].left(1)+"　"+TABS[i].right(1),30,"script")
		b.name = "Section%d" % i
		b.pressed.connect(_choose_tab.bind(i,true))
		b.focus_entered.connect(_choose_tab.bind(i,false))
		b.mouse_entered.connect(_hover_tab.bind(i))
		b.mouse_exited.connect(_page.queue_redraw)
		_tabs.append(b)
	_body = Control.new()
	_body.name = "Options"
	_body.mouse_filter = MOUSE_FILTER_IGNORE
	_page.add_child(_body)
	_binding = KeyPanel.new()
	_binding.name = "KeyPanel"
	_body.add_child(_binding)
	_section = Ink.label(_body,"",31,Ink.GOLD,"script")
	_now_playing = Ink.label(_body,"",18,Ink.MUTED,"body",HORIZONTAL_ALIGNMENT_RIGHT)
	_help_head = Ink.label(_body,"",18,Ink.GOLD)
	_help = Ink.label(_body,"",17,Ink.TEXT)
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_tips = Ink.label(_page,"↑ ↓  选择　　　← →  调整",16,Ink.MUTED)
	_default = Ink.button(_page, "恢复默认", 18)
	_back = Ink.button(_page, "Esc　返回", 19)
	_default.pressed.connect(_reset_defaults)
	_back.pressed.connect(close)
	visibility_changed.connect(_wake)
	resized.connect(_arrange)


func open() -> void:
	_return_focus = get_viewport().gui_get_focus_owner()
	if _return_focus and not is_ancestor_of(_return_focus):
		_return_focus.release_focus()
	if visible:
		_wake()
	else:
		show()


func close() -> void:
	if not visible:
		return
	clear_preview()
	save_cfg()
	hide()
	closed.emit()
	if is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		_return_focus.grab_focus()
	_return_focus = null


func _wake() -> void:
	if not _built:
		return
	if not visible:
		clear_preview()
		Ink.cancel(_body)
		return
	_arrange()
	_cursor = float(_tab)
	_inspect(_selected)
	Ink.show_in(_body, Vector2(29*_k,0),.225)
	_page.queue_redraw()
	_focus_first.call_deferred()


func _focus_first() -> void:
	if _tab == 4 and is_visible_in_tree():
		_binding.first().grab_focus()
	elif is_visible_in_tree() and not _rows.is_empty():
		_rows[clampi(_selected,0,_rows.size()-1)].grab_focus()


func _hover_tab(_idx: int) -> void:
	_page.queue_redraw()


func _choose_tab(idx: int, focus_row: bool) -> void:
	if _tab != idx:
		clear_preview()
		var dir := 1 if idx>_tab else -1
		_tab=idx
		_selected=0
		_build_rows()
		if _tab_anim:
			_tab_anim.kill()
		if less_motion:
			_set_cursor(float(idx))
		else:
			_tab_anim=create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			_tab_anim.tween_method(_set_cursor,_cursor,float(idx),.165).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		Ink.show_in(_body,Vector2(0,dir*13*_k),.16)
	if focus_row:
		_focus_first()


func _set_cursor(value: float) -> void:
	_cursor = value
	_page.queue_redraw()


func _build_rows() -> void:
	Ink.cancel(_body)
	_now_playing.visible = _tab == 2
	for row in _rows:
		_body.remove_child(row)
		row.queue_free()
	_rows.clear()
	_binding.visible = _tab == 4
	_help_head.visible = _tab != 4
	_help.visible = _tab != 4
	_default.text = "恢复默认键位" if _tab==4 else "恢复默认"
	if _tab == 4:
		_binding.show_group(_binding.group)
	for spec: Dictionary in ([] if _tab==4 else SPECS[_tab]):
		var row := OptionRow.new()
		_body.add_child(row)
		row.setup(Music.preview_spec(spec) if spec.key == "music_preview" else spec, get(spec.key))
		row.inspected.connect(_inspect.bind(_rows.size()))
		row.adjusted.connect(_change.bind(spec.key))
		_rows.append(row)
	for i in _tabs.size():
		_tabs[i].add_theme_color_override("font_color", Ink.PAPER if i==_tab else Ink.MUTED)
		_tabs[i].focus_neighbor_top = _tabs[i].get_path_to(_tabs[posmod(i-1,_tabs.size())])
		_tabs[i].focus_neighbor_bottom = _tabs[i].get_path_to(_tabs[(i+1)%_tabs.size()])
		_tabs[i].focus_neighbor_right = _tabs[i].get_path_to(_binding.first() if _tab == 4 else _rows[0])
	for i in _rows.size():
		var row := _rows[i]
		row.focus_neighbor_top = row.get_path_to(_tabs[_tab] if i==0 else _rows[i-1])
		row.focus_neighbor_bottom = row.get_path_to(_rows[i+1] if i+1<_rows.size() else _back)
	_default.focus_neighbor_top = _default.get_path_to(_binding.first() if _tab == 4 else _rows[-1])
	_back.focus_neighbor_top = _back.get_path_to(_binding.first() if _tab == 4 else _rows[-1])
	_default.focus_neighbor_right = _default.get_path_to(_back)
	_back.focus_neighbor_left = _back.get_path_to(_default)
	_section.text = TAB_HINTS[_tab]
	_arrange()
	_inspect(0)


func _inspect(idx: int) -> void:
	if idx < 0 or idx >= _rows.size():
		return
	_selected=idx
	for i in _rows.size():
		_rows[i].illuminate(i==idx)
	_help_head.text = SPECS[_tab][idx].label
	_help.text = SPECS[_tab][idx].hint
	if SPECS[_tab][idx].key == "music_preview" and Music.TRACKS.has(music_preview):
		_help_head.text = "《%s》　·　%s" % Music.TRACKS[music_preview]
	_page.queue_redraw()


func show_music(id: String) -> void:
	_now_playing.text = "正在播放　《%s》" % Music.TRACKS[id][0] if Music.TRACKS.has(id) else ""


func clear_preview() -> void:
	if music_preview == "":
		return
	if _tab == 2 and _rows[-1].value != "":
		_rows[-1]._set_value("", true)
	else:
		music_preview = ""
		preview_requested.emit("")


func _change(next: Variant, key: String) -> void:
	set(key, next)
	match key:
		"master_volume", "music_volume", "effects_volume", "ambience_volume":
			_apply_audio()
			volume_changed.emit(key)
		"music_spacing": pass
		"music_preview":
			_inspect(_selected)
			preview_requested.emit(music_preview)
		"fov", "invert_y", "mouse_sens": _apply_gameplay()
		"marker_opacity": Keys.marker_opacity = marker_opacity
		"less_motion":
			Ink.reduced_motion = less_motion
			if less_motion:
				Ink.cancel(_body)
		"auto_exposure": _apply_auto_exposure()
		"environment_detail", "edge_filter": _apply_quality()
		_: _apply_display()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if _tab==4 and _binding.capture(event):
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_RIGHT):
		get_viewport().set_input_as_handled()
		close()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_PAGEUP,KEY_PAGEDOWN]:
			_choose_tab(posmod(_tab+(-1 if event.keycode==KEY_PAGEUP else 1),TABS.size()),true)
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_TAB:
			var owner := get_viewport().gui_get_focus_owner()
			if owner is Button and owner in _tabs:
				_focus_first()
			else:
				_tabs[_tab].grab_focus()
			get_viewport().set_input_as_handled()


func _arrange() -> void:
	if not _built or size.x < 1 or size.y < 1:
		return
	Ink.cancel(_body)
	var w:=size.x
	var h:=size.y
	_k = clampf(minf(w/1440.0,h/850.0),.57,2.45)
	var k:=_k
	var x:=roundf(w*.083)
	var y:=roundf(h*.078)
	_bounds=Rect2(x,y,w-2*x,h-y*2)
	_divide=roundf(x+_bounds.size.x*.235)
	_line_y=roundf(h*.181)
	var foot:=roundf(h*.868)
	_tab_y=roundf(h*.267)
	_tab_h=minf(h*.098,92*k)
	var ht:=_line_y-y
	_title.add_theme_font_size_override("font_size",roundi(52*k))
	Ink.at(_title,x+3*k,y-9*k,246*k,ht)
	_tag.add_theme_font_size_override("font_size",maxi(14,roundi(24*k)))
	Ink.at(_tag,w-x-210*k,y-5*k,210*k,ht)
	for i in _tabs.size():
		var b:=_tabs[i]
		b.add_theme_font_size_override("font_size",maxi(17,roundi(29*k)))
		Ink.at(b,x+3*k,_tab_y+i*_tab_h,_divide-x-20*k,_tab_h)
	var gutter:=maxf(18.,w*.046)
	var left:=_divide+gutter
	var bw:=roundf(w-x-left)
	Ink.at(_body,left,_line_y+19*k,bw,foot-_line_y-28*k)
	_section.add_theme_font_size_override("font_size",maxi(18,roundi(30*k)))
	Ink.at(_section,0,0,bw,54*k)
	_now_playing.add_theme_font_size_override("font_size",maxi(12,roundi(18*k)))
	Ink.at(_now_playing,bw*.4,0,bw*.6,54*k)
	Ink.at(_binding,0,55*k,bw,_body.size.y-55*k)
	_binding.layout(k)
	var rh:=minf(78*k,h*.085)
	if _rows.size() >= 6:
		rh = minf(rh, (_body.size.y-210*k)/_rows.size())
	for i in _rows.size():
		var row:=_rows[i]
		row.k=k
		Ink.at(row,0,69*k+rh*i,bw,rh)
		row.queue_redraw()
	var note_y:=maxf(72*k+rh*_rows.size()+19*k,foot-_body.position.y-140*k)
	_help_head.add_theme_font_size_override("font_size",maxi(14,roundi(19*k)))
	Ink.at(_help_head,0,note_y,bw,32*k)
	_help.add_theme_font_size_override("font_size",maxi(13,roundi(17*k)))
	Ink.at(_help,0,note_y+42*k,bw,82*k)
	var cy:=foot+(.946*h-foot)*.61
	var bh:=maxf(34,48*k)
	_tips.add_theme_font_size_override("font_size",maxi(12,roundi(16*k)))
	_tips.text = "Tab  分类　　　↑ ↓  选择　　　← →  调整" if w>750 else "Tab  分类　　← →  调整"
	Ink.at(_tips,x,cy-bh*.5,w*.48,bh)
	if _tab == 4:
		_tips.text = "选中按键后按新键　　Esc 取消"
	_default.add_theme_font_size_override("font_size",maxi(14,roundi(18*k)))
	_back.add_theme_font_size_override("font_size",maxi(14,roundi(19*k)))
	Ink.at(_default,w-x-350*k,cy-bh*.5,167*k,bh)
	Ink.at(_back,w-x-145*k,cy-bh*.5,145*k,bh)
	_page.queue_redraw()


func _guides() -> void:
	if _bounds.size.x <= 1:
		return
	var x:=_bounds.position.x
	var right:=_bounds.end.x
	var foot:=roundf(size.y*.868)
	var c:=_page
	var k:=_k
	Ink.rule(c, Vector2(x,_line_y),Vector2(right,_line_y))
	Ink.rule(c, Vector2(x,foot),Vector2(right,foot))
	c.draw_line(Vector2(_divide,_line_y+12*k),Vector2(_divide,foot-12*k),Ink.RULE,1,true)
	for at in [_line_y,foot]:
		Ink.diamond(c,Vector2(_divide,at),6.5*k,Ink.BRASS,true)
		Ink.diamond(c,Vector2(_divide,at),2.9*k,Ink.GOLD)
	var cy:=_tab_y+(_cursor+.5)*_tab_h
	var cursor:=Vector2(_divide,cy)
	Ink.wash(c,Rect2(x,cy-.421*_tab_h,_divide-x,.842*_tab_h),Color("b587482f"),.5)
	Ink.diamond(c,cursor,10*k,Ink.DARK)
	Ink.diamond(c,cursor,9*k,Ink.GOLD,true)
	Ink.diamond(c,cursor,4*k,Ink.SEAL)
	var tip:=Vector2(x+19*k,cy)
	c.draw_polyline(PackedVector2Array([tip-Vector2(8,7)*k,tip,tip-Vector2(8,-7)*k]),Ink.GOLD,1.8*k,true)
	c.draw_line(tip-Vector2(18*k,0),tip,Ink.BRASS,1,true)
	var hintpos:=Vector2(_body.position.x-16*k, _body.position.y + _help_head.position.y + _help_head.size.y*.5)
	if _tab!=4:
		Ink.diamond(c,hintpos,maxf(2.5,4*k),Ink.BRASS)
	var v:=Vector2(_back.position.x-17*k,_back.position.y+_back.size.y*.5)
	c.draw_line(v-Vector2(0,10*k), v+Vector2(0,10*k), Ink.RULE,1,true)


func apply_all() -> void:
	Keys.marker_opacity = marker_opacity
	Ink.reduced_motion = less_motion
	_apply_display()
	_apply_gameplay()
	_apply_audio()


func _apply_display() -> void:
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	var current := DisplayServer.window_get_mode()
	if (fullscreen and current not in [DisplayServer.WINDOW_MODE_FULLSCREEN,DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]) or (not fullscreen and current in [DisplayServer.WINDOW_MODE_FULLSCREEN,DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]):
		DisplayServer.window_set_mode(mode)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = fps_cap
	_apply_auto_exposure()
	_apply_quality()
	var vp := get_viewport()
	if vp != null:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = render_scale


func _apply_quality() -> void:
	environment_changed.emit(environment_detail)
	var vp := get_viewport()
	if vp != null:
		vp.screen_space_aa = [Viewport.SCREEN_SPACE_AA_DISABLED,
				Viewport.SCREEN_SPACE_AA_FXAA, Viewport.SCREEN_SPACE_AA_SMAA][edge_filter]


## 自动曝光挂在相机上（CameraAttributesPractical）；关掉 = attributes 置 null，回到固定 ACES
func _apply_auto_exposure() -> void:
	var cam: Camera3D = null
	if _player != null:
		var c = _player.get("camera_3d")
		if c is Camera3D:
			cam = c
	if cam == null:
		return
	WorldSky.apply_exposure(cam, auto_exposure, OS.get_cmdline_user_args())


func _apply_gameplay() -> void:
	apply_player_view(_player)


func apply_player_view(actor: Node) -> void:
	if is_instance_valid(actor) and actor.has_method("set_gameplay"):
		actor.call("set_gameplay", fov, mouse_sens, invert_y)


func _apply_audio() -> void:
	var levels := {"Master":master_volume, "Music":music_volume, "Effects":effects_volume, "Ambience":ambience_volume}
	for bus: String in levels:
		var index := AudioServer.get_bus_index(bus)
		if index < 0:
			AudioServer.add_bus()
			index = AudioServer.bus_count - 1
			AudioServer.set_bus_name(index, bus)
			AudioServer.set_bus_send(index, "Master")
		var value: float = levels[bus]
		AudioServer.set_bus_mute(index,value<=0.0)
		AudioServer.set_bus_volume_db(index,linear_to_db(maxf(value,0.0001)))


func _reset_defaults() -> void:
	if _tab == 4:
		Keys.reset()
		_binding.show_group(_binding.group)
		_binding.note.text = "已恢复全部默认按键"
		return
	marker_opacity = .78
	fullscreen = false
	vsync = true
	fps_cap = 0
	auto_exposure = true
	environment_detail = 1
	edge_filter = 2
	render_scale = 1.0
	fov = 75.0
	mouse_sens = 1.0
	invert_y = false
	master_volume = 0.8
	music_volume = 0.8
	effects_volume = 0.85
	ambience_volume = 0.7
	music_spacing = 1
	clear_preview()
	less_motion = false
	apply_all()
	_build_rows()
	_focus_first()


func _save_video(c: ConfigFile) -> void:
	c.set_value("video", "fov", fov)
	c.set_value("video", "environment_detail", environment_detail)
	c.set_value("video", "edge_filter", edge_filter)


func _load_video(c: ConfigFile) -> void:
	fov = float(c.get_value("video", "fov", fov))
	environment_detail = clampi(int(c.get_value("video", "environment_detail", 1)),0,2)
	edge_filter = clampi(int(c.get_value("video", "edge_filter", 2)),0,2)


func save_cfg() -> void:
	var c := ConfigFile.new()
	c.set_value("display", "fullscreen", fullscreen)
	c.set_value("display", "vsync", vsync)
	c.set_value("display", "fps_cap", fps_cap)
	c.set_value("display", "auto_exposure", auto_exposure)
	c.set_value("display", "render_scale", render_scale)
	_save_video(c)
	c.set_value("audio", "master", master_volume)
	c.set_value("audio", "music", music_volume)
	c.set_value("audio", "effects", effects_volume)
	c.set_value("audio", "ambience", ambience_volume)
	c.set_value("audio", "spacing", music_spacing)
	c.set_value("input", "mouse_sens", mouse_sens)
	c.set_value("input", "invert_y", invert_y)
	c.set_value("interface", "less_motion", less_motion)
	c.set_value("interface","marker_opacity",marker_opacity)
	Keys.save_to(c)
	var err := c.save(CFG_PATH)
	if err != OK:
		push_error("无法保存设置 " + error_string(err))


func load_cfg() -> void:
	var c := ConfigFile.new()
	var status := c.load(CFG_PATH)
	Keys.load_from(c)
	if status != OK:
		return
	marker_opacity = clampf(float(c.get_value("interface","marker_opacity",.78)),0.,1.)
	fullscreen = bool(c.get_value("display", "fullscreen", fullscreen))
	vsync = bool(c.get_value("display", "vsync", vsync))
	fps_cap = int(c.get_value("display", "fps_cap", fps_cap))
	auto_exposure = bool(c.get_value("display", "auto_exposure", auto_exposure))
	render_scale = float(c.get_value("display", "render_scale", render_scale))
	_load_video(c)
	master_volume = float(c.get_value("audio", "master", master_volume))
	music_volume = float(c.get_value("audio", "music", music_volume))
	effects_volume = clampf(float(c.get_value("audio", "effects", effects_volume)),0.0,1.0)
	ambience_volume = clampf(float(c.get_value("audio", "ambience", ambience_volume)),0.0,1.0)
	music_spacing = clampi(int(c.get_value("audio", "spacing", 1)), 0, 2)
	mouse_sens = float(c.get_value("input", "mouse_sens", mouse_sens))
	invert_y = bool(c.get_value("input", "invert_y", invert_y))
	less_motion = bool(c.get_value("interface", "less_motion", false))
	render_scale = clampf(render_scale,.5,1.0)
	fov = clampf(fov,55.0,95.0)
	mouse_sens = clampf(mouse_sens,.2,3.0)
	master_volume = clampf(master_volume,0.0,1.0)
	music_volume = clampf(music_volume,0.0,1.0)
	if fps_cap not in [0,60,90,120,144]:
		fps_cap = 0
