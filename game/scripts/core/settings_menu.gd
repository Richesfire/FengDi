extends Control
## 设置面板（骑砍式）：显示 / 画面 / 音频 / 操作
## 独立模块，主菜单和游戏内暂停菜单共用同一份。
## 存档：user://settings.cfg

signal closed

const CFG_PATH := "user://settings.cfg"

# 当前值（也是默认值）
var fullscreen := false
var vsync := true
var fps_cap := 0          # 0 = 不限
var render_scale := 1.0   # 3D 渲染缩放
var fov := 70.0
var mouse_sens := 1.0
var invert_y := false
var master_volume := 0.8
var music_volume := 0.8

var _player: Node = null
var _rows: VBoxContainer
var _hint: Label


var _built := false


func setup(player_ref: Node) -> void:
	_player = player_ref
	if not _built:
		_build()
		_built = true
		load_cfg()
	apply_all()


# ---------------------------------------------------------------- 构建界面
func _build() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	var dim := ColorRect.new()
	dim.color = Color(0.04, 0.03, 0.02, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var panel := PanelContainer.new()
	panel.position = Vector2(0, 0)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(640, 520)
	panel.position -= panel.custom_minimum_size / 2.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.10, 0.07, 0.97)
	sb.border_color = Color(0.45, 0.36, 0.22)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(2)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	panel.add_child(root)

	var title := Label.new()
	title.text = "设　置"
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color(0.92, 0.84, 0.64))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(title)

	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 8)
	_rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_rows)

	# —— 显示 ——
	_section("显示")
	_fullscreen_row()
	_vsync_row()
	_fps_row()
	_render_scale_row()

	# —— 画面 ——
	_section("画面")
	_fov_row()

	# —— 音频 ——
	_section("音频")
	_volume_row("主音量", true)
	_volume_row("音乐", false)

	# —— 操作 ——
	_section("操作")
	_sens_row()
	_invert_row()

	_hint = Label.new()
	_hint.text = "设置会立即生效，并保存在 user://settings.cfg"
	_hint.add_theme_font_size_override("font_size", 13)
	_hint.add_theme_color_override("font_color", Color(0.55, 0.50, 0.40))
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_hint)

	var back := Button.new()
	back.text = "返 回"
	back.custom_minimum_size = Vector2(0, 44)
	back.add_theme_font_size_override("font_size", 20)
	_style(back)
	back.pressed.connect(func() -> void:
		save_cfg()
		visible = false
		closed.emit())
	root.add_child(back)


func _section(text: String) -> void:
	var l := Label.new()
	l.text = "— " + text + " —"
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Color(0.72, 0.60, 0.38))
	_rows.add_child(l)


func _row(label_text: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	var l := Label.new()
	l.text = label_text
	l.custom_minimum_size = Vector2(150, 0)
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Color(0.86, 0.80, 0.66))
	h.add_child(l)
	_rows.add_child(h)
	return h


func _style(b: Button) -> void:
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.20, 0.16, 0.11, 0.95)
	n.border_color = Color(0.46, 0.37, 0.22)
	n.set_border_width_all(1)
	b.add_theme_stylebox_override("normal", n)
	var hov := n.duplicate() as StyleBoxFlat
	hov.bg_color = Color(0.42, 0.24, 0.15, 0.98)
	hov.border_color = Color(0.72, 0.58, 0.32)
	b.add_theme_stylebox_override("hover", hov)
	b.add_theme_stylebox_override("pressed", hov)
	b.add_theme_color_override("font_color", Color(0.92, 0.86, 0.70))


# ---------------------------------------------------------------- 各行控件
func _fullscreen_row() -> void:
	var h := _row("显示模式")
	var cb := OptionButton.new()
	cb.add_item("窗口", 0)
	cb.add_item("全屏", 1)
	cb.selected = 1 if fullscreen else 0
	cb.item_selected.connect(func(i: int) -> void:
		fullscreen = i == 1
		_apply_display())
	h.add_child(cb)


