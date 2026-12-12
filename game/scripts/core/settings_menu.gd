extends Control
## 设置页（整页覆盖视口，骑砍 2 式：左侧分类 + 右侧内容）
## 主菜单与游戏内暂停菜单共用；存档 user://settings.cfg

signal closed

const CFG_PATH := "user://settings.cfg"

# ---- 当前值 ----
var fullscreen := false
var vsync := true
var fps_cap := 0
var auto_exposure := true      # 自动曝光：关掉等于 --no-autoexp（固定 ACES 0.46）
var render_scale := 1.0
var fov := 70.0
var mouse_sens := 1.0
var invert_y := false
var master_volume := 0.8
var music_volume := 0.8

var _player: Node = null
var _built := false
var _tab := 0
var _tabs: Array[Button] = []
var _content: VBoxContainer
var _backdrop: ColorRect
var _panel: PanelContainer

const TAB_NAMES := ["显　示", "画　面", "音　频", "操　作"]


func setup(player_ref: Node) -> void:
	_player = player_ref
	if not _built:
		_build()
		_built = true
		load_cfg()
	apply_all()


# ------------------------------------------------------------------ 构建
func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	# 全屏遮罩：盖住整个游戏视口
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.03, 0.025, 0.02, 0.86)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	# 居中容器：屏幕正中放整页面板
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(920, 620)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.085, 0.065, 0.985)
	sb.border_color = Color(0.50, 0.40, 0.24)
	sb.set_border_width_all(2)
	_panel.add_theme_stylebox_override("panel", sb)
	center.add_child(_panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	_panel.add_child(root)

	var head := HBoxContainer.new()
	var title := Label.new()
	title.text = "设　置"
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(0.95, 0.87, 0.66))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	root.add_child(head)

	var line := ColorRect.new()
	line.color = Color(0.50, 0.40, 0.24, 0.85)
	line.custom_minimum_size = Vector2(0, 2)
	root.add_child(line)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(200, 0)
	left.add_theme_constant_override("separation", 6)
	body.add_child(left)

	for i in TAB_NAMES.size():
		var b := Button.new()
		b.text = TAB_NAMES[i]
		b.custom_minimum_size = Vector2(0, 46)
		b.add_theme_font_size_override("font_size", 19)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_style_tab(b, i == 0)
		var idx := i
		b.pressed.connect(func() -> void:
			_tab = idx
			_refresh_tabs()
			_fill_content())
		left.add_child(b)
		_tabs.append(b)

	var right := ScrollContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(right)

	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 16)
	right.add_child(_content)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(spacer)

	var reset := Button.new()
	reset.text = "恢复默认"
	reset.custom_minimum_size = Vector2(150, 44)
	reset.add_theme_font_size_override("font_size", 18)
	_style_btn(reset)
	reset.pressed.connect(_reset_defaults)
	foot.add_child(reset)

	var back := Button.new()
	back.text = "返　回"
	back.custom_minimum_size = Vector2(150, 44)
	back.add_theme_font_size_override("font_size", 18)
	_style_btn(back)
	back.pressed.connect(func() -> void:
		save_cfg()
		visible = false
		closed.emit())
	foot.add_child(back)
	root.add_child(foot)

	_refresh_tabs()
	_fill_content()


func _style_tab(b: Button, selected: bool) -> void:
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.45, 0.26, 0.16, 0.98) if selected else Color(0.16, 0.13, 0.09, 0.9)
	n.border_color = Color(0.80, 0.64, 0.36) if selected else Color(0.34, 0.28, 0.17)
	n.set_border_width_all(1)
	n.content_margin_left = 12
	n.set_corner_radius_all(2)
	b.add_theme_stylebox_override("normal", n)
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = Color(0.52, 0.30, 0.17, 1.0)
	h.border_color = Color(0.88, 0.70, 0.40)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	b.add_theme_color_override("font_color", Color(0.92, 0.86, 0.70))


func _style_btn(b: Button) -> void:
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.20, 0.16, 0.11, 0.95)
	n.border_color = Color(0.46, 0.37, 0.22)
	n.set_border_width_all(1)
	n.set_corner_radius_all(2)
	b.add_theme_stylebox_override("normal", n)
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = Color(0.42, 0.24, 0.15, 0.98)
	h.border_color = Color(0.72, 0.58, 0.32)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	b.add_theme_color_override("font_color", Color(0.92, 0.86, 0.70))


func _refresh_tabs() -> void:
	for i in _tabs.size():
		_style_tab(_tabs[i], i == _tab)


