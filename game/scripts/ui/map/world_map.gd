extends Node
const Keys := preload("res://scripts/input/bindings.gd")
## 舆图界面。主场景负责暂停角色、切换镜头和执行旅行。这里只发出玩家选择的目的地。
signal travel_requested(point: Vector2, from_place: bool)
signal message_requested(text: String)

const Palace := preload("res://scripts/ui/common/palace_ui.gd")
const Field := preload("res://scripts/ui/common/field_ink.gd")
const GP := preload("res://scripts/core/game_paths.gd")
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const PlaceIndex := preload("res://scripts/ui/map/place_index.gd")
const Ink := preload("res://scripts/ui/map/map_ink.gd")
const Destination := preload("res://scripts/ui/map/map_destination.gd")
var places := PlaceIndex.new()
var ink := Ink.new()
var destination := Destination.new()
var city_panel: Control:
	get: return destination.city_panel
var _fresh := false
var ui_layer: CanvasLayer
var map_open := false
var locate_player: Callable
var _flags: Dictionary
var _argv: PackedStringArray
## 世界地图逻辑尺寸（屏幕矩形按它算；纹理可以更高清地拉伸上去）
const LAT_LIMIT := 85.0      # 裁掉极区（等距圆柱在极点会拉伸）
## 启动先用这个分辨率快速出图，再在后台线程烘高清版
const MAP_BOOT_W := 1024
const MAP_BOOT_H := 512
const MAP_HI_W := 4096
const MAP_HI_H := 2048
var map_root: Control
var _map_thread: Thread
var _map_hi_done := false
var _map_hi: Array = []
var map_surface: ColorRect
var map_view: Control
var map_hydro: Control
var _tm := {}
var _tm_n := 0
var _content_w := 1.0
var _content_h := 1.0
var _hover: Dictionary = {}
var _pin_probed := false
var map_backdrop: TextureRect
var _map_shader_ok := false
var _map_mat: ShaderMaterial
var pin_ll := Vector2(INF, INF)   # 旅行标：经纬度（钉在地图上）
var has_pin := false
var dragging := false
var _press_pos := Vector2.ZERO
var pin_drag := false
var _world_tex: ImageTexture = null
var _shade_tex: ImageTexture = null
var _detail_dbg := 0
var _pan_test := Vector2.ZERO       # --pan=dx,dy：开图 5 秒后平移这么多像素（测流式）
var _zoom_test := 0.0               # --zoomto=Z：开图 5 秒后切到这个倍率
var _pan_acc := 0.0
var map_center := Vector2(113.72, 36.00)   # 地图中心经纬度
# 第一次俯视落到玩家周边。再次打开沿用上次倍率，缩到整卷时显示世界全貌。
var map_zoom := 16.0


func configure(locate: Callable, flags: Dictionary, args: PackedStringArray, fresh: bool) -> void:
	places.refreshed.connect(_invalidate_layout)
	locate_player = locate
	_flags = flags
	_argv = args
	_fresh = fresh
	destination.travel_requested.connect(travel_requested.emit)
	destination.message_requested.connect(message_requested.emit)
	destination.changed.connect(_redraw)


func _redraw() -> void:
	if map_root:
		map_root.queue_redraw()


func build_panel(layer: CanvasLayer) -> void:
	ui_layer = layer
	destination.build(layer, places, _fresh)


func _invalidate_layout() -> void:
	_layout_key = ""
	_settle_order.clear()
	_settle_pos.clear()
	_settle_vis.clear()


func build_layers() -> void:
	# 帐内背景：暗暖色渐变 + 四角压暗，遮住后面的三维世界
	map_backdrop = TextureRect.new()
	map_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_backdrop.stretch_mode = TextureRect.STRETCH_SCALE
	map_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg_grad := Gradient.new()
	bg_grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	bg_grad.colors = PackedColorArray([
		Color(0.22, 0.15, 0.10), Color(0.11, 0.075, 0.05), Color(0.035, 0.028, 0.020)])
	var bg_tex := GradientTexture2D.new()
	bg_tex.gradient = bg_grad
	bg_tex.fill = GradientTexture2D.FILL_RADIAL
	bg_tex.fill_from = Vector2(0.5, 0.42)
	bg_tex.fill_to = Vector2(1.1, 0.42)
	bg_tex.width = 256
	bg_tex.height = 256
	map_backdrop.texture = bg_tex
	map_backdrop.visible = false
	ui_layer.add_child(map_backdrop)

	# 水系层（裁剪到内容区，单次绘制）
	map_hydro = Control.new()
	map_hydro.clip_contents = true
	map_hydro.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_hydro.draw.connect(_draw_hydro_layer)
	map_hydro.visible = false
	ui_layer.add_child(map_hydro)

	# 卷轴内容区（裁剪，超出部分不显示）
	map_view = Control.new()
	map_view.clip_contents = true
	map_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(map_view)

	# 大地图：着色器直绘（逐像素读高程），失败再退回烘焙纹理
	map_surface = ColorRect.new()
	map_surface.color = Color(0.26, 0.33, 0.40, 1.0)   # 边缘 1px 用海色，避免白线
	map_surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_surface.visible = false
	map_view.add_child(map_surface)
	if map_hydro != null:
		ui_layer.move_child(map_hydro, map_view.get_index() + 1)
	_setup_map_shader()

	# 大地图（标记/经纬网/边框画在这一层，位于 map_surface 之上）
	map_root = Control.new()
	ink.map_root = map_root
	map_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_root.visible = false
	map_root.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	map_root.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED   # 布纹用平铺贴图画
	ui_layer.add_child(map_root)
	map_root.draw.connect(_draw_map)


func open(here: Vector2) -> void:
	map_open = true
	map_hydro.show()
	map_root.show()
	map_backdrop.show()
	pin_drag = false
	map_center = _opening_center(here, get_viewport().get_visible_rect().size)
	_clamp_map_center()
	_clear_hover()
	Ink.clear_cache()
	destination.origin = here
	destination.open_default()
	map_root.queue_redraw()


func close() -> bool:
	if not map_open:
		return false
	map_open = false
	for control: Control in [city_panel, map_hydro, map_root, map_backdrop, map_surface]:
		control.hide()
	pin_drag = false
	dragging = false
	return true


func transition_layers() -> Array:
	return [map_backdrop, map_view, map_hydro, map_root, city_panel]


func tick(delta: float) -> void:
	_poll_map_thread()
	_pan_probe(delta)


func _exit_tree() -> void:
	if _map_thread != null and _map_thread.is_started():
		_map_thread.wait_to_finish()


func _clear_hover() -> void:
	if not _hover.is_empty() or not _hover_id.is_empty():
		_hover = {}
		_hover_id = ""
		_redraw()


