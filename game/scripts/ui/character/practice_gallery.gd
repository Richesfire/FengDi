extends Control
## 演武是独立的装备与动作预览。关闭即释放人物，不创建世界、角色档案和行囊。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Scape := preload("res://scripts/ui/menus/ink_landscape.gd")
const Figure := preload("res://scripts/ui/character/practice_model.gd")
signal closed
const START_ANGLES := [-.46, -.87, .58, .52, -.49, -.59, 1.12, .94, -.49, -.75]
const SPEEDS := [1.0, .5, .25]
var figure: Figure
var turning := false
var stopped := false
var current := "idle"
var elapsed := 0.0
var _speed := 0
var _vp: SubViewport
var _image: TextureRect
var _camera: Camera3D
var _shadow: Control
var _top: Label
var _name: Label
var _desc: Label
var _clock: Label
var _help: Label
var _return: Button
var _play: Button
var _slow: Button
var _accessory: Button
var _variant: Button
var _browse: Button
var _catalog := preload("res://scripts/ui/character/practice_catalog.gd").new()
var _try: Button
var _trial: Control
var _reset: Button
var _scrub: Control
var _seeking := false
var _tabs: Array[Button] = []
var _moves: Array[Button] = []
var _titles := {}
var _k := 1.0
var _edge := 0.0
var _rail := 0.0
var _deck := 0.0
var _head := 0.0
var _foot := 0.0
var _cam_height := 2.3
var _focus := Vector3.ZERO
var _shift := Vector2.ZERO
var _scale := 1.0
var _turn := 0.0
var _shield_on := true
var _last := -1
var _ready_ok := false
var _ink_layer: Control
var _last_pose := -1.0
var _sync := 0


func _ready() -> void:
	name = "PracticeGallery"
	Ink.fill(self)
	mouse_filter = MOUSE_FILTER_STOP
	var land := Scape.new()
	land.quiet = true
	add_child(land)
	var shade := ColorRect.new()
	shade.color = Color("0b1010de")
	shade.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(shade)
	Ink.fill(shade)
	_ink_layer = Control.new()
	_ink_layer.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_ink_layer)
	Ink.fill(_ink_layer)
	_ink_layer.draw.connect(_paint)
	_shadow = Control.new()
	_shadow.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_shadow)
	Ink.fill(_shadow)
	_shadow.draw.connect(_ground)
	_make_stage()
	_top = Ink.label(self,"演　武",42,Ink.PAPER,"script")
	_name = Ink.label(self,"",28,Ink.GOLD,"script")
	_desc = Ink.label(self,"",17,Ink.TEXT)
	_desc.clip_text = true
	_desc.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_help = Ink.label(self,"拖动转身　·　滚轮缩放　·　空格暂停　·　逗号和句号逐帧查看",15,Ink.MUTED)
	_clock = Ink.label(self,"",15,Ink.MUTED,"body",HORIZONTAL_ALIGNMENT_RIGHT)
	_return = _button("Esc　返回", close)
	_play = _button("暂停", toggle_play)
	_slow = _button("原速", _next_speed)
	_reset = _button("复位", _home)
	_accessory = _button("收盾", _toggle_accessory)
	_browse = _button("查找兵器", _open_catalog)
	_browse.name = "FindWeapon"
	_browse.tooltip_text = "Ctrl + F　按名称、编号和标签查找"
	_variant = _button("下一件", _next_item)
	_variant.name = "NextSample"
	_try = _button("入场试招", _enter_trial)
	_try.name = "TryWeapon"
	_try.add_theme_color_override("font_color",Ink.GOLD)
	_try.tooltip_text = "带当前兵器进入校场，不读写战役存档"
	_try.hide()
	_scrub = Control.new()
	add_child(_scrub)
	_scrub.mouse_filter = MOUSE_FILTER_STOP
	_scrub.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_scrub.gui_input.connect(_scrub_input)
	_scrub.draw.connect(_bar)
	for i in Figure.SETS.size():
		var b := _button(Figure.SETS[i][0], select.bind(i), "script")
		b.name = "Art%d" % i
		_tabs.append(b)
	add_child(_catalog)
	_catalog.picked.connect(_pick_item)
	resized.connect(_layout)
	_ready_ok = figure.prepare()
	if not _ready_ok:
		_desc.text = "人物资源未能读入，请重新导入演武素材。"
		_layout()
		return
	select(0)
	Ink.show_in(self,Vector2.ZERO,.24)


func _button(caption: String, f: Callable, face := "body") -> Button:
	var b := Ink.button(self, caption, 18, face)
	b.focus_mode = FOCUS_NONE
	b.pressed.connect(f)
	return b


