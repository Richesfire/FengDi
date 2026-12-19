extends RefCounted
## 同一时刻只有一个目的地。重复选择时一起替换地点、坐标、插图和操作。
signal travel_requested(point: Vector2, from_place: bool)
signal message_requested(text: String)
signal changed

const Ink := preload("res://scripts/ui/map/map_ink.gd")
const Palace := preload("res://scripts/ui/common/palace_ui.gd")
const Field := preload("res://scripts/ui/common/field_ink.gd")
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const PlaceIndex := preload("res://scripts/ui/map/place_index.gd")
var _last_panel := ""      # 上一次点开的聚落名（持久化到 user://）
const LAST_PANEL_CFG := "user://last_panel.cfg"
var places: PlaceIndex
var ui_layer: CanvasLayer
var city_panel: Control
var _debug_fresh := false
var _point := Vector2.INF
var _name := ""
var _city_radius := -1.0
var origin := Vector2.INF
var _last_size := Vector2.ZERO


func build(layer: CanvasLayer, index: PlaceIndex, fresh: bool) -> void:
	places = index
	_debug_fresh = fresh
	ui_layer = layer
	city_panel = Control.new()
	city_panel.name = "Destination"
	city_panel.hide()
	city_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	city_panel.mouse_force_pass_scroll_events = false
	ui_layer.add_child(city_panel)
	city_panel.draw.connect(_paint)
	_caption("Title",40,Palace.PAPER,"script")
	_caption("Sub",17,Palace.GOLD,"serif")
	var pic := TextureRect.new()
	pic.name = "Pic"
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	city_panel.add_child(pic)
	var desc := _caption("Desc",18,Palace.TEXT,"serif")
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	desc.add_theme_constant_override("line_spacing",6)
	desc.max_lines_visible = 3
	_caption("Distance",22,Palace.GOLD,"serif")
	_caption("Coordinates",15,Palace.MUTED,"body")
	var street := Field.action(city_panel,"前往街道")
	street.name = "Opt0"
	street.pressed.connect(_city_go.bind("street"))
	var yamen := Field.action(city_panel,"前往府衙",false)
	yamen.name = "Opt1"
	yamen.pressed.connect(_city_go.bind("yamen"))
	var fold := Palace.button(city_panel,"收起  ›",17,"body")
	fold.name = "Fold"
	fold.pressed.connect(_fold)


func _fold() -> void:
	city_panel.hide()
	changed.emit()


func _caption(id: String, px: int, tint: Color, font: String) -> Label:
	var label := Palace.label(city_panel,"",px,tint,font)
	label.name = id
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	return label


func position_panel(vs: Vector2) -> void:
	if city_panel == null or not city_panel.visible or vs == _last_size or vs.y <= 1:
		return
	_last_size = vs
	# 固定阅读宽度，按视口等比缩放。4:3、宽屏和小窗口都为底图留出空间。
	var k := minf(vs.x / 1320.0, vs.y / 810.0)
	var h := vs.y/k
	city_panel.size = Vector2(362,h)
	city_panel.scale = Vector2.ONE*k
	city_panel.position = Vector2(vs.x-362*k,0).round()
	Palace.at(city_panel.get_node("Fold"),258,23,84,38)
	Palace.at(city_panel.get_node("Title"),31,84,302,62)
	Palace.at(city_panel.get_node("Sub"),33,149,302,32)
	Palace.at(city_panel.get_node("Pic"),32,203,300,175)
	Palace.at(city_panel.get_node("Desc"),33,408,298,97)
	Palace.at(city_panel.get_node("Distance"),33,h-269,300,41)
	Palace.at(city_panel.get_node("Coordinates"),33,h-221,300,30)
	Palace.at(city_panel.get_node("Opt0"),32,h-149,300,54)
	Palace.at(city_panel.get_node("Opt1"),32,h-81,300,50)
	city_panel.queue_redraw()


func _paint() -> void:
	var h := city_panel.size.y
	Field.fade(city_panel,Rect2(-22,0,22,h),Color("0b141300"),Color("0b14135e"))
	Field.fade(city_panel,Rect2(0,0,362,h),Color("172522fa"),Color("0d1514fd"),true)
	city_panel.draw_line(Vector2(1,0),Vector2(1,h),Palace.BRASS,1.5)
	Field.seal(city_panel,Vector2(33,20),"地志",.94)
	Palace.rule(city_panel,Vector2(78,43),Vector2(248,43),.72,false)
	Palace.rule(city_panel,Vector2(33,h-291),Vector2(331,h-291),.7)
	city_panel.draw_rect(Rect2(29,200,306,181),Color(Palace.BRASS,.64),false,1)
	Palace.rule(city_panel,Vector2(32,h-170),Vector2(331,h-170),.54,false)


func _set_text(id: String, value: String) -> void:
	var label := city_panel.get_node(id) as Label
	label.text = value
	label.tooltip_text = value if value.length()>14 else ""


static func distance_text(a: Vector2, b: Vector2) -> String:
	var metres := TG.distance_m(a.x,a.y,b.x,b.y)
	if metres < 1000:
		return "%d 米" % roundi(metres)
	return "%.1f 公里" % (metres/1000.0) if metres<100000 else "%d 公里" % roundi(metres/1000.0)


static func coordinates(point: Vector2) -> String:
	return "%s %.3f°　%s %.3f°" % ["西经" if point.x<0 else "东经",absf(point.x),
			"南纬" if point.y<0 else "北纬",absf(point.y)]