func handle_input(e: InputEvent) -> void:
	# 主场景先收到 _input，面板按钮随后才收到 GUI 事件。这里不吞事件。
	if e is InputEventMouse and city_panel != null and city_panel.visible and city_panel.get_global_rect().has_point(e.position):
		_clear_hover()
		if e is InputEventMouseButton and not e.pressed:
			if e.button_index == MOUSE_BUTTON_LEFT:
				dragging = false
			elif e.button_index == MOUSE_BUTTON_RIGHT:
				pin_drag = false
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif pin_drag:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_clear_hover()
				_press_pos = mb.position
				dragging = true          # 按下就允许拖动，点在聚落上也能拖
			else:
				if not dragging:
					return
				dragging = false
				# 松开时没怎么移动才算点击（避免拖动地图时误开面板）
				if _press_pos.distance_to(mb.position) < 6.0:
					var hit := _poi_pick(mb.position, true)
					if not hit.is_empty():
						_poi_open(hit)
						return
					# 点到空白：保持当前面板不动（初始的咸阳是刻意留的）
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			pin_drag = mb.pressed
			if mb.pressed:
				_clear_hover()
				var focus := get_viewport().gui_get_focus_owner()
				if focus != null and city_panel != null and city_panel.is_ancestor_of(focus):
					focus.release_focus()
				pin_ll = _screen_to_lonlat(mb.position)
				has_pin = true
				map_root.queue_redraw()
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			else:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(map_zoom * 1.25)
			map_root.queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(map_zoom / 1.25)
			map_root.queue_redraw()
	elif e is InputEventMouseMotion:
		var mm := e as InputEventMouseMotion
		if not dragging and not pin_drag:
			var hit := _poi_pick(mm.position)
			var hv: Dictionary = {}
			var hid := ""
			if not hit.is_empty():
				hv = {"kind": hit["kind"], "ll": hit["ll"], "name": str(hit["data"].get("name",""))}
				if String(hit["kind"]) == "settle":
					hid = str((hit["data"] as Dictionary).get("id", ""))
			var same: bool = hv.is_empty() == _hover.is_empty() and hid == _hover_id
			if same and not hv.is_empty():
				same = (hv["ll"] as Vector2).is_equal_approx(_hover["ll"])
			if not same:
				_hover = hv
				_hover_id = hid
				map_root.queue_redraw()
		if dragging:
			var sc := _map_scale()
			map_center.x -= mm.relative.x / sc.x
			map_center.y += mm.relative.y / sc.y
			# 地图边界最多停在屏幕中心：中心经度不能越出 [-180+半屏, 180-半屏]
			_clamp_map_center()
			map_root.queue_redraw()
		if pin_drag:
			pin_ll = _screen_to_lonlat(mm.position)
			if Input.mouse_mode != Input.MOUSE_MODE_HIDDEN:
				Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
			map_root.queue_redraw()
	elif e is InputEventKey and e.pressed and (e.keycode == KEY_ENTER or e.keycode == KEY_SPACE):
		var focused := get_viewport().gui_get_focus_owner()
		if focused != null and city_panel != null and city_panel.is_ancestor_of(focused):
			return
		if has_pin and not pin_drag and not e.echo:
			get_viewport().set_input_as_handled()
			travel_requested.emit(pin_ll, false)


func _proj_debug(cr: Rect2) -> void:
	if not _flags.has("--projdbg"):
		return
	var pr := _proj()
	var ppd: float = pr[0]
	var ppy: float = pr[1]
	var vs := get_viewport().get_visible_rect().size
	# _proj 认为(0,0)经纬度对应的屏幕坐标
	var proj_x0: float = vs.x * 0.5 - float(pr[2]) * ppd
	var proj_y0: float = vs.y * 0.5 + float(pr[3]) * ppy
	# _vec 认为(0,0)对应的屏幕坐标
	var vec_x0: float = _vec_org.x + 180.0 * _vec_ppd
	var vec_y0: float = _vec_org.y + LAT_LIMIT * _vec_ppy
	print("[投影] zoom=%.1f  ppd: proj=%.4f vec=%.4f (差 %.4f)  ppy: proj=%.4f vec=%.4f (差 %.4f)  原点差: (%.2f, %.2f) px  内容区=%s"
			% [map_zoom, ppd, _vec_ppd, ppd - _vec_ppd, ppy, _vec_ppy, ppy - _vec_ppy,
				proj_x0 - vec_x0, proj_y0 - vec_y0, str(cr)])


## 江河湖泊：加载时预处理，绘制时按可见范围逐条画
func _draw_hydro_layer() -> void:
	if _flags.has("--nohydro"):
		return
	TG.RiverSurface.ensure_loaded()
	var fade := clampf((map_zoom - 1.0) / 1.6, 0.0, 1.0)
	if fade <= 0.01:
		return
	var vs := get_viewport().get_visible_rect().size
	# 用内容区的等比例投影（_proj 的 y 多了 1.0586 的纬度拉伸，会把河纵向拉偏）
	var ppd: float = _vec_ppd
	var ppy: float = _vec_ppy
	var cx: float = (vs.x * 0.5 - _vec_org.x) / ppd - 180.0
	var cy: float = LAT_LIMIT - (vs.y * 0.5 - _vec_org.y) / ppy
	var tf := Transform2D(Vector2(ppd, 0.0), Vector2(0.0, -ppy),
			Vector2(vs.x * 0.5 - cx * ppd - map_hydro.position.x,
					vs.y * 0.5 + cy * ppy - map_hydro.position.y))
	map_hydro.draw_set_transform_matrix(tf)
	var lon0: float = cx - (vs.x * 0.5 + 40.0) / ppd
	var lon1: float = cx + (vs.x * 0.5 + 40.0) / ppd
	var lat0: float = cy - (vs.y * 0.5 + 40.0) / ppy
	var lat1: float = cy + (vs.y * 0.5 + 40.0) / ppy
	var span := TG.RiverSurface.CELL
	var lo := Vector2i(floori(lon0/span)-1,floori(lat0/span)-1)
	var hi := Vector2i(floori(lon1/span)+1,floori(lat1/span)+1)
	var color := Color(0.10,0.29,0.34,fade*0.85)
	for y in range(lo.y,hi.y+1):
		for x in range(lo.x,hi.x+1):
			var cell: TG.RiverSurface.MapCell = TG.RiverSurface.map_cells.get(Vector2i(x,y))
			if cell == null:
				continue
			var lines := cell.detail if ppd>=82.0 else cell.regional if ppd>=22.0 else cell.overview
			if lines.is_empty():
				continue
			# 发丝线保持一像素宽，放大后按比例增宽。只画可见块内同源的真实河段。
			var width := -1.0 if ppd < 330.0 else minf(8.0, maxf(1.8,ppd*0.003))/ppd
			map_hydro.draw_multiline(lines,color,width)
	map_hydro.draw_set_transform_matrix(Transform2D.IDENTITY)


