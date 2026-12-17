extends RefCounted
## 行囊与信息共用的两侧暗幕、字签和刻线。
const Ink := preload("res://scripts/core/palace_ui.gd")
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