func _select(title: String, point: Vector2, action: String, subtitle := "", radius := -1.0) -> void:
	_name = title
	_point = point
	_city_radius = radius
	_set_text("Title",title)
	_set_text("Sub",subtitle)
	_set_text("Desc","")
	_set_text("Distance","距此  "+distance_text(origin,point) if origin.is_finite() else "所在方位")
	_set_text("Coordinates",coordinates(point))
	var pic := city_panel.get_node("Pic") as TextureRect
	pic.texture = Ink.icon("default")
	pic.visible = pic.texture != null
	(city_panel.get_node("Opt0") as Button).text = action
	(city_panel.get_node("Opt1") as Button).visible = radius >= 0.0
	ui_layer.move_child(city_panel, ui_layer.get_child_count() - 1)
	city_panel.show()
	position_panel(ui_layer.get_viewport().get_visible_rect().size)
	Palace.show_in(pic)
	changed.emit()


func open_city(c: Dictionary) -> void:
	var nm := str(c["name"])
	_select(nm, Vector2(float(c["lon"]), float(c["lat"])), "前往街道", "城", float(c["radius"]))
	_save_last_panel(nm)
	places.refresh()
	_settle_fill_panel_row(places.by_name.get(nm, {}))


func open_village(v: Dictionary) -> void:
	_select(str(v["name"]), v["ll"], "进村", "村落")


func open_place(title: String, subtitle: String, ll: Vector2) -> void:
	_select(title, ll, "前往", subtitle)
	_save_last_panel(title)


## 重开舆图时先找上次查看的城市，未找到时显示咸阳。
func open_default() -> void:
	var nm := _load_last_panel()
	if nm != "":
		for c in TG.cities():
			if String(c["name"]) == nm:
				open_city(c)
				return
	for c in TG.cities():
		if String(c["name"]) == "咸阳":
			open_city(c)
			return

func _save_last_panel(nm: String) -> void:
	_last_panel = nm
	if _debug_fresh:
		return
	var f := FileAccess.open(LAST_PANEL_CFG, FileAccess.WRITE)
	if f != null:
		f.store_line(nm)
		f.close()


func _load_last_panel() -> String:
	if _debug_fresh or _last_panel != "":
		return _last_panel
	var f := FileAccess.open(LAST_PANEL_CFG, FileAccess.READ)
	if f == null:
		return ""
	_last_panel = f.get_line().strip_edges()
	f.close()
	return _last_panel


## 打开关城/邑/要地面板
func open_site(hit: Dictionary) -> void:
	var s: Dictionary = hit["site"]
	var era := int(s.get("era", 0))
	var era_txt := ("前%d年" % -era) if era < 0 else ("%d 年" % era)
	open_place(String(s.get("name", "")),
			"%s · %s" % [String(s.get("kind", "要地")), era_txt], hit["ll"])


## 打开汉书县面板（只要县名 + 前往；"汉县·今地"那行用户不要，去掉）
func open_county(hit: Dictionary) -> void:
	var c: Dictionary = hit["county"]
	open_place(String(c.get("n", "")), "", hit["ll"])


## 点开某个聚落（配置表行）
func open_settle(r: Dictionary) -> void:
	var nm := str(r.get("name", ""))
	var ll := Vector2(float(r.get("lon", 0.0)), float(r.get("lat", 0.0)))
	open_place(nm, "", ll)
	_settle_fill_panel_row(r)


## 按**行**填面板：重名（当前 125 组）时不会取错
func _settle_fill_panel_row(row: Dictionary) -> void:
	if row.is_empty():
		return
	var img_name := str(row.get("image", "")).strip_edges()
	if img_name == "" or img_name == "<null>":
		# 表里没填就按 kind 选图 —— 视觉表现由代码决定，不用逐行改配置表
		img_name = _kind_pic(str(row.get("kind", "")))
	if img_name.ends_with(".png"):
		img_name = img_name.substr(0, img_name.length() - 4)
	var pic := city_panel.get_node("Pic") as TextureRect
	var tex := Ink.icon(img_name)
	if tex != null:
		pic.texture = tex
		pic.show()
	var tags := PackedStringArray()
	for value in [row.get("faction"), _kind_label(row), row.get("parent"), row.get("region")]:
		if value != null and str(value) not in ["","—",_name] and not tags.has(str(value)):
			tags.append(str(value))
	_set_text("Sub"," · ".join(tags))
	# 不将策划备注、答法和内部评级放进地志。
	var lines := PackedStringArray()
	for value in [row.get("name_orig"),row.get("role")]:
		if value != null and str(value) not in ["","—",_name]:
			lines.append(str(value))
	_set_text("Desc","\n".join(lines))


## kind → 详情图（settle_images/<ascii>.png）。表里 image 有值时以表为准。
func _kind_pic(kind: String) -> String:
	var m := {"都": "settle_images/du", "城": "settle_images/cheng", "县治": "settle_images/xianzhi",
			"港": "settle_images/gang", "关": "settle_images/guan", "渡": "settle_images/dukou",
			"圣所": "settle_images/shengsuo", "陵": "settle_images/ling", "遗迹": "settle_images/yiji",
			"游牧营地": "settle_images/youmu"}
	return str(m.get(kind, "settle_images/du"))


## 显示用类型名：数据上同级（kind=县治），但西方（Pleiades 来源，id 以 pw_ 开头）
## 显示为「邑」——"县"是中国的行政制度，套在希腊小城上怪
func _kind_label(row: Dictionary) -> String:
	var k := str(row.get("kind", ""))
	if k == "县治" and str(row.get("id", "")).begins_with("pw_"):
		return "邑"
	return k


func _city_go(what: String) -> void:
	if not _point.is_finite():
		return
	var point := _point
	var label := _name
	if _city_radius >= 0.0:
		if what == "yamen":
			point.y += (_city_radius * 0.35) / 110.54
		label += " · " + ("府衙" if what == "yamen" else "街道")
	message_requested.emit("前往 %s" % label)
	travel_requested.emit(point, true)