## 渲染和拾取都用配置表中的同一批真实坐标。连点可切换重合的候选。
func _poi_cands(pos: Vector2) -> Array:
	_settle_layout()
	var out: Array = []
	for r in _settle_vis:
		var t := str(r.get("type", "village"))
		var mode := _settle_mode(r)
		if mode <= 0:
			continue
		var id := str(r.get("id", ""))
		var p: Vector2 = _settle_pos.get(id, Vector2(-9999, -9999))
		if p.x < -9998.0:
			continue
		var d := p.distance_to(pos)
		var rad: float = maxf(_settle_size(t) * 1.6, 9.0)
		if d <= rad:
			out.append({"kind": "settle", "ll": Vector2(float(r.get("lon", 0.0)), float(r.get("lat", 0.0))),
					"data": r, "d": d, "pri": 0 if _settle_size(t) >= 8.5 else 1})
	out.sort_custom(func(a, b):
		if absf(float(a["d"]) - float(b["d"])) > 1.5:
			return float(a["d"]) < float(b["d"])
		return int(a["pri"]) < int(b["pri"]))
	return out


var _pick_pos := Vector2(1e9, 1e9)    # 上一次点击的位置（判断"连点同一个地方"）
var _pick_i := 0                      # 同一个地方第几个候选


func _poi_pick(pos: Vector2, cycle: bool = false) -> Dictionary:
	var list := _poi_cands(pos)
	if list.is_empty():
		_pick_pos = Vector2(1e9, 1e9)
		_pick_i = 0
		return {}
	if cycle:
		if _pick_pos.distance_to(pos) < 6.0:
			_pick_i = (_pick_i + 1) % list.size()
		else:
			_pick_i = 0
		_pick_pos = pos
	else:
		_pick_i = 0
		_pick_pos = Vector2(1e9, 1e9)
	var hit: Dictionary = list[_pick_i]
	return {"kind": hit["kind"], "ll": hit["ll"], "data": hit["data"]}


## 打开所选聚落。保留调试工具直接打开史事点和旧地名的入口。
func _poi_open(hit: Dictionary) -> void:
	match String(hit.get("kind", "")):
		"settle":
			destination.open_settle(hit["data"])
		"city":
			destination.open_city(hit["data"])
		"site":
			destination.open_site({"ll": hit["ll"], "site": hit["data"]})
		"world":
			var w: Dictionary = hit["data"]
			var wsub := "域外 · %s" % String(w.get("region", ""))
			var wtier := int(w.get("tier", 1))
			if wtier > 1:
				wsub = ("域外镇 · %s" if wtier == 2 else "域外邑 · %s") % String(w.get("region", ""))
				var par := String(w.get("parent", ""))
				if par != "":
					wsub += "（属%s）" % par
			destination.open_place(String(w["name"]), wsub, hit["ll"])
		"county":
			destination.open_county({"ll": hit["ll"], "county": hit["data"]})


## 仅打开时按可见视野取景。手动拖动仍允许把地图边缘拉到屏幕中间。
func _opening_center(here: Vector2, viewport_size: Vector2) -> Vector2:
	var scale_px := _map_scale_for(viewport_size)
	var half_view := viewport_size * .5 / scale_px
	var limit := (Vector2(180.0,LAT_LIMIT)-half_view).max(Vector2.ZERO)
	return here.clamp(-limit,limit)


func _clamp_map_center() -> void:
	map_center.x = clampf(map_center.x, -180.0, 180.0)
	map_center.y = clampf(map_center.y, -LAT_LIMIT, LAT_LIMIT)


func _zoom_min() -> float:
	return 0.7


## 以鼠标位置为轴心缩放
func _zoom_at(target_zoom: float) -> void:
	var vs := get_viewport().get_visible_rect().size
	var mp := get_viewport().get_mouse_position()
	# 先记下鼠标下的经纬度（用旧缩放）
	var sc0 := _map_scale()
	var before := Vector2(map_center.x + (mp.x - vs.x * 0.5) / sc0.x,
			map_center.y - (mp.y - vs.y * 0.5) / sc0.y)
	map_zoom = clampf(target_zoom, _zoom_min(), 500.0)
	var sc1 := _map_scale()
	var after := Vector2(map_center.x + (mp.x - vs.x * 0.5) / sc1.x,
			map_center.y - (mp.y - vs.y * 0.5) / sc1.y)
	map_center.x += before.x - after.x
	map_center.y += before.y - after.y
	_clamp_map_center()
	map_root.queue_redraw()


## 调试：--pan=dx,dy / --zoomto=Z 开图 5 秒后动一次（测流式重烘 / 缩放降级）
func _pan_probe(delta: float) -> void:
	if not map_open:
		return
	if _pan_test == Vector2.ZERO and _zoom_test <= 0.0:
		return
	_pan_acc += delta
	if _pan_acc < 5.0:
		return
	if _zoom_test > 0.0:
		map_zoom = clampf(_zoom_test, _zoom_min(), 500.0)
		_clamp_map_center()
		print("[缩放] 切到 %.2f" % map_zoom)
		_zoom_test = 0.0
	if _pan_test != Vector2.ZERO:
		var sc := _map_scale()
		map_center.x += _pan_test.x / sc.x
		map_center.y -= _pan_test.y / sc.y
		_clamp_map_center()
		print("[平移] 拖了 %.0f,%.0f 像素" % [_pan_test.x, _pan_test.y])
		_pan_test = Vector2.ZERO
	map_root.queue_redraw()