func _make_stage() -> void:
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.transparent_bg = true
	_vp.msaa_3d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_vp.size = Vector2i(900,560)
	add_child(_vp)
	_image = TextureRect.new()
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.stretch_mode = TextureRect.STRETCH_SCALE
	_image.mouse_filter = MOUSE_FILTER_STOP
	_image.mouse_default_cursor_shape = CURSOR_DRAG
	_image.texture = _vp.get_texture()
	_image.gui_input.connect(_spin)
	add_child(_image)
	_camera = Camera3D.new()
	_vp.add_child(_camera)
	_camera.current = true
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e5edfa")
	env.ambient_light_energy = .55
	_camera.environment = env
	for spec in [[Vector3(-32,-32,0),Color("ffe6c7"),1.39],[Vector3(-30,147,0),Color("ffdcad"),1.88],[Vector3(-5,57,0),Color("d9e1e8"),.43]]:
		var light := DirectionalLight3D.new()
		_vp.add_child(light)
		light.rotation_degrees = spec[0]
		light.light_color = spec[1]
		light.light_energy = spec[2]
	figure = Figure.new()
	_vp.add_child(figure)


func _layout() -> void:
	if not _scrub:
		return
	var w := size.x
	var h := size.y
	var k := clampf(minf(w/1280.0,h/720.0),.55,2.4)
	_k = k
	_edge = roundf(minf(74*k,w*.057))
	_rail = _edge + 220*k
	_deck = _rail + 26*k
	_head = 104*k
	_foot = h - 142*k
	var right := w-_edge
	var content := right-_deck
	var tight := content < 800*k
	var py := h-43*k
	var px := maxi(13,roundi(17*k))
	for b in [_return,_play,_slow,_reset,_accessory,_variant,_try,_browse]:
		b.add_theme_font_size_override("font_size",px)
	_top.add_theme_font_size_override("font_size",maxi(24,roundi(43*k)))
	_name.add_theme_font_size_override("font_size",maxi(18,roundi(28*k)))
	_desc.add_theme_font_size_override("font_size",maxi(12,roundi(16*k)))
	_help.add_theme_font_size_override("font_size",maxi(11,roundi(14*k)))
	_clock.add_theme_font_size_override("font_size",maxi(11,roundi(14*k)))
	Ink.at(_top,_edge,18*k,_rail-_edge,79*k)
	Ink.at(_name,_deck,13*k,content-592*k,51*k)
	Ink.at(_browse,right-585*k,16*k,130*k,39*k)
	Ink.at(_variant,right-450*k,16*k,151*k,39*k)
	Ink.at(_try,right-290*k,16*k,138*k,39*k)
	Ink.at(_desc,_deck,55*k,content-155*k,35*k)
	Ink.at(_return,right-145*k,25*k,145*k,62*k)
	var count := float(_tabs.size())
	var line := (_foot-_head-22*k)/count
	for i in _tabs.size():
		var b := _tabs[i]
		b.add_theme_font_size_override("font_size",maxi(15,roundi(23*k)))
		Ink.at(b,_edge,_head+11*k+i*line,_rail-_edge-8*k,line)
	Ink.at(_image,_deck-12*k,_head+1,content+24*k,_foot-_head-2)
	var factor := minf(1.35, 1920.0/maxf(1.0,_image.size.x))
	_vp.size = Vector2i((_image.size*factor).round().max(Vector2(2,2)))
	var step := content / float(maxi(_moves.size(),1))
	for i in _moves.size():
		var b := _moves[i]
		b.add_theme_font_size_override("font_size", maxi(14,roundi(21*k)))
		Ink.at(b,_deck+step*i,_foot+5*k,step,46*k)
	Ink.at(_accessory,_edge,_foot+6*k,_rail-_edge-8*k,43*k)
	Ink.at(_scrub,_edge,_foot+52*k,right-_edge,24*k)
	var controls := maxi(1,roundi(78.0*k))
	Ink.at(_play,_edge-5*k,py-24*k,controls,47*k)
	Ink.at(_slow,_edge+controls,py-24*k,controls,47*k)
	Ink.at(_reset,_edge+controls*2,py-24*k,controls,47*k)
	_help.text = "拖动旋转　滚轮缩放　空格暂停" if tight or w < 1024 else "拖动转身　·　滚轮缩放　·　空格暂停　·　逗号和句号逐帧查看"
	_help.clip_text = true
	Ink.at(_help,_deck+8*k,py-22*k,content-155*k,44*k)
	Ink.at(_clock,right-144*k,py-22*k,144*k,44*k)
	_ink_layer.queue_redraw()
	_scrub.queue_redraw()
	if _ready_ok:
		_frame_view()