# ------------------------------------------------------------------ 内容
func _fill_content() -> void:
	for c in _content.get_children():
		c.queue_free()
	match _tab:
		0:
			_fullscreen_row()
			_vsync_row()
			_fps_row()
			_autoexp_row()
			_render_scale_row()
		1:
			_fov_row()
		2:
			_volume_row("主音量", true)
			_volume_row("音乐音量", false)
		3:
			_sens_row()
			_invert_row()


func _row(label_text: String, hint: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	var l := Label.new()
	l.text = label_text
	l.custom_minimum_size = Vector2(170, 0)
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_color", Color(0.90, 0.84, 0.70))
	h.add_child(l)
	box.add_child(h)
	if hint != "":
		var d := Label.new()
		d.text = hint
		d.add_theme_font_size_override("font_size", 13)
		d.add_theme_color_override("font_color", Color(0.58, 0.53, 0.44))
		box.add_child(d)
	_content.add_child(box)
	box.set_meta("row", h)
	return box


func _row_head(box: VBoxContainer) -> HBoxContainer:
	return box.get_meta("row") as HBoxContainer


func _fullscreen_row() -> void:
	var box := _row("显示模式", "全屏独占屏幕；窗口适合边调试边看")
	var cb := OptionButton.new()
	cb.add_item("窗口", 0)
	cb.add_item("全屏", 1)
	cb.selected = 1 if fullscreen else 0
	cb.custom_minimum_size = Vector2(200, 0)
	cb.item_selected.connect(func(i: int) -> void:
		fullscreen = i == 1
		_apply_display())
	_row_head(box).add_child(cb)


func _vsync_row() -> void:
	var box := _row("垂直同步", "消除画面撕裂；掉帧时可能增加输入延迟")
	var c := CheckButton.new()
	c.button_pressed = vsync
	c.toggled.connect(func(on: bool) -> void:
		vsync = on
		_apply_display())
	_row_head(box).add_child(c)


func _autoexp_row() -> void:
	var box := _row("自动曝光", "模拟人眼适应：低头看地、背光时自动变亮；关掉就是固定曝光，低头会明显发暗")
	var c := CheckButton.new()
	c.button_pressed = auto_exposure
	c.toggled.connect(func(on: bool) -> void:
		auto_exposure = on
		_apply_display())
	_row_head(box).add_child(c)


func _fps_row() -> void:
	var box := _row("帧率上限", "本机 120 Hz 屏幕有拖影，建议 60")
	var cb := OptionButton.new()
	var caps := [0, 60, 90, 120, 144]
	for cap in caps:
		cb.add_item("不限" if cap == 0 else "%d fps" % cap, cap)
	cb.selected = caps.find(fps_cap) if fps_cap in caps else 0
	cb.custom_minimum_size = Vector2(200, 0)
	cb.item_selected.connect(func(_i: int) -> void:
		fps_cap = caps[cb.selected]
		_apply_display())
	_row_head(box).add_child(cb)


func _render_scale_row() -> void:
	var box := _row("渲染缩放", "低于 100% 会先降分辨率再拉伸，能提帧但会糊")
	var sl := HSlider.new()
	sl.min_value = 0.5
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = render_scale
	sl.custom_minimum_size = Vector2(240, 0)
	var val := Label.new()
	val.text = "%d%%" % int(render_scale * 100)
	val.custom_minimum_size = Vector2(56, 0)
	val.add_theme_font_size_override("font_size", 16)
	sl.value_changed.connect(func(v: float) -> void:
		render_scale = v
		val.text = "%d%%" % int(v * 100)
		_apply_display())
	_row_head(box).add_child(sl)
	_row_head(box).add_child(val)


func _fov_row() -> void:
	var box := _row("视野 (FOV)", "默认 75；视野越大速度感越强")
	var sl := HSlider.new()
	sl.min_value = 55.0
	sl.max_value = 95.0
	sl.step = 1.0
	sl.value = fov
	sl.custom_minimum_size = Vector2(240, 0)
	var val := Label.new()
	val.text = "%d°" % int(fov)
	val.custom_minimum_size = Vector2(56, 0)
	val.add_theme_font_size_override("font_size", 16)
	sl.value_changed.connect(func(v: float) -> void:
		fov = v
		val.text = "%d°" % int(v)
		_apply_gameplay())
	_row_head(box).add_child(sl)
	_row_head(box).add_child(val)


func _volume_row(label_text: String, is_master: bool) -> void:
	var box := _row(label_text, "")
	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = master_volume if is_master else music_volume
	sl.custom_minimum_size = Vector2(240, 0)
	var val := Label.new()
	val.text = "%d%%" % int((master_volume if is_master else music_volume) * 100)
	val.custom_minimum_size = Vector2(56, 0)
	val.add_theme_font_size_override("font_size", 16)
	sl.value_changed.connect(func(v: float) -> void:
		if is_master:
			master_volume = v
		else:
			music_volume = v
		val.text = "%d%%" % int(v * 100)
		_apply_audio())
	_row_head(box).add_child(sl)
	_row_head(box).add_child(val)


func _sens_row() -> void:
	var box := _row("鼠标灵敏度", "")
	var sl := HSlider.new()
	sl.min_value = 0.2
	sl.max_value = 3.0
	sl.step = 0.05
	sl.value = mouse_sens
	sl.custom_minimum_size = Vector2(240, 0)
	var val := Label.new()
	val.text = "%.2f" % mouse_sens
	val.custom_minimum_size = Vector2(56, 0)
	val.add_theme_font_size_override("font_size", 16)
	sl.value_changed.connect(func(v: float) -> void:
		mouse_sens = v
		val.text = "%.2f" % v
		_apply_gameplay())
	_row_head(box).add_child(sl)
	_row_head(box).add_child(val)


func _invert_row() -> void:
	var box := _row("反转上下视角", "")
	var c := CheckButton.new()
	c.button_pressed = invert_y
	c.toggled.connect(func(on: bool) -> void:
		invert_y = on
		_apply_gameplay())
	_row_head(box).add_child(c)


# ------------------------------------------------------------------ 应用
func apply_all() -> void:
	_apply_display()
	_apply_gameplay()
	_apply_audio()


func _apply_display() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = fps_cap
	_apply_auto_exposure()
	var vp := get_viewport()
	if vp != null:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = render_scale


## 自动曝光挂在相机上（CameraAttributesPractical）；关掉 = attributes 置 null，回到固定 ACES
func _apply_auto_exposure() -> void:
	var cam: Camera3D = null
	if _player != null:
		var c = _player.get("camera_3d")
		if c is Camera3D:
			cam = c
	if cam == null:
		return
	if not auto_exposure:
		cam.attributes = null
		return
	var ca := CameraAttributesPractical.new()
	ca.auto_exposure_enabled = true
	# 和 main.gd 的默认值保持一致：ISO 25..3200、scale 0.4（详见 main.gd 那段注释）
	ca.auto_exposure_min_sensitivity = 25.0
	ca.auto_exposure_max_sensitivity = 3200.0
	ca.auto_exposure_scale = 0.5
	ca.auto_exposure_speed = 0.5
	cam.attributes = ca


func _apply_gameplay() -> void:
	if _player != null and _player.has_method("set_gameplay"):
		_player.call("set_gameplay", fov, mouse_sens, invert_y)


func _apply_audio() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_volume, 0.0001)))


