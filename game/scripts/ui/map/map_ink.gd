extends RefCounted
## 卷轴、布纹、聚落图标与缺图时的剪影。只在舆图画布的 draw 回调中绘制。
var map_root: Control
const ICON_DIR := "res://assets/map_icons"
static var _icon_cache := {}


static func clear_cache() -> void:
	_icon_cache.clear()


static func icon(kind: String) -> Texture2D:
	if _icon_cache.has(kind):
		return _icon_cache[kind]
	var path := ICON_DIR + "/" + kind + ".png"
	if kind.begins_with("settle_images/") or kind == "default":
		path = "res://assets/" + (kind if kind.begins_with("settle_images/") else "settle_images/" + kind) + ".png"
	var tex := load(path) as Texture2D if ResourceLoader.exists(path) else null
	_icon_cache[kind] = tex
	return tex


## 左右轴杆：接到布帛两侧
func draw_scroll_rollers(sr: Rect2, map_zoom: float) -> void:
	var rod_w: float = clampf(20.0 * map_zoom, 12.0, 120.0)
	var over: float = clampf(10.0 * map_zoom, 6.0, 70.0)
	for side in 2:
		var x: float = sr.position.x - rod_w if side == 0 else sr.position.x + sr.size.x
		var top := sr.position.y - over
		var bot := sr.position.y + sr.size.y + over
		map_root.draw_rect(Rect2(x, top, rod_w, bot - top), Color(0.28, 0.21, 0.13))
		map_root.draw_rect(Rect2(x + 3, top, rod_w - 6, bot - top), Color(0.40, 0.42, 0.18))
		map_root.draw_rect(Rect2(x + 7, top, 3, bot - top), Color(0.52, 0.40, 0.24, 0.7))
		for yy in [top - 7.0, bot]:
			map_root.draw_rect(Rect2(x - 3, yy, rod_w + 6, 11), Color(0.24, 0.18, 0.11))
			map_root.draw_rect(Rect2(x - 3, yy, rod_w + 6, 11), Color(0.58, 0.46, 0.26), false, 1.4)


## 布纹平铺纹理（1 格 = 8px，只画一条线）。以前用 while 循环每 7px 画一条线，
## 高倍时卷轴宽 17 万像素 → 两万五千条线 → 开图首帧 48 ms。
static var _brocade_v: ImageTexture
static var _brocade_h: ImageTexture


func _brocade_tex(vertical: bool) -> ImageTexture:
	if vertical and _brocade_v != null:
		return _brocade_v
	if not vertical and _brocade_h != null:
		return _brocade_h
	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := Color(0.54, 0.43, 0.27, 0.42) if vertical else Color(0.70, 0.58, 0.40, 0.22)
	for i in 8:
		if vertical:
			img.set_pixel(0, i, c)
		else:
			img.set_pixel(i, 0, c)
	var t := ImageTexture.create_from_image(img)
	if vertical:
		_brocade_v = t
	else:
		_brocade_h = t
	return t


## 布帛：左右宽、上下窄，四块拼接，不加内框
func draw_brocade(sr: Rect2, pad_x: float, pad_y: float) -> void:
	var cloth := Color(0.60, 0.49, 0.32)
	map_root.draw_rect(Rect2(sr.position, Vector2(sr.size.x, pad_y)), cloth)
	map_root.draw_rect(Rect2(sr.position + Vector2(0, sr.size.y - pad_y), Vector2(sr.size.x, pad_y)), cloth)
	map_root.draw_rect(Rect2(sr.position + Vector2(0, pad_y), Vector2(pad_x, sr.size.y - pad_y * 2.0)), cloth)
	map_root.draw_rect(Rect2(sr.position + Vector2(sr.size.x - pad_x, pad_y), Vector2(pad_x, sr.size.y - pad_y * 2.0)), cloth)

	# 上下两条布纹（竖线）+ 左右两条布纹（横线）
	map_root.draw_texture_rect(_brocade_tex(true),
			Rect2(sr.position, Vector2(sr.size.x, pad_y)), true)
	map_root.draw_texture_rect(_brocade_tex(true),
			Rect2(sr.position + Vector2(0, sr.size.y - pad_y), Vector2(sr.size.x, pad_y)), true)
	map_root.draw_texture_rect(_brocade_tex(false),
			Rect2(sr.position + Vector2(0, pad_y), Vector2(pad_x, sr.size.y - pad_y * 2.0)), true)
	map_root.draw_texture_rect(_brocade_tex(false),
			Rect2(sr.position + Vector2(sr.size.x - pad_x, pad_y),
					Vector2(pad_x, sr.size.y - pad_y * 2.0)), true)

	map_root.draw_rect(sr, Color(0.22, 0.16, 0.10, 0.9), false, 2.0)