func select(i: int, picked := "") -> void:
	if not _ready_ok:
		return
	figure.choose(i,_shield_on,picked)
	_name.text = Figure.SETS[i][0]
	_desc.text = figure.summary()
	_desc.tooltip_text = _desc.text
	_try.visible = i == 8 or not figure.item.is_empty()
	_variant.visible = figure.variants.size() > 1
	if _variant.visible:
		_variant.text = "下一件　%d / %d" % [figure.variants.find(figure.item)+1, figure.variants.size()]
	_update_accessory()
	_titles = figure.actions()
	for b in _moves:
		remove_child(b)
		b.queue_free()
	_moves.clear()
	for action: String in _titles:
		var b := _button(_titles[action],run.bind(action),"script")
		b.name = "Move_" + action
		_moves.append(b)
	for j in _tabs.size():
		_tabs[j].add_theme_color_override("font_color",Ink.PAPER if j == i else Ink.MUTED)
	if _last != i:
		_turn = START_ANGLES[i]
		_shift = Vector2.ZERO
		_scale = 1.0
		_last = i
	figure.rotation.y = _turn
	_layout()
	run("idle")
	Ink.show_in(_image,Vector2.ZERO,.16)


func run(action: String) -> void:
	if not _titles.has(action):
		return
	current = action
	figure.plan_action(action)
	_last_pose = -1.0
	for i in _moves.size():
		_moves[i].add_theme_color_override("font_color",Ink.GOLD if _titles.keys()[i] == action else Ink.MUTED)
	elapsed = 0.0
	_pause(false)
	_frame_view()
	_display()
	_ink_layer.queue_redraw()


func _enter_trial() -> void:
	if not _ready_ok or not _try.visible or is_instance_valid(_trial):
		return
	# 首次试招时再载入场景，浏览动作不会实例化野战角色和校场。
	var trial_script := load("res://scripts/ui/character/practice_trial.gd") as GDScript
	if not trial_script or not trial_script.can_instantiate():
		_desc.text = "校场载入失败，请检查资源导入。"
		return
	turning = false
	_seeking = false
	_trial = trial_script.new()
	_trial.item = figure.item
	_trial.with_shield = figure.shield
	_trial.shield_id = figure.shield_id
	_trial.arrows_id = figure.arrows_id
	_trial.quiver = figure.quiver
	_trial.closed.connect(_leave_trial)
	add_child(_trial)


func _leave_trial() -> void:
	_trial = null
	_sync = 2
	_align_camera()


func _open_catalog() -> void:
	if _ready_ok and not is_instance_valid(_trial):
		turning = false
		_seeking = false
		# 动作按钮会随选中的兵器重建。目录每次都放在最上面，避免底层按钮抢点击。
		move_child(_catalog, -1)
		_catalog.open()


func _pick_item(id: String) -> void:
	var primary := id
	var kind := Figure.Profile.kind(id)
	if kind in ["shield", "arrows"]:
		primary = Figure.Profile.pair_with(id, figure.item)
		if primary.is_empty():
			_desc.text = "当前武器表中没有能搭配%s的主手兵器" % Figure.Profile.title(id)
			return
		if kind == "shield":
			_shield_on = true
			figure.shield_id = id
		else:
			figure.arrows_id = id
	var style := Figure.Profile.style(primary)
	for page in Figure.SETS.size():
		if Figure.SETS[page][2] == style:
			var motion := current
			select(page, primary)
			if motion != "idle" and _titles.has(motion):
				run(motion)
			return


func _next_item() -> void:
	if figure.variants.size() < 2:
		return
	var next := (figure.variants.find(figure.item)+1) % figure.variants.size()
	var motion := current
	select(figure.index, figure.variants[next])
	if _titles.has(motion):
		run(motion)


func _update_accessory() -> void:
	_accessory.visible = figure.style == "bow" or (not figure.shield_id.is_empty() and Figure.Profile.accepts_shield(figure.item))
	if figure.style == "bow":
		_accessory.text = "R　换到腰侧" if figure.quiver == "rear" else "R　换到后腰"
	elif _accessory.visible:
		_accessory.text = "收起盾牌" if figure.shield else "配上盾牌"


func _toggle_accessory() -> void:
	if not _accessory.visible:
		return
	if figure.style == "bow":
		_toggle_quiver()
		return
	_shield_on = not _shield_on
	var motion := current
	select(figure.index, figure.item)
	if motion != "idle":
		run(motion)