func _draw_map() -> void:
	var vs := get_viewport().get_visible_rect().size
	if not _map_shader_ok:
		map_root.draw_rect(Rect2(Vector2.ZERO, vs), Color(0.42, 0.38, 0.28))

	# 先夹取再排版：夹取只夹 ±180/±85（低倍不强制居中），
	# 放在排版前是为了拖动到边界时不用等下一帧才摆正
	_clamp_map_center()
	# 卷轴版式：内容居中，布帛左右宽、上下窄
	# 整张卷轴按 map_zoom 一起缩放，内容覆盖 360° × 170°
	var content_w: float = _map_scale_for(vs).x * 360.0
	var content_h: float = content_w * LAT_LIMIT / 180.0
	var sheet_w: float = content_w / 0.76
	var sheet_h: float = content_h / 0.92
	var pad_x: float = (sheet_w - content_w) * 0.5
	var pad_y: float = (sheet_h - content_h) * 0.5
	# 整张卷轴按世界坐标摆放：平移时布帛/轴杆/地图一起走
	var ppd2: float = content_w / 360.0
	# 内容区画的是 ±LAT_LIMIT（170°），不是 180°：按 180 算会让整幅地形相对水系/城池
	# 上移（1 倍时几像素，120 倍时一千多像素）
	var ppy2: float = content_h / (LAT_LIMIT * 2.0)
	# 可见纬度范围是 ±LAT_LIMIT，所以内容区上边界对应 LAT_LIMIT
	var content_rect := Rect2(
			Vector2(vs.x * 0.5 - (map_center.x + 180.0) * ppd2,
					vs.y * 0.5 - (LAT_LIMIT - map_center.y) * ppy2),
			Vector2(content_w, content_h))
	var scroll_rect := Rect2(content_rect.position - Vector2(pad_x, pad_y), Vector2(sheet_w, sheet_h))
	_vec_org = content_rect.position
	_vec_ppd = ppd2
	_vec_ppy = ppy2
	_content_w = content_w
	_content_h = content_h
	if _flags.has("--mapsize"):
		print("[尺寸] vs=%.0fx%.0f content=%.0fx%.0f at (%.0f,%.0f) sheet=%.0fx%.0f zoom=%.2f"
				% [vs.x, vs.y, content_w, content_h, content_rect.position.x, content_rect.position.y,
					sheet_w, sheet_h, map_zoom])
	map_view.position = content_rect.position
	map_view.size = content_rect.size
	if map_hydro != null:
		map_hydro.position = content_rect.position
		map_hydro.size = content_rect.size

	var sc := _map_scale()
	var ppd := sc.x
	var w := ppd * 360.0
	var h := sc.y * 180.0
	if _flags.has("--pintest") and not _pin_probed:
		_pin_probed = true
		var vsz2 := get_viewport().get_visible_rect().size
		var pr := Vector2(vsz2.x * 0.25, vsz2.y * 0.75)
		var llp := _screen_to_lonlat(pr)
		var bk := _lonlat_to_screen_off(llp, 0.0)
		print("[针测] %.0f,%.0f -> %.3f,%.3f -> %.0f,%.0f" % [pr.x, pr.y, llp.x, llp.y, bk.x, bk.y])

	# 一张完整地图（不再左右复制）
	var x0 := vs.x * 0.5 + (-180.0 - map_center.x) * ppd
	var y0 := vs.y * 0.5 - (90.0 - map_center.y) * (h / 180.0)
	var rect := Rect2(Vector2(x0, y0), Vector2(w, h))
	if _map_shader_ok:
		map_surface.visible = true
		# 让纹理四边和经纬网逐像素重合，边缘墨线由画卷层绘制。
		map_surface.position = Vector2.ZERO
		map_surface.size = content_rect.size
		_map_mat.set_shader_parameter("shade_alpha",
				clampf((map_zoom - 1.2) / 9.0, 0.0, 1.0) * 0.46)
		_map_mat.set_shader_parameter("shade_gain", 1.7)
		_map_mat.set_shader_parameter("zoom", map_zoom)
		_map_mat.set_shader_parameter("dbg2", float(_detail_dbg))
	else:
		if _world_tex != null:
			map_root.draw_texture_rect(_world_tex, rect, false)
		if _shade_tex != null:
			var a := clampf((map_zoom - 1.2) / 9.0, 0.0, 1.0) * 0.42
			if a > 0.01:
				map_root.draw_texture_rect(_shade_tex, rect, false, Color(0.32, 0.29, 0.24, a))



	var _t0 := Time.get_ticks_usec()
	# 地图上下各压一条 2px 的墨线：遮住贴图边缘那一行（极地行会显示成白色）
	map_root.draw_rect(Rect2(content_rect.position, Vector2(content_rect.size.x, 2)), Color(0.22, 0.16, 0.10))
	map_root.draw_rect(Rect2(content_rect.position + Vector2(0, content_rect.size.y - 2),
			Vector2(content_rect.size.x, 2)), Color(0.22, 0.16, 0.10))
	ink.draw_scroll_rollers(scroll_rect, map_zoom)
	ink.draw_brocade(scroll_rect, pad_x, pad_y)
	var _t1 := Time.get_ticks_usec()
	_draw_west_density(content_rect)
	_draw_settle_layer(content_rect)
	_proj_debug(content_rect)
	destination.position_panel(vs)
	if map_hydro != null:
		map_hydro.queue_redraw()
	var _t4 := Time.get_ticks_usec()
	if _flags.has("--maptime"):
		_tm["frame"] = float(_t1 - _t0) / 1000.0
		_tm["marks"] = float(_t4 - _t1) / 1000.0
		_tm_n += 1
		if _tm_n % 2 == 0:
			print("[计时] 框 %.1f ms / 点位 %.1f ms"
					% [_tm["frame"], _tm["marks"]])

	_draw_wayfinding(vs)


func _draw_wayfinding(vs: Vector2) -> void:
	var k := clampf(minf(vs.x/1390.0,vs.y/820.0),.63,2.5)
	var extent := city_panel.position.x if city_panel.visible else vs.x
	var screen := Rect2(Vector2.ZERO,vs).grow(40*k)
	if locate_player.is_valid():
		var p := _lonlat_to_screen_off(Vector2(locate_player.call()),0.0)
		if screen.has_point(p):
			# 环留空，不盖住玩家所在聚落的图标。
			map_root.draw_arc(p,16*k,0,TAU,48,Color("492615af"),4*k,true)
			map_root.draw_arc(p,16*k,0,TAU,48,Color("f5d692"),1.9*k,true)
			Palace.diamond(map_root,p+Vector2.UP*17*k,6.5*k,Color("812911"))
			Palace.diamond(map_root,p+Vector2.UP*17*k,6.5*k,Palace.PAPER,true)
			Palace.diamond(map_root,p,4*k,Color("9d3321"))
			Palace.diamond(map_root,p,4*k,Palace.PAPER,true)
	if has_pin:
		var p := _lonlat_to_screen_off(pin_ll,0.0)
		if screen.has_point(p):
			var top := p+Vector2(0,-36)*k
			map_root.draw_line(p,top,Color("442617"),3*k,true)
			var banner := PackedVector2Array([top,top+Vector2(24,3)*k,top+Vector2(18,9)*k,
					top+Vector2(23,15)*k,top+Vector2(0,13)*k])
			map_root.draw_colored_polygon(banner,Color("9b3625"))
			banner.append(top)
			map_root.draw_polyline(banner,Color("f0d095"),1.2*k,true)
			Palace.diamond(map_root,p,6*k,Color("922919"))
			Palace.diamond(map_root,p,6*k,Palace.PAPER,true)
	_draw_key(vs,extent,k)
	if not _hover.is_empty() and not dragging and not pin_drag:
		var value := str(_hover.get("name",""))
		if not value.is_empty():
			var at := _lonlat_to_screen_off(_hover.ll,0.0)
			if not Rect2(Vector2.ZERO,Vector2(extent,vs.y)).has_point(at):
				return
			var px := maxi(13,roundi(19*k))
			var span := minf(Palace.font("serif").get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x+34*k,extent-22*k)
			var x := clampf(at.x-span*.5,9*k,extent-span-9*k)
			var y := at.y-65*k if at.y>72*k else at.y+28*k
			var area := Rect2(x,y,span,37*k)
			map_root.draw_rect(area,Color("111b19f5"))
			map_root.draw_line(area.position,area.position+Vector2(span,0),Palace.BRASS,1.3)
			Palace.text(map_root,value,Vector2(x,y+18*k),px,Palace.PAPER,"serif",HORIZONTAL_ALIGNMENT_CENTER,span)


