extends RefCounted
## 野外界面共用的墨色、铜线、印章和动作按钮。与主页共用字体及减弱动效设置。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const NIGHT := Color("111a19")
const JADE := Color("78a69c")
const EMBER := Color("b75438")


static func fade(c: CanvasItem, rect: Rect2, a: Color, b: Color, vertical := false) -> void:
	var p := rect.position
	var q := rect.end
	c.draw_polygon(PackedVector2Array([p, Vector2(q.x,p.y), q, Vector2(p.x,q.y)]),
			PackedColorArray([a, a if vertical else b, b, b if vertical else a]))


static func seal(c: CanvasItem, pos: Vector2, word: String, k: float) -> void:
	var rect := Rect2(pos, Vector2(26, 48)*k)
	c.draw_rect(rect, Color("983d2b"))
	c.draw_rect(rect.grow(-2.5*k), Color("f1bc8ba6"), false, maxf(1,k), true)
	for i in mini(word.length(),2):
		Ink.text(c, word[i], pos+Vector2(0,15+18*i)*k, 16*k, Ink.PAPER,"script",HORIZONTAL_ALIGNMENT_CENTER,26*k)


static func divider(c: CanvasItem, pos: Vector2, reach: float, k: float) -> void:
	for side in [-1,1]:
		Ink.rule(c,pos+Vector2(side*13*k,0),pos+Vector2(side*reach,0),.86)
	Ink.diamond(c,pos,5*k,Ink.GOLD,true)
	Ink.diamond(c,pos,2*k,Ink.GOLD)


static func action(parent: Control, caption: String, primary := true) -> Button:
	var btn := Ink.button(parent,caption,21,"script")
	btn.flat = false
	btn.add_theme_color_override("font_color",Ink.PAPER if primary else Ink.TEXT)
	btn.add_theme_color_override("font_focus_color",Ink.GOLD)
	btn.add_theme_color_override("font_disabled_color",Color("8e8879"))
	for state in ["normal","hover","pressed","focus","disabled"]:
		var box := StyleBoxFlat.new()
		var lit: bool = state in ["pressed","hover","focus"]
		box.bg_color = Color("823d2cf5") if primary else Color("27332f90")
		if lit:
			box.bg_color = Color("a04d32") if primary else Color("40514aec")
		if state == "focus":
			box.bg_color = Color.TRANSPARENT
		if state == "disabled":
			box.bg_color = Color("272e2d91")
		box.border_color = Ink.GOLD if lit else Color(Ink.BRASS,.62 if primary else .34)
		box.border_width_top = 1
		box.border_width_bottom = 1
		if state == "focus":
			box.border_width_left = 2
			box.border_width_right = 2
		btn.add_theme_stylebox_override(state,box)
	return btn


static func size_text(c: Control, px: float, minimum := 12) -> void:
	c.add_theme_font_size_override("font_size",maxi(minimum,roundi(px)))
