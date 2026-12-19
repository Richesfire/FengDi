extends RefCounted
## 行囊与信息共用的两侧暗幕、字签和刻线。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const VEIL := preload("res://shaders/journey_veil.gdshader")
const SIZE := Vector2(1280, 720)


static func veil(reverse := false) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = VEIL
	mat.set_shader_parameter("reverse_side", reverse)
	return mat


static func open_button(b: Button, selected := false, px := 20) -> Button:
	b.add_theme_font_override("font", Ink.font("script"))
	b.add_theme_font_size_override("font_size", px)
	b.add_theme_color_override("font_color", Ink.PAPER if selected else Ink.MUTED)
	b.add_theme_color_override("font_hover_color", Color("ffdd9e"))
	b.add_theme_color_override("font_pressed_color", Color("ffe9c7"))
	b.add_theme_color_override("font_disabled_color", Color("928977"))
	for state in ["normal", "disabled", "focus", "pressed", "hover", "hover_pressed"]:
		b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	return b


static func mark(b: Button, active: bool) -> void:
	b.set_meta("chosen", active)
	b.add_theme_color_override("font_color", Ink.PAPER if active else Ink.MUTED)
	b.queue_redraw()


static func accent(b: Button) -> void:
	b.draw.connect(func():
		if not b.get_meta("chosen", false) and not b.is_hovered():
			return
		var y := b.size.y - 2.0
		Ink.wash(b, Rect2(0, 1, b.size.x, y), Color("a3834c23"), .5)
		Ink.rule(b, Vector2(12, y), Vector2(b.size.x - 12, y), .67, false)
		Ink.diamond(b, Vector2(b.size.x * .5, y), 3.2, Ink.GOLD))


static func edge(parent: Control, a: Vector2, b: Vector2) -> void:
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(layer)
	layer.draw.connect(func(): Ink.rule(layer, a, b, .70))

const PRIMARY := 184.0
const SECONDARY := 344.0
const STRIPS := PRIMARY + SECONDARY


## 物品和信息共用同一张底。仅翻转两栏的位置，文字与图标仍正常阅读。
static func bands(parent: Control, reverse := false) -> void:
	for outer in [true, false]:
		var band := ColorRect.new()
		band.name = "PrimaryBand" if outer else "SecondaryBand"
		band.mouse_filter = Control.MOUSE_FILTER_IGNORE
		band.color = Color("101514e8") if outer else Color("151916d8")
		parent.add_child(band)
		var inset := 0.0 if outer else PRIMARY
		var span := PRIMARY if outer else SECONDARY
		var edge_x := 0.0 if reverse else span
		band.anchor_left = 1.0 if reverse else 0.0
		band.anchor_right = band.anchor_left
		band.offset_left = -(inset + span) if reverse else inset
		band.offset_right = -inset if reverse else inset + span
		# 逻辑画布在窄屏垂直居中，延展两端至可见视口，接缝始终贯通。
		var fit := func():
			var v := parent.get_viewport_rect().size
			var scale_ := minf(v.x / SIZE.x, v.y / SIZE.y)
			var bleed := ceilf(maxf(0.0, v.y / maxf(.001, scale_) - SIZE.y) * .5) + 2.0
			band.offset_top = -bleed
			band.offset_bottom = SIZE.y + bleed
		fit.call()
		band.get_viewport().size_changed.connect(fit)
		band.tree_exiting.connect(func():
			var view := band.get_viewport()
			if view and view.size_changed.is_connected(fit):
				view.size_changed.disconnect(fit), CONNECT_ONE_SHOT)
		band.draw.connect(func():
			var end := band.size.y
			band.draw_line(Vector2(edge_x, 0), Vector2(edge_x, end), Color("a78b5a5e"), 1.0)
			if outer:
				var inset_x := edge_x + (4 if reverse else -4)
				band.draw_line(Vector2(inset_x, 0), Vector2(inset_x, end), Color("a78b5a24"), 1.0))