func _draw_key(vs: Vector2, extent: float, k: float) -> void:
	# 图面保持清净，地名只在指向聚落时浮现。
	var night := Color("0d1918fc")
	Field.fade(map_root,Rect2(0,0,extent,125*k),Color("0e1816db"),Color("0e181600"),true)
	Field.seal(map_root,Vector2(34,26)*k,"山河",k)
	Palace.text(map_root,"天下舆图",Vector2(77,49)*k,42*k,Palace.PAPER,"script")
	Palace.rule(map_root,Vector2(35,88)*k,Vector2(248,88)*k,.85)
	var north := Vector2(extent-57*k,53*k)
	Palace.text(map_root,"北",north+Vector2(-16,-21)*k,18*k,Palace.PAPER,"script",HORIZONTAL_ALIGNMENT_CENTER,32*k)
	var needle := PackedVector2Array([north-Vector2(0,6)*k,north+Vector2(-8,21)*k,
			north+Vector2(0,16)*k,north+Vector2(8,21)*k])
	map_root.draw_colored_polygon(needle,Palace.GOLD)
	map_root.draw_colored_polygon(PackedVector2Array([needle[0],needle[1],needle[2]]),Color("805131"))
	var foot := vs.y-76*k
	Field.fade(map_root,Rect2(0,foot-53*k,extent,53*k),Color("0d191800"),night,true)
	map_root.draw_rect(Rect2(0,foot,extent,vs.y-foot),night)
	Palace.rule(map_root,Vector2(35*k,foot),Vector2(extent-35*k,foot),.85)
	# 横向比例按当前地图中心纬度换算，缩放时取 1 / 2 / 5 整数档。
	var km_per_px := 111.32*cos(deg_to_rad(map_center.y))/_map_scale().x
	var approx := 142*k*km_per_px
	var step := pow(10.0,floorf(log(approx)/log(10.0)))
	var km := step*(5 if approx>=5*step else 2 if approx>=2*step else 1)
	var start := Vector2(36*k,vs.y-24*k)
	var stop := start+Vector2(km/km_per_px,0)
	map_root.draw_line(start,stop,Palace.GOLD,1.5,true)
	for p: Vector2 in [start,start.lerp(stop,.5),stop]:
		map_root.draw_line(p,p-Vector2(0,6*k),Palace.GOLD,1.5)
	var kms := "%d 公里" % roundi(km) if km>=1 else "%d 米" % roundi(km*1000)
	Palace.text(map_root,kms,start-Vector2(0,23*k),17*k,Palace.GOLD,"serif")
	var help := "滚轮  缩放　　 左键  拖动　　 右键  标记"
	if has_pin:
		help = "标记  "+Destination.distance_text(destination.origin,pin_ll)+"　　 右键  改标　　 回车  出发"
	Palace.text(map_root,help,Vector2(177*k,vs.y-39*k),17*k,Palace.TEXT,"body",HORIZONTAL_ALIGNMENT_CENTER,extent-350*k)
	Palace.text(map_root,"%s / %s  收起"%[Keys.caption("map"),Keys.caption("wheel")],Vector2(0,vs.y-39*k),17*k,Palace.GOLD,"body",HORIZONTAL_ALIGNMENT_RIGHT,extent-33*k)


## 地图缩放基准：内容区宽度 × 缩放倍数（1 倍 = 整幅世界图可见）
## sheet 基准：左右布帛各 12%、上下 4%，地图内容 360° × 170°，整体适配屏幕 92%x86%
func _sheet_base(vs: Vector2) -> Vector2:
	var sheet_w := vs.x * 0.92
	var content_w := sheet_w * 0.76
	var content_h := content_w * LAT_LIMIT / 180.0
	var sheet_h := content_h / 0.92
	if sheet_h > vs.y * 0.86:
		var k := (vs.y * 0.86) / sheet_h
		sheet_w *= k
		content_w *= k
		content_h *= k
		sheet_h *= k
	return Vector2(sheet_w, sheet_h)


func _map_scale_for(vs: Vector2) -> Vector2:
	# 经度 360°、纬度 ±85° 使用同一每度像素数。城池、水系、拾取和底图共用。
	return Vector2.ONE * (_sheet_base(vs).x * 0.76 * map_zoom / 360.0)


func _map_scale() -> Vector2:
	return _map_scale_for(get_viewport().get_visible_rect().size)


## 唯一的投影来源：返回 [经度像素, 纬度像素, 中心经度, 中心纬度]
func _proj() -> Array:
	var sc := _map_scale()
	return [sc.x, sc.y, map_center.x, map_center.y]


func _lonlat_to_screen_off(ll: Vector2, off: float) -> Vector2:
	var vs := get_viewport().get_visible_rect().size
	var p := _proj()
	return Vector2(vs.x * 0.5 + (ll.x + off - float(p[2])) * float(p[0]),
			vs.y * 0.5 - (ll.y - float(p[3])) * float(p[1]))


## 屏幕 -> 经纬度
func _screen_to_lonlat(p: Vector2) -> Vector2:
	var vs := get_viewport().get_visible_rect().size
	var sc := _map_scale()
	var ppd := sc.x
	var ppy := sc.y
	var lon: float = map_center.x + (p.x - vs.x * 0.5) / ppd
	var lat: float = map_center.y - (p.y - vs.y * 0.5) / ppy
	lon = wrapf(lon + 180.0, 0.0, 360.0) - 180.0
	return Vector2(lon, clampf(lat, -LAT_LIMIT, LAT_LIMIT))

