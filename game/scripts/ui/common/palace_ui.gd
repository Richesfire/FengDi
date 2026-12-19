extends RefCounted
## 《锋镝》界面用色、字体回退和开合。只调用本机字体，项目不打包系统字体。
const PAPER := Color("f2e7d0")
const TEXT := Color("ded5c4")
const MUTED := Color("b8ad97")
const GOLD := Color("e9bf7e")
const BRASS := Color("b28f61")
const RULE := Color("b4976a65")
const SEAL := Color("9e432b")
const DARK := Color("161815")
const ART := "res://assets/interface/"
static var _surfaces := {}
static var _fonts := {}
static var reduced_motion := false


static func art(id: String) -> Texture2D:
	if not _surfaces.has(id):
		_surfaces[id] = read_art(id)
	return _surfaces[id]


## 各地风物图用完即可释放，大图不留在永久图标缓存。
static func read_art(id: String) -> Texture2D:
	var path := ART + id + ".svg"
	if ResourceLoader.exists(path):
		return load(path)
	var page := Image.new()
	if page.load_svg_from_string(FileAccess.get_file_as_string(path), 1.0) != OK:
		push_error("无法载入界面素材 " + path)
		return null
	return ImageTexture.create_from_image(page)


static func font(kind := "body") -> SystemFont:
	if not _fonts.has(kind):
		var faces := PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC", "PingFang SC"])
		if kind == "title":
			faces = PackedStringArray(["STXingkai", "KaiTi", "STKaiti", "Noto Serif CJK SC"])
		elif kind == "script":
			faces = PackedStringArray(["KaiTi", "STKaiti", "Kaiti SC", "Noto Serif CJK SC", "SimSun"])
		elif kind == "serif":
			faces = PackedStringArray(["STZhongsong", "SimSun", "Noto Serif CJK SC", "STSong"])
		var f := SystemFont.new()
		f.font_names = faces
		f.allow_system_fallback = true
		f.hinting = TextServer.HINTING_LIGHT
		_fonts[kind] = f
	return _fonts[kind]


static func fill(c: Control) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


static func at(c: Control, x: float, y: float, w: float, h: float) -> void:
	c.position = Vector2(x, y).round()
	c.size = Vector2(w, h).round()


static func label(parent: Control, caption: String, px: int, color := TEXT, face := "body", alignment := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = caption
	l.horizontal_alignment = alignment
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", font(face))
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


static func button(parent: Control, caption: String, px := 22, face := "body") -> Button:
	var b := Button.new()
	b.text = caption
	b.flat = true
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_override("font", font(face))
	b.add_theme_font_size_override("font_size", px)
	for state in ["normal", "focus", "pressed", "hover", "disabled", "hover_pressed"]:
		b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", MUTED)
	b.add_theme_color_override("font_hover_color", PAPER)
	b.add_theme_color_override("font_focus_color", GOLD)
	b.add_theme_color_override("font_pressed_color", Color("ffdc99"))
	b.add_theme_color_override("font_disabled_color", Color("837a68"))
	parent.add_child(b)
	return b


static func text(c: CanvasItem, caption: String, where: Vector2, px: float, color: Color, face := "body", align := HORIZONTAL_ALIGNMENT_LEFT, extent := -1.0) -> void:
	var f := font(face)
	var em := maxi(10, roundi(px))
	var baseline := (f.get_ascent(em) - f.get_descent(em)) * 0.5
	c.draw_string(f, (where + Vector2(0, baseline)).round(), caption, align, extent, em, color)


static func diamond(c: CanvasItem, pos: Vector2, r: float, tone: Color, hollow := false) -> void:
	var q := PackedVector2Array([pos+Vector2.UP*r, pos+Vector2.RIGHT*r, pos+Vector2.DOWN*r, pos+Vector2.LEFT*r])
	if hollow:
		q.append(q[0])
		c.draw_polyline(q, tone, maxf(1.0, r * .135), true)
	else:
		c.draw_colored_polygon(q, tone)


static func rule(c: CanvasItem, a: Vector2, b: Vector2, opacity := .78, jewel := true) -> void:
	var dir := (b - a).normalized()
	c.draw_line(a + dir * 5, b - dir * 5, Color(BRASS, opacity * .64), 1.0, true)
	if jewel:
		diamond(c, a, 3.5, Color(GOLD, opacity))
		diamond(c, b, 3.5, Color(GOLD, opacity))


static func wash(c: CanvasItem, area: Rect2, color: Color, mid := .35) -> void:
	# 一次画完，避免另开视口。
	var a := area.position
	var b := area.end
	var m := lerpf(a.x, b.x, mid)
	var clear := Color(color, 0.0)
	c.draw_polygon(PackedVector2Array([a, Vector2(m,a.y), Vector2(m,b.y), Vector2(a.x,b.y)]), PackedColorArray([clear,color,color,clear]))
	c.draw_polygon(PackedVector2Array([Vector2(m,a.y), Vector2(b.x,a.y), b, Vector2(m,b.y)]), PackedColorArray([color,clear,clear,color]))


static func show_in(c: Control, origin := Vector2.ZERO, duration := .18) -> void:
	# 重开前复位，动效不阻塞输入。
	cancel(c)
	if reduced_motion or not c.is_inside_tree():
		return
	var base := c.position
	var tween := c.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	c.set_meta(&"_fd_motion", tween)
	if origin != Vector2.ZERO:
		c.set_meta(&"_fd_start", base)
	c.modulate.a = .08
	if origin != Vector2.ZERO:
		c.position = base + origin
	tween.set_parallel().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	if origin != Vector2.ZERO:
		tween.tween_property(c, "position", base, duration)
	tween.tween_property(c, "modulate:a", 1.0, duration * .9)
	tween.chain().tween_callback(_forget.bind(c))


static func _forget(c: Control) -> void:
	c.remove_meta(&"_fd_motion")
	if c.has_meta(&"_fd_start"):
		c.remove_meta(&"_fd_start")


static func cancel(c: Control) -> void:
	if not c.has_meta(&"_fd_motion"):
		return
	var run: Tween = c.get_meta(&"_fd_motion")
	if run and run.is_valid():
		run.kill()
		if c.has_meta(&"_fd_start"):
			c.position = c.get_meta(&"_fd_start")
	c.modulate.a = 1.0
	_forget(c)
