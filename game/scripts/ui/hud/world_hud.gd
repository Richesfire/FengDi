extends Node
const Keys := preload("res://scripts/input/bindings.gd")
## 世界常驻界面。控件与舆图同属主界面层，镜头朝向由当前观察模式提供。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Field := preload("res://scripts/ui/common/field_ink.gd")
const Mini := preload("res://scripts/ui/hud/field_minimap.gd")
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const FieldColumn := preload("res://scripts/army/field_column.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
var terrain: Node3D
var player: Node3D
var field_column: FieldColumn
var campaign: Campaign
var _yaw: Callable
var _soul := false
var hud_minimap: Mini
var compass: Control
var _compass_yaw := 1e9
var _compass_tex: GradientTexture2D
var clock_label: Label
var info_label: Label
var toast_label: Label
var city_hint: Label
var region_name := ""
var toast_timer: Timer
var soul_hint: Label
var minimap_position := Vector2(1e9, 1e9)
var _mini_yaw := 999.0


func build(ui_layer: CanvasLayer, yaw: Callable) -> void:
	_yaw = yaw
	# 方位条（上古卷轴式罗盘）
	compass = Control.new()
	compass.set_anchors_preset(Control.PRESET_CENTER_TOP)
	compass.position = Vector2(-260, 12)
	compass.size = Vector2(520, 48)
	compass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(compass)
	compass.draw.connect(_draw_compass)
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.18, 0.82, 1.0])
	g.colors = PackedColorArray([
		Color("101b1900"), Color("101b19c0"),
		Color("101b19c0"), Color("101b1900")])
	_compass_tex = GradientTexture2D.new()
	_compass_tex.gradient = g
	_compass_tex.width = 256
	_compass_tex.height = 2
	_compass_tex.fill_from = Vector2(0, 0)
	_compass_tex.fill_to = Vector2(1, 0)
	compass.visible = false

	hud_minimap = Mini.new()
	hud_minimap.name = "FieldMap"
	ui_layer.add_child(hud_minimap)
	hud_minimap.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	hud_minimap.offset_left = -216
	hud_minimap.offset_top = 20
	hud_minimap.offset_right = -20
	hud_minimap.offset_bottom = 216
	hud_minimap.hide()

	# 时辰与地理读数保留各自节点，打开舆图时随常驻界面一起隐去。
	clock_label = _line(ui_layer,24,Ink.PAPER,"serif",-92,42)
	info_label = _line(ui_layer,15,Ink.TEXT,"body",-49,29)
	city_hint = _line(ui_layer,19,Ink.GOLD,"script",-128,35)
	city_hint.hide()
	var shade := Control.new()
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.show_behind_parent = true
	clock_label.add_child(shade)
	shade.draw.connect(_draw_readout.bind(shade))

	# 灵魂模式提示
	soul_hint = Label.new()
	soul_hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	soul_hint.position = Vector2(-260, 84)
	soul_hint.size = Vector2(520, 30)
	soul_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	soul_hint.add_theme_font_size_override("font_size", 18)
	soul_hint.add_theme_color_override("font_color", Color(0.72, 0.86, 0.95))
	soul_hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	soul_hint.add_theme_constant_override("shadow_offset_x", 2)
	soul_hint.add_theme_constant_override("shadow_offset_y", 2)
	soul_hint.visible = false
	ui_layer.add_child(soul_hint)

	# 提示条（旅行耗时等）
	toast_label = Label.new()
	toast_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	toast_label.position = Vector2(-260, -110)
	toast_label.size = Vector2(520, 40)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.add_theme_font_override("font", Ink.font("serif"))
	toast_label.add_theme_font_size_override("font_size", 20)
	toast_label.add_theme_color_override("font_outline_color",Field.NIGHT)
	toast_label.add_theme_constant_override("outline_size",4)
	toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.70))
	toast_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	toast_label.add_theme_constant_override("shadow_offset_x", 2)
	toast_label.add_theme_constant_override("shadow_offset_y", 2)
	toast_label.visible = false
	ui_layer.add_child(toast_label)

	toast_timer = Timer.new()
	toast_timer.one_shot = true
	toast_timer.wait_time = 4.5
	toast_timer.timeout.connect(func() -> void: toast_label.visible = false)
	add_child(toast_timer)