## 世界地图底图 + 地势阴影：从“最终地形”（2.4km 底图 + 山体特征）烘焙
## 不再直接读 dem.bin，保证地图山脊与场景里的是同一座山
func _setup_map_shader() -> void:
	var sh: Shader = load("res://shaders/map.gdshader")
	if sh == null:
		print("[地图] 着色器缺失，退回烘焙纹理")
		return
	# 优先用半分辨率（16MB），没有就退回 8192（64MB）
	var w := 4096
	var h := 2048
	var f := FileAccess.open(GP.d("raw/dem_map_lo.bin"), FileAccess.READ)
	if f == null:
		w = 8192
		h = 4096
		f = FileAccess.open(GP.d("raw/dem_map.bin"), FileAccess.READ)
	if f == null:
		print("[地图] 缺少高程纹理，退回烘焙纹理")
		return
	var bytes := f.get_buffer(f.get_length())
	f.close()
	var img := Image.create_from_data(w, h, false, Image.FORMAT_R16, bytes)
	if img == null:
		print("[地图] 高程纹理创建失败，退回烘焙纹理")
		return
	var dem_tex := ImageTexture.create_from_image(img)

	var n := FastNoiseLite.new()
	n.frequency = 0.012
	n.fractal_octaves = 3
	var nt := NoiseTexture2D.new()
	nt.width = 256
	nt.height = 256
	nt.seamless = true
	nt.noise = n

	_map_mat = ShaderMaterial.new()
	_map_mat.shader = sh
	_map_mat.set_shader_parameter("dem_tex", dem_tex)
	_map_mat.set_shader_parameter("dem_size", Vector2(float(w), float(h)))
	_map_mat.set_shader_parameter("noise_tex", nt)
	# 地貌编号贴图（预烘焙，调用游戏自己的 landform_kind）
	var lf_f := FileAccess.open(GP.d("generated/landform_id.bin"), FileAccess.READ)
	if lf_f != null:
		var lb := lf_f.get_buffer(lf_f.get_length())
		lf_f.close()
		# 分辨率自适应：R8，宽 = 2 × 高
		var lh := int(sqrt(float(lb.size()) / 2.0))
		var lw := lh * 2
		var lf_img := Image.create_from_data(lw, lh, false, Image.FORMAT_R8, lb)
		_map_mat.set_shader_parameter("landform_tex",
				ImageTexture.create_from_image(lf_img))
		print("[地图] 地貌编号贴图 %d KB" % int(lb.size() / 1024))
	else:
		print("[地图] 缺少 landform_id.bin，配色退回气候带")

	# 地图只有一套调色板：29 类本色（TG.landform_color）。
	# 编号图路径和细节层路径都按同一个地貌号取色，跨 60 倍不会变色。
	var pal := PackedByteArray()
	pal.resize(32 * 3)
	for i in 32:
		var c2: Color = TG.landform_color(i)
		pal[i * 3] = int(clampf(c2.r, 0.0, 1.0) * 255.0)
		pal[i * 3 + 1] = int(clampf(c2.g, 0.0, 1.0) * 255.0)
		pal[i * 3 + 2] = int(clampf(c2.b, 0.0, 1.0) * 255.0)
	_map_mat.set_shader_parameter("palette_tex",
			ImageTexture.create_from_image(
					Image.create_from_data(32, 1, false, Image.FORMAT_RGB8, pal)))
	# 舆图符号层已经取消（用户要求 2D 地图纯色）。landform_db 里的 SYMBOL_* 表暂时留着不用。
	# 离线底图：高程配色 + Hillshade（build_map_layers.py 生成）
	var cf := FileAccess.open(GP.d("generated/map_color.bin"), FileAccess.READ)
	if cf != null:
		var cb := cf.get_buffer(cf.get_length())
		cf.close()
		var cimg := Image.create_from_data(8192, 4096, false, Image.FORMAT_RGB8, cb)
		cimg.generate_mipmaps()
		_map_mat.set_shader_parameter("color_tex", ImageTexture.create_from_image(cimg))
		print("[地图] 配色底图 %d MB" % int(cb.size() / 1048576))
	var sf := FileAccess.open(GP.d("generated/map_shade.bin"), FileAccess.READ)
	if sf != null:
		var sb := sf.get_buffer(sf.get_length())
		sf.close()
		var simg := Image.create_from_data(8192, 4096, false, Image.FORMAT_R8, sb)
		simg.generate_mipmaps()
		_map_mat.set_shader_parameter("hill_tex", ImageTexture.create_from_image(simg))
		print("[地图] 阴影底图 %d MB" % int(sb.size() / 1048576))
	_map_mat.set_shader_parameter("shade_gain", 1.0)
	_map_mat.set_shader_parameter("lat_limit", LAT_LIMIT)
	# 细节层占位（1×1），就绪前 detail_on=0 走编号图
	var blank := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	blank.fill(Color(0, 0, 0, 1))
	_map_mat.set_shader_parameter("detail_tex", ImageTexture.create_from_image(blank))
	_map_mat.set_shader_parameter("detail_on", 0.0)
	_map_mat.set_shader_parameter("detail_org", Vector2.ZERO)
	_map_mat.set_shader_parameter("detail_span", Vector2.ONE)
	_map_mat.set_shader_parameter("detail_fade", 1.0)
	map_surface.material = _map_mat
	_map_shader_ok = true
	print("[地图] 着色器直绘就绪（%d MB 高程纹理）" % int(bytes.size() / 1048576))


func _build_world_tex() -> void:
	# 着色器直绘就绪时这张烘焙纹理根本用不到：别再白烘 1.2 秒
	if _map_shader_ok:
		print("[地图] 着色器直绘，跳过烘焙纹理")
		return
	var t0 := Time.get_ticks_msec()
	var imgs: Array = TG.bake_map(MAP_BOOT_W, MAP_BOOT_H)
	if imgs.is_empty():
		print("[地图] 没有高程数据，跳过烘焙")
		return
	(imgs[0] as Image).generate_mipmaps()
	(imgs[1] as Image).generate_mipmaps()
	_world_tex = ImageTexture.create_from_image(imgs[0])
	_shade_tex = ImageTexture.create_from_image(imgs[1])
	print("[地图] 快速版 %dx%d，用时 %d ms" % [MAP_BOOT_W, MAP_BOOT_H, Time.get_ticks_msec() - t0])
	# 高清版放后台线程烘，烘完替换；测试模式下不烘，保证回归计时稳定
	var args := _argv
	if args.has("--bugtest") or args.has("--selftest") or args.has("--combattest") or args.has("--citytest"):
		print("[地图] 测试模式：跳过高清烘焙")
		return
	_map_thread = Thread.new()
	var t_hi := Time.get_ticks_msec()
	_map_thread.start(func() -> void:
		var t1 := Time.get_ticks_msec()
		_map_hi = TG.bake_map(MAP_HI_W, MAP_HI_H)
		print("[地图] 高清烘焙耗时 %d ms" % (Time.get_ticks_msec() - t1)))


func _poll_map_thread() -> void:
	if _map_thread == null or _map_hi_done:
		return
	if _map_thread.is_alive():
		return
	_map_thread.wait_to_finish()
	_map_hi_done = true
	if _map_hi.size() >= 2:
		(_map_hi[0] as Image).generate_mipmaps()
		(_map_hi[1] as Image).generate_mipmaps()
		_world_tex = ImageTexture.create_from_image(_map_hi[0])
		_shade_tex = ImageTexture.create_from_image(_map_hi[1])
		print("[地图] 高清版 %dx%d 就绪" % [MAP_HI_W, MAP_HI_H])
		if map_open:
			map_root.queue_redraw()
	_map_hi = []

## 调试：--pickcenter 打印"屏幕中心命中了什么"（校验 _poi_pick 的最近优先/连点切换）
func _poi_name(hit: Dictionary) -> String:
	if hit.is_empty():
		return "无"
	var d: Dictionary = hit["data"]
	return "%s「%s」" % [hit["kind"], String(d.get("name", d.get("n", "?")))]