func _toggle_quiver() -> void:
	# 在同一帧比较两种取箭姿势，保留用户的暂停、缩放、视角和播放速度。
	figure.quiver = "waist" if figure.quiver == "rear" else "rear"
	figure.choose(figure.index, _shield_on, figure.item)
	_update_accessory()
	figure.plan_action(current)
	elapsed = minf(figure.duration, elapsed)
	_last_pose = -1.0
	_frame_view()
	_display()


func _next_speed() -> void:
	_speed = (_speed+1)%SPEEDS.size()
	_slow.text = ["原速","半速","¼ 速"][_speed]


func _pause(value: bool) -> void:
	stopped = value
	if value:
		_sync = 2
	_play.text = "继续" if stopped else "暂停"


func toggle_play() -> void:
	_pause(not stopped)


func _home() -> void:
	_turn = START_ANGLES[figure.index]
	_shift = Vector2.ZERO
	_scale = 1.0
	figure.rotation.y = _turn
	_frame_view()


func _frame_view() -> void:
	if figure.bounds.is_empty():
		return
	var right := Vector3.RIGHT
	var camera_axis := Basis(Vector3.RIGHT,-.087)
	var up := camera_axis.y
	var low := Vector2(INF,INF)
	var high := Vector2(-INF,-INF)
	var rot := figure.basis
	for world_pos in figure.bounds:
		var v := rot * world_pos
		var q := Vector2(right.dot(v), up.dot(v))
		low = low.min(q)
		high = high.max(q)
	var span := high-low
	var center := (low+high)*.5
	_cam_height = maxf(span.y+.16,(span.x+.32)*_image.size.y/maxf(1.0,_image.size.x))
	_focus = right*center.x + up*center.y
	_align_camera()


func _align_camera() -> void:
	var axis := Basis(Vector3.RIGHT,-.087)
	_camera.size = _cam_height/_scale
	var centered := _focus + axis.x*_shift.x + axis.y*_shift.y
	_camera.transform = Transform3D(axis, centered + axis.z*6.25)
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_shadow.queue_redraw()


func _spin(event: InputEvent) -> void:
	if not _ready_ok:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			turning = event.pressed
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			var anchor: Vector2 = (event.position - _image.size*.5) / _image.size.y
			anchor.y = -anchor.y
			var before := _camera.size
			_scale = clampf(_scale*(1.16 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0/1.16),.75,3.4)
			_shift += anchor*(before-_cam_height/_scale)
			_shift = _shift.limit_length(1.35)
			_align_camera()
		elif event.pressed and event.button_index == MOUSE_BUTTON_MIDDLE:
			_home()
	elif event is InputEventMouseMotion and turning:
		_turn = wrapf(_turn+event.relative.x*.012,-PI,PI)
		figure.rotation.y = _turn
		_shift.y = clampf(_shift.y+event.relative.y*_camera.size/_image.size.y,-1.25,1.25)
		_frame_view()


func _scrub_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_seeking = event.pressed
	if _seeking and (event is InputEventMouseMotion or event is InputEventMouseButton):
		_pause(true)
		elapsed = figure.duration*clampf(event.position.x/_scrub.size.x,0.0,1.0)
		_display()


func _input(event: InputEvent) -> void:
	if is_instance_valid(_trial) or not is_visible_in_tree() or _catalog.visible:
		return
	if event is InputEventKey and event.pressed and event.ctrl_pressed and event.keycode == KEY_F:
		get_viewport().set_input_as_handled()
		_open_catalog()
		return
	if event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT):
		get_viewport().set_input_as_handled()
		close()
		return
	if not _ready_ok:
		return
	if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		turning = false
		_seeking = false
	if not event is InputEventKey or not event.pressed:
		return
	var code: Key = event.keycode
	if code in [KEY_W,KEY_UP,KEY_S,KEY_DOWN]:
		select(posmod(figure.index+(-1 if code in [KEY_W,KEY_UP] else 1),_tabs.size()))
	elif code in [KEY_A,KEY_LEFT,KEY_D,KEY_RIGHT]:
		var i := _titles.keys().find(current)
		run(_titles.keys()[posmod(i+(-1 if code in [KEY_A,KEY_LEFT] else 1),_moves.size())])
	elif code in [KEY_PERIOD,KEY_COMMA]:
		_pause(true)
		elapsed = clampf((roundf(elapsed*24.0)+(1 if code == KEY_PERIOD else -1))/24.0,0.0,figure.duration)
		_display()
	elif code == KEY_SPACE and not event.echo:
		toggle_play()
	elif code in [KEY_ENTER,KEY_KP_ENTER] and not event.echo:
		run(current)
	elif code == KEY_R and not event.echo and figure.style == "bow":
		_toggle_quiver()
	elif code == KEY_HOME and not event.echo:
		_home()
	else:
		return
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not _ready_ok or is_instance_valid(_trial) or not is_visible_in_tree():
		return
	if _sync > 0:
		_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		_sync -= 1
	if stopped or _seeking:
		return
	elapsed = fposmod(elapsed + delta*SPEEDS[_speed], maxf(.001,figure.duration))
	_display()