func _vsync_row() -> void:
	var h := _row("垂直同步")
	var c := CheckButton.new()
	c.button_pressed = vsync
	c.toggled.connect(func(on: bool) -> void:
		vsync = on
		_apply_display())
	h.add_child(c)


func _fps_row() -> void:
	var h := _row("帧率上限")
	var cb := OptionButton.new()
	var caps := [0, 60, 90, 120, 144]
	for cap in caps:
		cb.add_item("不限" if cap == 0 else "%d fps" % cap, cap)
	cb.selected = caps.find(fps_cap) if fps_cap in caps else 0
	cb.item_selected.connect(func(_i: int) -> void:
		fps_cap = caps[cb.selected]
		_apply_display())
	h.add_child(cb)


func _render_scale_row() -> void:
	var h := _row("渲染缩放")
	var sl := HSlider.new()
	sl.min_value = 0.5
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = render_scale
	sl.custom_minimum_size = Vector2(220, 0)
	var val := Label.new()
	val.text = "%d%%" % int(render_scale * 100)
	val.add_theme_font_size_override("font_size", 15)
	sl.value_changed.connect(func(v: float) -> void:
		render_scale = v
		val.text = "%d%%" % int(v * 100)
		_apply_display())
	h.add_child(sl)
	h.add_child(val)


func _fov_row() -> void:
	var h := _row("视野 (FOV)")
	var sl := HSlider.new()
	sl.min_value = 55.0
	sl.max_value = 95.0
	sl.step = 1.0
	sl.value = fov
	sl.custom_minimum_size = Vector2(220, 0)
	var val := Label.new()
	val.text = "%d" % int(fov)
	val.add_theme_font_size_override("font_size", 15)
	sl.value_changed.connect(func(v: float) -> void:
		fov = v
		val.text = "%d" % int(v)
		_apply_gameplay())
	h.add_child(sl)
	h.add_child(val)


func _volume_row(label_text: String, is_master: bool) -> void:
	var h := _row(label_text)
	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = master_volume if is_master else music_volume
	sl.custom_minimum_size = Vector2(220, 0)
	sl.value_changed.connect(func(v: float) -> void:
		if is_master:
			master_volume = v
		else:
			music_volume = v
		_apply_audio())
	h.add_child(sl)


func _sens_row() -> void:
	var h := _row("鼠标灵敏度")
	var sl := HSlider.new()
	sl.min_value = 0.2
	sl.max_value = 3.0
	sl.step = 0.05
	sl.value = mouse_sens
	sl.custom_minimum_size = Vector2(220, 0)
	sl.value_changed.connect(func(v: float) -> void:
		mouse_sens = v
		_apply_gameplay())
	h.add_child(sl)


func _invert_row() -> void:
	var h := _row("反转上下视角")
	var c := CheckButton.new()
	c.button_pressed = invert_y
	c.toggled.connect(func(on: bool) -> void:
		invert_y = on
		_apply_gameplay())
	h.add_child(c)


# ---------------------------------------------------------------- 应用 / 存档
func apply_all() -> void:
	_apply_display()
	_apply_gameplay()
	_apply_audio()


func _apply_display() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = fps_cap
	var vp := get_viewport()
	if vp != null:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = render_scale


func _apply_gameplay() -> void:
	if _player == null:
		return
	if _player.has_method("set_gameplay"):
		_player.call("set_gameplay", fov, mouse_sens, invert_y)


func _apply_audio() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_volume, 0.0001)))


func save_cfg() -> void:
	var c := ConfigFile.new()
	c.set_value("display", "fullscreen", fullscreen)
	c.set_value("display", "vsync", vsync)
	c.set_value("display", "fps_cap", fps_cap)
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
	render_scale = float(c.get_value("display", "render_scale", render_scale))
	fov = float(c.get_value("video", "fov", fov))
	master_volume = float(c.get_value("audio", "master", master_volume))
	music_volume = float(c.get_value("audio", "music", music_volume))
	mouse_sens = float(c.get_value("input", "mouse_sens", mouse_sens))
	invert_y = bool(c.get_value("input", "invert_y", invert_y))