func _pick_probe() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var vs := get_viewport().get_visible_rect().size
	map_root.queue_redraw()
	await get_tree().process_frame
	if _flags.has("--pickcycle"):
		# 模拟在同一个点连点 4 次：应当依次换出叠在这里的候选
		for i in 4:
			var h := _poi_pick(vs * 0.5, true)
			print("[连点] 第 %d 次 -> %s" % [i + 1, _poi_name(h)])
		get_tree().quit()
		return
	var hit := _poi_pick(vs * 0.5)
	if hit.is_empty():
		print("[拾取] 中心 %.3f,%.3f -> 无（zoom %.1f）" % [map_center.x, map_center.y, map_zoom])
	else:
		var d: Dictionary = hit["data"]
		var nm: String = String(d.get("name", d.get("n", "?")))
		print("[拾取] 中心 %.3f,%.3f -> %s「%s」（zoom %.1f）"
				% [map_center.x, map_center.y, hit["kind"], nm, map_zoom])
		if _flags.has("--pickopen"):
			_poi_open(hit)     # 连面板一起验（配合 --shots 截图）
			return
	get_tree().quit()


## 底图与聚落共用的经纬度投影，随画布尺寸和当前缩放更新。
var _vec_org := Vector2.ZERO
var _vec_ppd := 1.0
var _vec_ppy := 1.0


## 势力配色：几个主要势力手调，其余按名字哈希取色（同一势力恒定）
func _faction_color(fac: String) -> Color:
	# 古代舆图式的克制配色：不用高饱和彩虹，按文化圈定色系，圈内只做明度差。
	# 墨（中原）· 赭（楚地）· 靛（燕赵多山）· 土（草原/西域）· 铜（地中海）· 暗金（印度）
	var ink := Color(0.20, 0.18, 0.16)      # 秦
	var palette := {
		"秦": ink,
		"楚": Color(0.44, 0.23, 0.16), "项氏": Color(0.38, 0.20, 0.15), "沛": Color(0.42, 0.30, 0.20),
		"齐": Color(0.24, 0.30, 0.26), "赵": Color(0.24, 0.26, 0.32), "魏": Color(0.30, 0.25, 0.18),
		"韩": Color(0.28, 0.28, 0.20), "燕": Color(0.20, 0.24, 0.30), "骊山刑徒军": Color(0.26, 0.22, 0.18),
		"匈奴": Color(0.36, 0.30, 0.20), "月氏": Color(0.40, 0.34, 0.22), "西域诸国": Color(0.42, 0.36, 0.24),
		"南越": Color(0.26, 0.28, 0.22), "箕氏朝鲜": Color(0.30, 0.32, 0.26), "徐福": Color(0.22, 0.26, 0.28),
		"昆仑守者": Color(0.30, 0.30, 0.30),
		"罗马": Color(0.40, 0.18, 0.14), "迦太基": Color(0.34, 0.22, 0.30), "马其顿": Color(0.26, 0.28, 0.38),
		"塞琉古": Color(0.38, 0.28, 0.34), "托勒密埃及": Color(0.42, 0.34, 0.16), "希腊城邦": Color(0.26, 0.34, 0.36),
		"巴克特里亚": Color(0.34, 0.30, 0.26), "帕提亚": Color(0.32, 0.26, 0.24), "库施": Color(0.36, 0.26, 0.14),
		"努米底亚": Color(0.34, 0.28, 0.20), "纳巴泰": Color(0.38, 0.30, 0.22), "凯尔特": Color(0.24, 0.30, 0.22),
		"日耳曼": Color(0.20, 0.26, 0.20), "孔雀": Color(0.40, 0.32, 0.14), "巽伽": Color(0.36, 0.30, 0.16),
		"玛雅": Color(0.30, 0.28, 0.24),
	}
	if palette.has(fac):
		return palette[fac]
	if fac == "" or fac == "<null>":
		return Color(0.32, 0.28, 0.22)
	# 表外势力：落在一个低饱和土色上，只做很小的明度扰动
	var d := float(abs(fac.hash() % 7)) * 0.012 - 0.036
	return Color(0.34 + d, 0.30 + d, 0.24 + d)


## 显示等级 → 图标半径（像素）。借鉴原来"按真实尺寸算"的思路：随缩放变大，
## 但用幂函数压一下，免得放大到 100× 时图标糊满屏。
func _settle_size(t: String) -> float:
	var base := 9.0
	if t == "capital":
		base = 17.0
	elif t == "city":
		base = 13.0
	elif t == "fort" or t == "town":
		base = 10.5
	var k := clampf(pow(maxf(map_zoom, 1.0) / 30.0, 0.35), 0.6, 1.55)
	return base * k


## 缩放分级（三档）：远景全是小点 → 中景城用图标、其余小点 → 30× 起全部图标
## 层级显示（0=不画 1=小点 2=图标）。缩小时只留骨架，别把所有点都摊出来：
##   都   ：任何缩放都显示
##   城   ：3× 起小点、8× 起图标
##   关/港/渡/圣所/陵/遗迹/游牧营地：8× 起小点、30× 起图标
##   县治 ：20× 起小点、30× 起图标
##   邑   ：40× 起小点（Pleiades 5000 个，最后才出）

## ---- 小点批处理：每个 draw_circle 都是一次绘制调用，1500 个点就是 1500 次；
## 攒成 draw_multiline（每色一次）能压到个位数调用 ----
var _dot_batch := {}

func _add_dot(col: Color, p: Vector2, r: float) -> void:
	var arr: PackedVector2Array = _dot_batch.get(col, PackedVector2Array())
	arr.append(p + Vector2(-r, 0.0)); arr.append(p + Vector2(r, 0.0))
	arr.append(p + Vector2(0.0, -r)); arr.append(p + Vector2(0.0, r))
	_dot_batch[col] = arr

func _flush_dots(width: float = 2.8) -> void:
	for col in _dot_batch:
		map_root.draw_multiline(_dot_batch[col], col, width)
	_dot_batch.clear()

func _settle_mode(r: Dictionary) -> int:
	var t := str(r.get("type", "village"))
	var k := str(r.get("kind", ""))
	if t == "capital":
		return 2    # 都城任何缩放都画图标：世界视角只有 18 个，不会卡
	if t == "city":
		if map_zoom >= 8.0:
			return 2
		return 1 if map_zoom >= 3.0 else 0
	if k == "县治":
		# 出现倍数按"离最近都/城多远"连续摊开（20~40×）：
		# 核心区先出、边地后出，中间不会出现"整片一起冒出来"
		var need := float(places.visibility_zoom.get(str(r.get("id", "")), 32.0))
		return 2 if map_zoom >= need else 0
	# 关/港/渡/圣所/陵/遗迹/游牧营地：特殊点位，早点出现
	if map_zoom >= 30.0:
		return 2
	return 1 if map_zoom >= 8.0 else 0


func _settle_visible(r: Dictionary) -> bool:
	return _settle_mode(r) > 0


## 西半边的密度层（Pleiades 5317 点，只画小点、不参与点选）
var _west_pts: Array = []
var _west_loaded := false

