extends RefCounted
## 同一时刻只有一个目的地。重复选择时一起替换地点、坐标、插图和操作。
signal travel_requested(point: Vector2, from_place: bool)
signal message_requested(text: String)
signal changed

const Ink := preload("res://scripts/ui/map/map_ink.gd")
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


func build(layer: CanvasLayer, index: PlaceIndex, fresh: bool) -> void:
	places = index
	_debug_fresh = fresh
	ui_layer = layer
	city_panel = Control.new()
	# 贴右上角（不随地图缩放移动）
	city_panel.anchor_left = 1.0
	city_panel.anchor_top = 0.0
	city_panel.anchor_right = 1.0
	city_panel.anchor_bottom = 0.0
	city_panel.offset_left = -316.0
	city_panel.offset_top = 8.0
	city_panel.offset_right = -16.0
	city_panel.offset_bottom = 438.0
	city_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	city_panel.visible = false
	ui_layer.add_child(city_panel)
	var cp_bg := Panel.new()
	cp_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var cp_st := StyleBoxFlat.new()
	cp_st.bg_color = Color(0.12, 0.10, 0.07, 0.97)
	cp_st.border_color = Color(0.62, 0.50, 0.28)
	cp_st.set_border_width_all(2)
	cp_st.set_corner_radius_all(3)
	cp_bg.add_theme_stylebox_override("panel", cp_st)
	city_panel.add_child(cp_bg)
	var cp_title := Label.new()
	cp_title.name = "Title"
	cp_title.position = Vector2(0, 12)
	cp_title.size = Vector2(300, 34)
	cp_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cp_title.add_theme_font_size_override("font_size", 22)
	cp_title.add_theme_color_override("font_color", Color(0.94, 0.84, 0.58))
	city_panel.add_child(cp_title)
	# 副标题：关城/邑的类别与年代（城市与村庄留空）
	var cp_sub := Label.new()
	cp_sub.name = "Sub"
	# 展示图（定居点详情页的图，之后按配置表的 image 字段换）
	var cp_pic := TextureRect.new()
	cp_pic.name = "Pic"
	cp_pic.position = Vector2(16, 64)
	cp_pic.size = Vector2(268, 146)
	cp_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cp_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	cp_pic.texture = Ink.icon("city")
	city_panel.add_child(cp_pic)
	cp_sub.position = Vector2(0, 46)
	cp_sub.size = Vector2(300, 16)
	cp_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cp_sub.clip_text = true
	cp_sub.add_theme_font_size_override("font_size", 12)
	cp_sub.add_theme_color_override("font_color", Color(0.74, 0.66, 0.50))
	city_panel.add_child(cp_sub)
	var cp_desc := Label.new()
	cp_desc.name = "Desc"
	cp_desc.position = Vector2(18, 220)
	cp_desc.size = Vector2(264, 78)
	cp_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cp_desc.add_theme_font_size_override("font_size", 14)
	cp_desc.add_theme_color_override("font_color", Color(0.80, 0.73, 0.58))
	city_panel.add_child(cp_desc)
	for i in 2:
		var b := Button.new()
		b.name = "Opt%d" % i
		b.position = Vector2(24, 244 + i * 50)
		b.size = Vector2(252, 38)
		b.add_theme_font_size_override("font_size", 17)
		b.add_theme_color_override("font_color", Color(0.90, 0.82, 0.60))
		var bs := StyleBoxFlat.new()
		bs.bg_color = Color(0.20, 0.16, 0.11, 0.95)
		bs.border_color = Color(0.46, 0.37, 0.22)
		bs.set_border_width_all(1)
		b.add_theme_stylebox_override("normal", bs)
		var bh := bs.duplicate() as StyleBoxFlat
		bh.bg_color = Color(0.42, 0.24, 0.15, 0.98)
		bh.border_color = Color(0.72, 0.58, 0.32)
		b.add_theme_stylebox_override("hover", bh)
		b.add_theme_stylebox_override("pressed", bh)
		city_panel.add_child(b)
	city_panel.get_node("Opt0").text = "快速前往"
	city_panel.get_node("Opt1").text = "查看详情"
	city_panel.get_node("Opt0").pressed.connect(func() -> void: _city_go("street"))
	city_panel.get_node("Opt1").pressed.connect(func() -> void: _city_go("yamen"))
	city_panel.visible = false


func position_panel(vs: Vector2) -> void:
	if city_panel == null or not city_panel.visible:
		return
	var sz := city_panel.size
	# 贴地图内容区右上角
	var p := Vector2(vs.x - sz.x - 16.0, 16.0)
	p.x = clampf(p.x, 8.0, maxf(8.0, vs.x - sz.x - 8.0))
	p.y = clampf(p.y, 8.0, maxf(8.0, vs.y - sz.y - 8.0))
	city_panel.position = p


func _select(title: String, point: Vector2, action: String, subtitle := "", radius := -1.0) -> void:
	_name = title
	_point = point
	_city_radius = radius
	(city_panel.get_node("Title") as Label).text = title
	(city_panel.get_node("Sub") as Label).text = subtitle
	(city_panel.get_node("Desc") as Label).text = ""
	var pic := city_panel.get_node("Pic") as TextureRect
	pic.texture = null
	pic.hide()
	(city_panel.get_node("Opt0") as Button).text = action
	(city_panel.get_node("Opt1") as Button).visible = radius >= 0.0
	ui_layer.move_child(city_panel, ui_layer.get_child_count() - 1)
	city_panel.offset_bottom = 356.0
	city_panel.show()
	changed.emit()


func open_city(c: Dictionary) -> void:
	var nm := str(c["name"])
	_select(nm, Vector2(float(c["lon"]), float(c["lat"])), "快速前往", "", float(c["radius"]))
	_save_last_panel(nm)
	places.refresh()
	_settle_fill_panel_row(places.by_name.get(nm, {}))


func open_village(v: Dictionary) -> void:
	_select(str(v["name"]), v["ll"], "进村")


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
	if pic != null:
		var tex := Ink.icon(img_name)
		pic.texture = tex
		pic.visible = tex != null
	var par := str(row.get("parent", ""))
	var reg := str(row.get("region", ""))
	var desc := city_panel.get_node("Desc") as Label
	if desc != null:
		var note := str(row.get("note", ""))
		if note == "<null>":
			note = ""
		desc.text = note
	var sub := city_panel.get_node("Sub") as Label
	if sub != null:
		# 外文名放最前（中文名下面一行小字的效果），再接 势力 · 类型 · 答法
		var fac := str(row.get("faction", ""))
		var ans := str(row.get("answer", ""))
		var orig := str(row.get("name_orig", ""))
		var bits: Array = []
		if orig != "" and orig != "<null>":
			bits.append(orig)
		if fac != "" and fac != "<null>":
			bits.append(fac)
		var kd_show := _kind_label(row)
		if kd_show != "" and kd_show != "<null>":
			bits.append(kd_show)
		if ans != "" and ans != "<null>" and ans != "—":
			bits.append("答法「%s」" % ans)
		if par != "" and par != "<null>":
			bits.append(par)
		if reg != "" and reg != "<null>":
			bits.append(reg)
		sub.text = " · ".join(bits)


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