func _display() -> void:
	# 预览最多每秒更新 60 次，暂停后只为操作重画。
	var t := minf(floorf(elapsed*60.0)/60.0,figure.duration) if not stopped else elapsed
	if is_equal_approx(t,_last_pose):
		return
	_last_pose = t
	figure.seek_seconds(t)
	# 填充视口的第一帧可能仍在同步骨骼附件。暂停和逐帧时补绘两次即停止。
	if stopped:
		_sync = 2
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_clock.text = "%.2f   /   %.2f 秒" % [elapsed,figure.duration]
	_scrub.queue_redraw()


func close() -> void:
	if is_queued_for_deletion():
		return
	hide()
	set_process(false)
	closed.emit()
	queue_free()

func _bar() -> void:
	var width := _scrub.size.x
	var y := _scrub.size.y*.5
	var x := clampf(elapsed/maxf(.001,figure.duration),0.0,1.0)*width
	_scrub.draw_line(Vector2(0,y),Vector2(width,y),Color("ac946665"),1.4)
	_scrub.draw_line(Vector2(0,y),Vector2(x,y),Ink.GOLD,1.8)
	for step: Array in figure.plan:
		var u: float = step[1]/maxf(.001,figure.duration)*width
		_scrub.draw_line(Vector2(u,y-3),Vector2(u,y+3),Ink.BRASS)
	Ink.diamond(_scrub,Vector2(x,y),5.0*_k,Ink.GOLD)


func _ground() -> void:
	if not _ready_ok or _vp.size.y < 2 or not is_inside_tree():
		return
	var p := _camera.unproject_position(Vector3.ZERO) * _image.size / Vector2(_vp.size)
	if p.y < 0 or p.y > _image.size.y+4:
		return
	p += _image.position
	var factor := _image.size.y / maxf(.1,_camera.size)
	_shadow.draw_set_transform(p,0.0,Vector2(1.0,.145))
	for i in 14:
		_shadow.draw_circle(Vector2.ZERO,(.61-.029*i)*factor,Color("07070615"),true,-1.0,true)
	_shadow.draw_arc(Vector2.ZERO,.7*factor,0.0,TAU,96,Color("c8a76d44"),1.6,true)
	_shadow.draw_arc(Vector2.ZERO,.734*factor,0.0,TAU,96,Color("c8a76d27"),1.2,true)


func _paint() -> void:
	if _tabs.is_empty():
		return
	var c := _ink_layer
	var x := size.x - _edge
	Ink.rule(c,Vector2(_edge,_head),Vector2(x,_head))
	Ink.rule(c,Vector2(_edge,_foot),Vector2(x,_foot),.66)
	c.draw_line(Vector2(_rail,_head),Vector2(_rail,_foot),Ink.RULE,1.0)
	for y in [_head,_foot]:
		Ink.diamond(c,Vector2(_rail,y),5.0*_k,Ink.BRASS,true)
		Ink.diamond(c,Vector2(_rail,y),2.0*_k,Ink.GOLD)
	if figure.index < 0:
		return
	var target := _tabs[figure.index].get_rect()
	var cy := target.get_center().y
	Ink.wash(c,target,Color("c1a06b26"))
	Ink.diamond(c,Vector2(_rail,cy),8.0*_k,Ink.GOLD,true)
	Ink.diamond(c,Vector2(_rail,cy),3.5*_k,Ink.SEAL)
	var p := Vector2(target.position.x+12*_k,cy)
	c.draw_polyline(PackedVector2Array([p+Vector2(-4,-6)*_k,p+Vector2(3,0)*_k,p+Vector2(-4,6)*_k]),Ink.GOLD,1.4,true)
	for i in _moves.size():
		if _titles.keys()[i] == current:
			var r := _moves[i].get_rect()
			Ink.wash(c,r,Color("dbae611b"),.5)
			Ink.diamond(c,Vector2(r.get_center().x,_foot),4.7*_k,Ink.GOLD)
			break
