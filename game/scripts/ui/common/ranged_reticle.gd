extends Control
## 校场与战役共用。标记的中心和 Camera3D 投射射线的归一化坐标都是 (0.5, 0.5)。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const SHADOW := Color("100f0cbb")
var _focus := false
var _caption := ""


func _ready() -> void:
	name = "RangedReticle"
	mouse_filter = MOUSE_FILTER_IGNORE
	Ink.fill(self)
	hide()


func show_aim(phase: String, progress: float, ammo := -1) -> void:
	var focused := phase in ["hold", "release"]
	var caption := str(ammo) if ammo >= 0 else ""
	if phase == "reload" and ammo >= 0:
		caption = "装填 %d%%" % roundi(progress * 100.0)
	if not visible or focused != _focus or caption != _caption:
		_focus = focused
		_caption = caption
		show()
		queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	var k := clampf(minf(size.x / 1280.0, size.y / 720.0), 0.70, 2.4)
	var gap := (5.5 if _focus else 11.0) * k
	draw_circle(center, 2.7 * k, SHADOW, true, -1, true)
	draw_circle(center, 1.55 * k, Ink.PAPER, true, -1, true)
	for side: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN]:
		var a := center + side * gap
		var b := a + side * 5.0 * k
		draw_line(a, b, SHADOW, maxf(2.4, 2.8 * k), true)
		draw_line(a, b, Ink.PAPER, maxf(1.0, 1.2 * k), true)
	if not _caption.is_empty():
		var font := Ink.font()
		var px := maxi(12, roundi(16.0 * k))
		var width := font.get_string_size(_caption, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var pos := (center + Vector2(-width * 0.5, 38.0 * k)).round()
		draw_string_outline(font, pos, _caption, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 4, SHADOW)
		draw_string(font, pos, _caption, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Ink.PAPER)