func _load_west() -> void:
	if _west_loaded:
		return
	_west_loaded = true
	var f := FileAccess.open(GP.d("raw/places_west.json"), FileAccess.READ)
	if f == null:
		return
	var js: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(js) != TYPE_DICTIONARY:
		return
	for q in (js.get("places", []) as Array):
		var lon := float(q.get("lon", 0.0))
		var lat := float(q.get("lat", 0.0))
		if lon != 0.0 or lat != 0.0:
			_west_pts.append(Vector2(lon, lat))


func _draw_west_density(cr: Rect2) -> void:
	if map_zoom < 6.0:
		return          # 远景由「都/城」骨架承担，密度层只在别人看不见时才用
	_load_west()
	var n := 0
	for ll in _west_pts:
		var p := _map_point_pub(ll.x, ll.y)
		if cr.has_point(p):
			_add_dot(Color(0.48, 0.42, 0.30, 0.5), p, 1.2)
			n += 1
		if n > 1500:
			break
	_flush_dots()


## 屏幕布局：大的先占位，小的撞上了就按角度挪开 —— 保证每个都点得到
var _settle_pos := {}
var _settle_vis: Array = []      # 当前缩放下要画的（按尺寸降序），绘制/拾取都遍历它
var _settle_order: Array = []    # 加载时按尺寸排一次序，避免每次重建都 sort 6535 行
var _layout_key := ""
var _hover_id := ""
var _last_cr := Rect2()
var _settle_crowded := {}      # id → 是否太挤（挤就不画剪影，改画点）

func _settle_layout() -> void:
	# key 必须包含**投影参数**：位置是 _vec_org + 经纬度*_vec_ppd 算出来的，
	# 只看 zoom/center 会在缩放那一帧沿用上一帧的投影，settle 点短暂偏移。
	var cr := _last_cr
	var key := "%.0f,%.0f,%.0f,%.0f|%.2f|%.2f|%.4f|%.4f|%.2f" % [
			cr.position.x, cr.position.y, cr.size.x, cr.size.y,
			_vec_org.x, _vec_org.y, _vec_ppd, _vec_ppy, map_zoom]
	if key == _layout_key and not _settle_vis.is_empty():
		return
	_layout_key = key
	_settle_pos.clear()
	_settle_vis.clear()
	if _settle_order.is_empty():
		_settle_order = places.rows.duplicate()
		_settle_order.sort_custom(func(a, b): return _settle_size(str(a.get("type", ""))) > _settle_size(str(b.get("type", ""))))
	var view := cr.grow(160.0) if cr.size.x > 1.0 else Rect2()
	for r in _settle_order:
		if not _settle_visible(r):
			continue
		var p := _map_point_pub(float(r.get("lon", 0.0)), float(r.get("lat", 0.0)))
		if view.size.x > 1.0 and not view.has_point(p):
			continue    # 视野外：不画也不参与拾取
		# 保持地理坐标不变，只在下方按密度区分点与剪影。
		_settle_pos[str(r.get("id", ""))] = p
		_settle_vis.append(r)
	# 从大到小留出剪影的空间。挤在一起的城邑缩为点，鼠标移近时展开。
	# 点位本身不挪动，避免图标与实际经纬度、河道和旅行落点错开。
	_settle_crowded.clear()
	var grid := {}
	const CELL := 72.0
	for r in _settle_vis:
		if _settle_mode(r) != 2:
			continue
		var id := str(r.get("id", ""))
		var p: Vector2 = _settle_pos[id]
		var radius := _settle_size(str(r.get("type", ""))) * 1.20 + 2.0
		var cell := Vector2i((p/CELL).floor())
		var crowded := false
		for dy in range(-1,2):
			for dx in range(-1,2):
				for mark: Vector3 in grid.get(cell+Vector2i(dx,dy),[]):
					var delta := (Vector2(mark.x,mark.y)-p).abs()
					if delta.x < radius+mark.z and delta.y < .72*(radius+mark.z):
						crowded = true
						break
				if crowded:
					break
			if crowded:
				break
		_settle_crowded[id] = crowded
		if not crowded:
			if not grid.has(cell):
				grid[cell] = []
			grid[cell].append(Vector3(p.x,p.y,radius))


func _draw_settle_layer(cr: Rect2) -> void:
	if map_zoom < 1.0:
		return
	places.refresh()
	if places.rows.is_empty():
		return
	# cr 是整张地图画布（几万像素见方），不是屏幕视野。用 map_root 的变换
	# 把屏幕矩形反算回画布坐标，否则"视野裁切"等于没裁
	var vp_size := get_viewport().get_visible_rect().size
	var inv := map_root.get_global_transform().affine_inverse()
	_last_cr = inv * Rect2(Vector2.ZERO, vp_size)
	_settle_layout()
	for r in _settle_vis:
		var t := str(r.get("type", "village"))
		var mode := _settle_mode(r)
		if mode <= 0:
			continue
		var id := str(r.get("id", ""))
		var p: Vector2 = _settle_pos.get(id, Vector2(-9999, -9999))
		if p.x < -9998.0 or not cr.has_point(p):
			continue
		var sz := _settle_size(t)
		var col := _faction_color(str(r.get("faction", "")))
		var hov: bool = _hover_id == id
		if mode == 2 and not hov and _settle_crowded.get(id, false):
			_add_dot(col, p, 2.6)
			continue
		if mode == 1 and not hov:
			var rr := 1.6 if map_zoom < 6.0 else 2.0
			if str(r.get("kind", "")) == "县治":
				rr = 2.2 if map_zoom < 45.0 else 3.0
			_add_dot(col, p, rr)
			continue
		if hov:
			# 高亮 = 图标描边（同形状放大一点的金边），不是套个圆圈
			ink.settle_mark(str(r.get("kind", "")), p, sz + 2.6, Color(0.98, 0.84, 0.44, 0.95), true)
		# 默认绘制矢量标记。配置指定图片时才加载贴图。
		var ico: Texture2D = null
		var icon_name := str(r.get("icon", "")).strip_edges()
		if icon_name != "" and icon_name != "<null>":
			if icon_name.ends_with(".png"):
				icon_name = icon_name.substr(0, icon_name.length() - 4)
			ico = Ink.icon(icon_name)
		if ico != null:
			map_root.draw_texture_rect(ico, Rect2(p - Vector2(sz, sz), Vector2(sz, sz) * 2.0), false, col)
		else:
			ink.settle_mark(str(r.get("kind", "")), p, sz, col, false)
	_flush_dots()


func _map_point_pub(lon: float, lat: float) -> Vector2:
	# 和地图底图同一个变换（_vec_org/_vec_ppd 是画布投影）。
	# 别再换成 _lonlat_to_screen_off：那是屏幕坐标，两者不在一个空间。
	return _vec_org + Vector2((lon + 180.0) * _vec_ppd, (LAT_LIMIT - lat) * _vec_ppy)