func _line(parent: CanvasLayer, px: int, color: Color, face: String, y: int, h: int) -> Label:
	var line := Label.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_font_override("font",Ink.font(face))
	line.add_theme_font_size_override("font_size",px)
	line.add_theme_color_override("font_color",color)
	line.add_theme_color_override("font_shadow_color",Color("090e0df5"))
	line.add_theme_constant_override("shadow_offset_x",1)
	line.add_theme_constant_override("shadow_offset_y",2)
	line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(line)
	line.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	line.offset_left = 33
	line.offset_top = y
	line.offset_right = 633
	line.offset_bottom = y+h
	return line


func _draw_readout(c: Control) -> void:
	var shade := Color("0f1a18c8")
	var clear := Color("0f1a1800")
	c.draw_polygon(PackedVector2Array([Vector2(-33,-89),Vector2(525,-89),Vector2(525,-14),Vector2(-33,-14)]),
			PackedColorArray([clear,clear,clear,shade]))
	Field.fade(c,Rect2(-33,-14,558,106),shade,clear)
	Ink.rule(c,Vector2(-13,7),Vector2(-13,65),.92)


func _style_health() -> void:
	# 只改世界模式下原有血条的外观，生命值仍由角色更新。
	var bar := player.get_node_or_null("PlayerHUD/PlayerHealthBar") as ProgressBar
	if bar == null or bar.draw.is_connected(_health_text):
		return
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.offset_left = -260
	bar.offset_right = -31
	bar.offset_top = -42
	bar.offset_bottom = -30
	for slot in ["background","fill"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Color("121918e6") if slot=="background" else Color("a3432e")
		box.border_color = Color("bd9660")
		box.set_border_width_all(1)
		bar.add_theme_stylebox_override(slot,box)
	bar.draw.connect(_health_text.bind(bar))


func _health_text(bar: ProgressBar) -> void:
	var end := bar.size.x
	Field.fade(bar,Rect2(-36,-34,end+68,34),Color("101b1900"),Color("101b196e"))
	var title := "生命  %d%%" % roundi(bar.ratio*100.0)
	var f := Ink.font("serif")
	bar.draw_string_outline(f,Vector2(0,-10),title,HORIZONTAL_ALIGNMENT_RIGHT,end,16,4,Field.NIGHT)
	bar.draw_string(f,Vector2(0,-10),title,HORIZONTAL_ALIGNMENT_RIGHT,end,16,Ink.PAPER)
	for x: float in [0.0,end]:
		Ink.diamond(bar,Vector2(x,bar.size.y*.5),4.2,Ink.GOLD)


func bind(actor: Node3D, ground: Node3D, column: FieldColumn, state: Campaign) -> void:
	player = actor
	terrain = ground
	field_column = column
	campaign = state
	_style_health()
	hud_minimap.show()
	refresh_minimap(true)


func hide_for_map() -> Array:
	compass.hide()
	return [hud_minimap, clock_label, info_label, city_hint, soul_hint, toast_label]


func update_heading(map_open: bool, observing: bool, force := false) -> void:
	if player == null:
		return
	compass.visible = not map_open
	var yaw: float = _yaw.call()
	if force or _soul != observing or absf(yaw - _compass_yaw) > 0.0004:
		_soul = observing
		_compass_yaw = yaw
		compass.queue_redraw()


func refresh_minimap(force := false) -> void:
	if player == null:
		return
	var pos := Vector2(player.global_position.x, player.global_position.z)
	var moved := force or pos.distance_squared_to(minimap_position)>144.0 or hud_minimap.roads_changed(terrain)
	if field_column != null or moved:
		compass.queue_redraw()
	var yaw: float = _yaw.call()
	if moved or absf(yaw-_mini_yaw)>.01:
		if moved:
			minimap_position = pos
		_mini_yaw = yaw
		hud_minimap.update_view(terrain,pos,yaw,moved)


func set_region(town: Dictionary) -> void:
	if city_hint == null:
		return
	var label := ""
	if not town.is_empty():
		label = town.name
		if town.country != "":
			label += " · " + town.country
		if town.parent != "" and town.parent != town.country:
			label += " · " + town.parent
	if label != region_name:
		region_name = label
		city_hint.text = label
		city_hint.visible = label != ""


func show_guide(inside: bool, guide: String, delivering: bool, expanded: bool) -> void:
	var caption := region_name
	if inside:
		caption = "　%s 交信" % Keys.caption("post") if delivering else ""
	if guide != "":
		caption = guide if caption.is_empty() else caption + "　·　" + guide
	if expanded:
		caption = ""
	if city_hint.text != caption:
		city_hint.text = caption
		city_hint.visible = not caption.is_empty()


func update_readout(clock: String, ref_pos: Vector3, tiles: Node3D) -> void:
	if clock_label == null or terrain == null:
		return
	clock_label.text = clock
	var local := ref_pos - terrain.global_position
	var ll: Vector2 = terrain.lonlat_of(local.x, local.z)
	var clon := ll.x
	var clat := ll.y
	var h: float = TG.macro_height(clon, clat)
	if tiles != null:
		var ground: float = tiles.surface_y(ref_pos.x,ref_pos.z)
		if is_finite(ground):
			h = ground
	var b: int = TG.biome_at(clon, clat, h)
	var lf: int = TG.landform_kind(clon, clat, h)
	info_label.text = "%s %.4f°  %s %.4f°   海拔 %d 米   %s · %s" % [
			"西经" if clon<0 else "东经", absf(clon), "南纬" if clat<0 else "北纬", absf(clat), roundi(h), TG.biome_name(b), TG.LF_NAMES[clampi(lf, 0, TG.LF_COUNT - 1)]]


func toast(s: String) -> void:
	if toast_label == null:
		return
	toast_label.text = s
	toast_label.visible = true
	toast_timer.start()


static func heading_degrees(yaw: float) -> float:
	return fposmod(-rad_to_deg(yaw), 360.0)


## 罗盘和小地图统一使用地表投影，以玩家为中心，兼顾跨越经度边界的情况。
func city_offset(city: Dictionary) -> Vector2:
	var position_xz: Vector2 = terrain.world_xz(float(city["lon"]), float(city["lat"]))
	return position_xz - Vector2(player.global_position.x, player.global_position.z)


## 与野外队伍使用相同的地表投影和行军偏移。进城后也能看出该往哪个方向出门。
func tracked_offset() -> Vector2:
	if _soul or campaign == null or terrain == null or player == null or campaign.active_battle:
		return Vector2.ZERO
	var parties := campaign.parties
	var row: Dictionary = parties.groups.get(parties.tracking,{})
	if row.is_empty() or row.units.is_empty():
		return Vector2.ZERO
	return city_offset(row) + Vector2(row.dx,row.dz)


func _draw_trail(heading: float, cx: float, ppd: float) -> void:
	var at := tracked_offset()
	if at.length_squared() < 1.0:
		return
	var parties := campaign.parties
	var status := parties.status(parties.groups[parties.tracking])
	var tint := Color("ff9774") if status == "敌对" else (Color("9ddabb") if status == "友军" else Ink.PAPER)
	var angle := wrapf(rad_to_deg(atan2(at.x,-at.y))-heading,-180.0,180.0)
	var mark := Vector2(cx+clampf(angle,-98.0,98.0)*ppd,7.0)
	# 城池用金点，追踪目标用大菱与尖角。转出视野后，尖角改指向最近的一侧。
	var towards := Vector2.DOWN if absf(angle)<=98.0 else Vector2(signf(angle),0.0)
	var side := towards.orthogonal()
	var tip := mark+towards*10.0
	var chevron := PackedVector2Array([tip-side*4.0,tip+towards*4.0,tip+side*4.0])
	compass.draw_polyline(chevron,Field.NIGHT,4.5,true)
	compass.draw_polyline(chevron,tint,2.1,true)
	Ink.diamond(compass,mark,9.0,Field.NIGHT)
	Ink.diamond(compass,mark,7.0,tint)
	Ink.diamond(compass,mark,4.0,Field.NIGHT)
	Ink.diamond(compass,mark,2.0,Ink.PAPER)


func _draw_compass() -> void:
	if player == null:
		return
	var w: float = compass.size.x
	var h: float = compass.size.y
	var cx := w * 0.5
	var cy := h * 0.5
	var ppd := 2.4          # 像素 / 度
	var heading := heading_degrees(_yaw.call())

	# 底板（两端渐隐）
	compass.draw_texture_rect(_compass_tex, Rect2(0, 4, w, h - 4), false)
	compass.draw_line(Vector2(cx - 210, h - 2), Vector2(cx + 210, h - 2), Color(0.72, 0.62, 0.40, 0.40), 1.0)

	var font: Font = Ink.font("script")
	var fsz := 17

	# 刻度：每 15° 一根，45° 的写方位名
	for deg in range(0, 360, 15):
		var d := fposmod(float(deg) - heading + 180.0, 360.0) - 180.0
		if absf(d) > 100.0:
			continue
		var x := cx + d * ppd
		var major := deg % 45 == 0
		var col := Color(0.92, 0.84, 0.62, 0.92 if major else 0.45)
		var len := 7.0 if major else 4.0
		compass.draw_line(Vector2(x, h - 4), Vector2(x, h - 4 - len), col, 1.5 if major else 1.0)
		if major:
			var nm: String = ["北", "东北", "东", "东南", "南", "西南", "西", "西北"][deg / 45]
			var ts: Vector2 = font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz)
			compass.draw_string(font, Vector2(x - ts.x * 0.5, h - 14), nm,
					HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color(0.95, 0.88, 0.68, 0.95))

	Ink.diamond(compass,Vector2(cx,h-2),6,Field.NIGHT)
	Ink.diamond(compass,Vector2(cx,h-2),5.5,Ink.GOLD,true)
	Ink.diamond(compass,Vector2(cx,h-2),2.4,Ink.PAPER)

	# 城市方向使用玩家当前位置，行进时地形原点保持不变。
	var last_mark := {}
	for city in TG.cities():
		var offset := city_offset(city)
		if offset.length_squared()<1:
			continue
		var brg := rad_to_deg(atan2(offset.x, -offset.y))
		var d2 := fposmod(brg - heading + 180.0, 360.0) - 180.0
		if absf(d2) > 105.0:
			continue
		var mx := cx + d2 * ppd
		var slot := roundi(mx/12)
		if not last_mark.has(slot):
			Ink.diamond(compass,Vector2(mx,8),3.5,Ink.GOLD)
			last_mark[slot] = true

	_draw_trail(heading,cx,ppd)
	if field_column != null and not _soul:
		var at := field_column.waiting_offset()
		if at.length()>6.0:
			var relative := wrapf(rad_to_deg(atan2(at.x,-at.y))-heading,-180,180)
			var x := cx+clampf(relative,-81.0,81.0)*ppd
			var label := ("马车" if campaign.carts>0 else "部队")+"  %d 米" % roundi(at.length())
			if absf(relative)>81.0:
				label = "‹  "+label if relative<0.0 else label+"  ›"
			var tint := Color("f2d49a")
			var span := font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x
			var text_at := Vector2(x-span*0.5,h+26.0)
			compass.draw_string_outline(font,text_at,label,HORIZONTAL_ALIGNMENT_LEFT,-1,15,4,Color("161817"))
			compass.draw_string(font,text_at,label,HORIZONTAL_ALIGNMENT_LEFT,-1,15,tint)
			if absf(relative)<=81.0:
				var marker := Vector2(x,h+4.0)
				compass.draw_circle(marker,4.5,Color("20180e"))
				compass.draw_circle(marker,3.5,tint,false,1.4,true)
				compass.draw_circle(marker,1.2,tint)