func _reset_defaults() -> void:
	fullscreen = false
	vsync = true
	fps_cap = 0
	auto_exposure = true
	render_scale = 1.0
	fov = 70.0
	mouse_sens = 1.0
	invert_y = false
	master_volume = 0.8
	music_volume = 0.8
	apply_all()
	_tab = 0
	_refresh_tabs()
	_fill_content()


func save_cfg() -> void:
	var c := ConfigFile.new()
	c.set_value("display", "fullscreen", fullscreen)
	c.set_value("display", "vsync", vsync)
	c.set_value("display", "fps_cap", fps_cap)
	c.set_value("display", "auto_exposure", auto_exposure)
	c.set_value("display", "render_scale", render_scale)
	c.set_value("video", "fov", fov)
	c.set_value("audio", "master", master_volume)
	c.set_value("audio", "music", music_volume)
	c.set_value("input", "mouse_sens", mouse_sens)
	c.set_value("input", "invert_y", invert_y)
	c.save(CFG_PATH)


func load_cfg() -> void:
	var c := ConfigFile.new()
	if c.load(CFG_PATH) != OK:
		return
	fullscreen = bool(c.get_value("display", "fullscreen", fullscreen))
	vsync = bool(c.get_value("display", "vsync", vsync))
	fps_cap = int(c.get_value("display", "fps_cap", fps_cap))
	auto_exposure = bool(c.get_value("display", "auto_exposure", auto_exposure))
	render_scale = float(c.get_value("display", "render_scale", render_scale))
	fov = float(c.get_value("video", "fov", fov))
	master_volume = float(c.get_value("audio", "master", master_volume))
	music_volume = float(c.get_value("audio", "music", music_volume))
	mouse_sens = float(c.get_value("input", "mouse_sens", mouse_sens))
	invert_y = bool(c.get_value("input", "invert_y", invert_y))