## 聚落标记：没有图标贴图时按 kind 画不同形状（尺寸随 sz）
func settle_mark(kind: String, p: Vector2, sz: float, col: Color, hollow: bool) -> void:
	var r := maxf(sz * 0.58, 3.0)     # 放大 15%：小尺寸下也看得出是个城
	match kind:
		"县治":
			var w2 := r * 1.25
			var ht2 := p.y - r * 0.15
			var hb2 := p.y + r * 0.72
			if hollow:
				map_root.draw_rect(Rect2(p.x - w2, ht2, w2 * 2.0, hb2 - ht2), col, false, 1.3)
			elif r >= 4.0:
				# 放得很大：城墙 + 三个垛口 + 门洞（此时屏上只有几十个，画细一点不亏）
				map_root.draw_rect(Rect2(p.x - w2, ht2, w2 * 2.0, hb2 - ht2), col)
				for i in 3:
					var cx2 := p.x - w2 + (float(i) * 2.0 + 0.5) * (w2 * 2.0 / 6.0)
					map_root.draw_rect(Rect2(cx2 - w2 * 0.22, ht2 - r * 0.26, w2 * 0.44, r * 0.26), col)
				map_root.draw_rect(Rect2(p.x - w2 * 0.2, hb2 - r * 0.34, w2 * 0.4, r * 0.34), Color(0.20, 0.16, 0.12, 0.85))
			else:
				# 小尺寸：两次绘制（墙 + 女墙），1200 个也不拖慢
				map_root.draw_rect(Rect2(p.x - w2, ht2, w2 * 2.0, hb2 - ht2), col)
				map_root.draw_rect(Rect2(p.x - w2 * 1.12, ht2 - r * 0.26, w2 * 2.24, r * 0.26), col)
		"都", "城":
			# 城池剪影：夯土城墙 + 垛口 + 城楼（都=三门楼，城=一门楼，县治=无楼）+ 门洞
			var k := 1.0
			var w := r * 2.1 * k
			var ht := p.y - r * 0.25 * k      # 墙顶
			var hb := p.y + r * 1.05 * k      # 墙底
			var wall := Rect2(p.x - w, ht, w * 2.0, hb - ht)
			if hollow:
				map_root.draw_rect(wall, col, false, 1.5)
			else:
				map_root.draw_rect(wall, col)
			# 垛口
			var n := 5 if kind == "都" else (4 if kind == "城" else 2)
			var step := (w * 2.0) / float(n * 2 - 1)
			for i in n:
				var cx := wall.position.x + float(i) * step * 2.0
				var cr := Rect2(cx, ht - r * 0.34 * k, step, r * 0.34 * k)
				if hollow:
					map_root.draw_rect(cr, col, false, 1.2)
				else:
					map_root.draw_rect(cr, col)
			# 城楼
			if kind != "县治":
				_tower_glyph(p.x, ht, r * 0.95, r * 0.95, col, hollow)
				if kind == "都":
					_tower_glyph(p.x - w * 0.72, ht, r * 0.7, r * 0.7, col, hollow)
					_tower_glyph(p.x + w * 0.72, ht, r * 0.7, r * 0.7, col, hollow)
			# 门洞（挖空效果：用底图色的近似 —— 这里改用透明缺口不好做，改成描边小门）
			if not hollow:
				map_root.draw_rect(Rect2(p.x - r * 0.24, hb - r * 0.55, r * 0.48, r * 0.55), Color(0.20, 0.16, 0.12, 0.85))
		"关":
			# 城门：两柱 + 横楣
			map_root.draw_rect(Rect2(p.x - r * 1.2, p.y - r * 0.9, r * 0.5, r * 2.0), col)
			map_root.draw_rect(Rect2(p.x + r * 0.7, p.y - r * 0.9, r * 0.5, r * 2.0), col)
			map_root.draw_rect(Rect2(p.x - r * 1.35, p.y - r * 1.15, r * 2.7, r * 0.45), col)
		"港":
			# 锚
			map_root.draw_line(p + Vector2(0, -r * 1.1), p + Vector2(0, r * 1.0), col, maxf(r * 0.28, 1.3))
			map_root.draw_line(p + Vector2(-r * 0.8, -r * 0.7), p + Vector2(r * 0.8, -r * 0.7), col, maxf(r * 0.24, 1.2))
			map_root.draw_arc(p + Vector2(0, r * 0.15), r * 0.9, 0.35, PI - 0.35, 14, col, maxf(r * 0.26, 1.3))
		"渡":
			for dy in [-r * 0.5, r * 0.15]:
				map_root.draw_line(p + Vector2(-r * 1.1, dy), p + Vector2(r * 1.1, dy), col, maxf(r * 0.26, 1.2))
		"圣所":
			# 神庙：山墙 + 柱
			var ped := PackedVector2Array([p + Vector2(0, -r * 1.2), p + Vector2(r * 1.1, -r * 0.2), p + Vector2(-r * 1.1, -r * 0.2)])
			if hollow:
				map_root.draw_polyline(PackedVector2Array([ped[0], ped[1], ped[2], ped[0]]), col, 1.4)
			else:
				map_root.draw_colored_polygon(ped, col)
			for i in 3:
				var cx := p.x + (float(i) - 1.0) * r * 0.62
				map_root.draw_line(Vector2(cx, p.y - r * 0.2), Vector2(cx, p.y + r * 1.0), col, maxf(r * 0.22, 1.1))
		"陵":
			var mt := PackedVector2Array([p + Vector2(0, -r * 1.1), p + Vector2(r * 1.35, r * 0.9), p + Vector2(-r * 1.35, r * 0.9)])
			if hollow:
				map_root.draw_polyline(PackedVector2Array([mt[0], mt[1], mt[2], mt[0]]), col, 1.5)
			else:
				map_root.draw_colored_polygon(mt, col)
		"遗迹":
			for i in 2:
				var cx := p.x + (float(i) - 0.5) * r * 1.2
				var top := p.y - r * (0.8 if i == 0 else 0.45)
				map_root.draw_rect(Rect2(cx - r * 0.22, top, r * 0.44, p.y + r * 0.9 - top), col)
		"游牧营地":
			map_root.draw_polyline(PackedVector2Array([
					p + Vector2(-r * 1.2, r * 0.95), p + Vector2(0, -r * 1.05), p + Vector2(r * 1.2, r * 0.95)]),
					col, maxf(r * 0.24, 1.2))
			map_root.draw_line(p + Vector2(0, -r * 1.05), p + Vector2(0, r * 0.95), col, maxf(r * 0.2, 1.0))
		_:
			if hollow:
				map_root.draw_arc(p, r * 0.95, 0.0, TAU, 16, col, 1.6)
			else:
				map_root.draw_circle(p, r * 0.62, col)


## 城楼：夯土台 + 翘檐屋顶
func _tower_glyph(cx: float, ybase: float, w: float, h: float, col: Color, hollow: bool) -> void:
	var body := Rect2(cx - w * 0.5, ybase - h, w, h)
	if hollow:
		map_root.draw_rect(body, col, false, 1.3)
	else:
		map_root.draw_rect(body, col)
	var roof := PackedVector2Array([
			Vector2(cx - w * 0.72, ybase - h),
			Vector2(cx + w * 0.72, ybase - h),
			Vector2(cx + w * 0.5, ybase - h * 1.42),
			Vector2(cx - w * 0.5, ybase - h * 1.42)])
	if hollow:
		map_root.draw_polyline(PackedVector2Array([roof[0], roof[1], roof[2], roof[3], roof[0]]), col, 1.3)
	else:
		map_root.draw_colored_polygon(roof, col)
