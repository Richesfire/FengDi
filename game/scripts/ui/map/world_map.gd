extends Node
const Keys := preload("res://scripts/input/bindings.gd")
## 舆图界面。主场景负责暂停角色、切换镜头和执行旅行。这里只发出玩家选择的目的地。
signal travel_requested(point: Vector2, from_place: bool)
signal message_requested(text: String)
signal close_requested
const Marks := preload("res://scripts/ui/map/march_marks.gd")
const Symbols := preload("res://scripts/ui/map/atlas_symbols.gd")
const Tools := preload("res://scripts/ui/map/atlas_tools.gd")
var relief := preload("res://scripts/ui/map/atlas_relief.gd").new()
var marks := Marks.new()
var colors := Symbols.new()
var toolbar: Tools
var war
var _flight: Tween
var _hydro_rect := Rect2()
var _saved_hits: Array[Dictionary] = []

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
var pin_ll: Vector2:
	get: return marks.active.get("ll",Vector2.INF)
var has_pin: bool:
	get: return not marks.active.is_empty()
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
	destination.marks = marks
	marks.changed.connect(_marks_changed)
	locate_player = locate
	_flags = flags
	_argv = args
	_fresh = fresh
	destination.travel_requested.connect(travel_requested.emit)
	destination.message_requested.connect(message_requested.emit)
	destination.changed.connect(_redraw)


func _marks_changed() -> void:
	if toolbar and map_open:
		if toolbar.mode=="地标":toolbar.refresh()
		if city_panel.visible: destination._update_actions()
		_redraw()

func context(current_war, daily: float, fighting: bool) -> void:
	war = current_war
	destination.war = current_war
	destination.march_speed = daily
	destination._in_battle = fighting
	places.refresh()
	places.apply_owners(war.garrisons)

func _redraw() -> void:
	if map_root:
		map_root.queue_redraw()


func build_panel(layer: CanvasLayer) -> void:
	ui_layer = layer
	destination.build(layer, places, _fresh)


func _invalidate_layout() -> void:
	_layout_key = ""
	_settle_order.clear()
	_folios.clear()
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
	toolbar = Tools.new()
	map_root.add_child(toolbar)
	toolbar.setup(self)
	map_root.resized.connect(_redraw)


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
	places.refresh()
	destination._fold()
	toolbar.fold()
	toolbar.layout(get_viewport().get_visible_rect().size,get_viewport().get_visible_rect().size.x)
	map_root.queue_redraw()


func close() -> bool:
	if not map_open:
		return false
	_stop_flight()
	toolbar.fold()
	destination._fold()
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
	if map_open and _map_shader_ok:
		relief.tick(_map_mat,map_center,_map_scale().x,get_viewport().get_visible_rect().size,map_zoom,delta)


func _exit_tree() -> void:
	relief.finish()
	if _map_thread != null and _map_thread.is_started():
		_map_thread.wait_to_finish()


func _clear_hover() -> void:
	if not _hover.is_empty() or not _hover_id.is_empty():
		_hover = {}
		_hover_id = ""
		_redraw()


func handle_input(e: InputEvent) -> void:
	# 主场景先收到 _input，面板按钮随后才收到 GUI 事件。这里不吞事件。
	if e is InputEventMouse and (toolbar.blocks(e.position) or (city_panel.visible and city_panel.get_global_rect().has_point(e.position))):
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
		if mb.pressed:
			_stop_flight()
			toolbar.query.release_focus()
			if mb.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT] and not Rect2(map_view.position,map_view.size).has_point(mb.position): return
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
					for hit_mark in _saved_hits:
						if mb.position.distance_to(hit_mark.point)<12:
							var mark: Dictionary = hit_mark.mark
							var place := places.by_id(mark.id)
							if place.is_empty(): destination.open_mark(mark)
							else: destination.open_settle(place)
							return
					var hit := _poi_pick(mb.position, true)
					if not hit.is_empty():
						_poi_open(hit)
						return
					if city_panel.visible: destination._fold()
					if toolbar.drawer.visible: toolbar.fold()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			pin_drag = mb.pressed
			if mb.pressed:
				_clear_hover()
				var focus := get_viewport().gui_get_focus_owner()
				if focus != null and city_panel != null and city_panel.is_ancestor_of(focus):
					focus.release_focus()
				marks.guide(_custom(mb.position))
				map_root.queue_redraw()
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			else:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				if has_pin: destination.open_mark(marks.active)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(map_zoom * 1.25,mb.position)
			map_root.queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(map_zoom / 1.25,mb.position)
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
			if Rect2(map_view.position,map_view.size).has_point(mm.position): marks.guide(_custom(mm.position))
			if Input.mouse_mode != Input.MOUSE_MODE_HIDDEN:
				Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
			map_root.queue_redraw()
	elif e is InputEventKey and e.pressed and (e.keycode == KEY_ENTER or e.keycode == KEY_SPACE):
		var focused := get_viewport().gui_get_focus_owner()
		if focused != null and city_panel != null and city_panel.is_ancestor_of(focused):
			return
		if has_pin and not pin_drag and not e.echo:
			get_viewport().set_input_as_handled()
			if destination.selected.is_empty() or not Marks.same(destination.selected,marks.active):
				if marks.active.id!="" and not places.by_id(marks.active.id).is_empty():destination.open_settle(places.by_id(marks.active.id))
				else:destination.open_mark(marks.active)
			if not destination._route_blocked: travel_requested.emit(pin_ll,marks.active.id!="")

func _custom(p: Vector2) -> Dictionary:
	var ll := _screen_to_lonlat(p)
	return Marks.entry(ll,"路标 %.2f · %.2f"%[ll.x,ll.y])

func _stop_flight() -> void:
	if _flight and _flight.is_valid(): _flight.kill()

func fly(to: Vector2, target: float) -> void:
	_stop_flight()
	_clear_hover()
	var from := map_center
	var z := map_zoom
	if Palace.reduced_motion:
		_frame_focus(1.0,from,to,z,target)
		return
	_flight = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_flight.tween_method(_frame_focus.bind(from,to,z,target),0.0,1.0,.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _frame_focus(t: float, start: Vector2, end: Vector2, z: float, target: float) -> void:
	map_center = start.lerp(end,t)
	map_zoom = lerpf(z,target,t)
	_clamp_map_center()
	_redraw()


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
	var color := Color(0.19,0.30,0.29,fade*.74)
	for y in range(lo.y,hi.y+1):
		for x in range(lo.x,hi.x+1):
			var cell: TG.RiverSurface.MapCell = TG.RiverSurface.map_cells.get(Vector2i(x,y))
			if cell == null:
				continue
			var lines := cell.detail if ppd>=82.0 else cell.regional if ppd>=22.0 else cell.overview
			if lines.is_empty():
				continue
			# 发丝线保持一像素宽，放大后按比例增宽。只画可见块内同源的真实河段。
			var width := -1.0 if ppd < 28.0 else clampf(ppd*0.0026,1.28,5.4)/ppd
			map_hydro.draw_multiline(lines,color,width,width>0)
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
	map_center = _opening_center(map_center,get_viewport().get_visible_rect().size)


func _zoom_min() -> float:
	return 1.0


## 以鼠标位置为轴心缩放
func _zoom_at(target_zoom: float, at := Vector2.INF) -> void:
	var vs := get_viewport().get_visible_rect().size
	var mp := get_viewport().get_mouse_position() if not at.is_finite() else at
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
		_map_mat.set_shader_parameter("zoom", map_zoom)
		_map_mat.set_shader_parameter("political",float(toolbar.political))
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
	destination.position_panel(vs)
	if map_zoom>4.0 and not toolbar.political: _draw_west_density(Rect2(Vector2.ZERO,vs))
	_draw_route(vs)
	_draw_settle_layer(content_rect)
	_proj_debug(content_rect)
	if map_hydro != null and _hydro_rect!=content_rect:
		_hydro_rect=content_rect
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


func _draw_route(vs: Vector2) -> void:
	var k := minf(vs.x/1440.0,vs.y/810.0)
	var here := _lonlat_to_screen_off(destination.origin,0.0)
	if has_pin:
		var goal := _lonlat_to_screen_off(pin_ll,0.0)
		if goal.distance_to(here)<2:return
		var clipped := Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([here,goal]),PackedVector2Array([Vector2.ZERO,Vector2(vs.x,0),vs,Vector2(0,vs.y)]))
		for line in clipped:
			if line.size()>=2 and line[0].distance_to(line[-1])>2:
				map_root.draw_line(line[0],line[-1],Color("391f19aa"),3.6*k,true)
				map_root.draw_dashed_line(line[0],line[-1],Color("ffcd79"),2*k,10*k)

func _draw_wayfinding(vs: Vector2) -> void:
	var k := minf(vs.x/1440.0,vs.y/810.0)
	var edge := vs.x-city_panel.size.x*city_panel.scale.x if city_panel.visible else vs.x
	toolbar.layout(vs,edge)
	toolbar.footer.queue_redraw()
	var screen := Rect2(Vector2.ZERO,vs)
	var here := _lonlat_to_screen_off(destination.origin,0.0)
	_saved_hits.clear()
	for mark in marks.saved:
		var pos := _lonlat_to_screen_off(mark.ll,0.0)
		if not screen.has_point(pos):continue
		_saved_hits.append({"mark":mark,"point":pos})
		Palace.diamond(map_root,pos,10*k,Color("10201d"))
		Palace.diamond(map_root,pos,8*k,Palace.GOLD,true)
		Palace.diamond(map_root,pos,4*k,Palace.PAPER)
	if has_pin:
		var p := _lonlat_to_screen_off(pin_ll,0.0)
		if screen.has_point(p):
			var top := p+Vector2(0,-41)*k
			map_root.draw_line(p,top,Color("382213"),4*k,true)
			var flag := PackedVector2Array([top,top+Vector2(30,1)*k,top+Vector2(23,10)*k,top+Vector2(30,18)*k,top+Vector2(0,17)*k])
			map_root.draw_colored_polygon(flag,Color("a63422"))
			flag.append(top)
			map_root.draw_polyline(flag,Palace.GOLD,1.6*k,true)
			Palace.diamond(map_root,p,7*k,Palace.SEAL)
			Palace.diamond(map_root,p,7*k,Palace.PAPER,true)
			_saved_hits.append({"mark":marks.active,"point":p})
	if screen.has_point(here):
		map_root.draw_circle(here,11*k,Color("0a2625"))
		for radius in [11,17]:
			map_root.draw_arc(here,radius*k,0,TAU,48,Color("fff6cd"),1.6*k,true)
		Palace.diamond(map_root,here,7*k,Color("b94a2b"))
		Palace.diamond(map_root,here+Vector2.UP*18*k,4*k,Palace.PAPER)
	var north := Vector2(edge-48*k,141*k)
	map_root.draw_circle(north,23*k,Color("132423b3"))
	map_root.draw_arc(north,24*k,0,TAU,48,Palace.BRASS,k,true)
	map_root.draw_colored_polygon(PackedVector2Array([north+Vector2.UP*18*k,north+Vector2(9,12)*k,north+Vector2.DOWN*7*k,north+Vector2(-9,12)*k]),Palace.GOLD)
	Palace.text(map_root,"北",north+Vector2(-16,-39)*k,18*k,Palace.PAPER,"script",HORIZONTAL_ALIGNMENT_CENTER,32*k)
	if not _hover.is_empty() and not dragging and not pin_drag:
		var at := _lonlat_to_screen_off(_hover.ll,0.0)
		var row := places.by_id(_hover_id)
		var title := str(_hover.name)
		if row.get("faction"): title += "   ·   "+str(row.faction)
		var px := maxi(13,roundi(18*k))
		var w := minf(Palace.font("serif").get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x+40*k,edge-22*k)
		var pos := Vector2(clampf(at.x-w*.5,10*k,edge-w-10*k),at.y-68*k if at.y>150*k else at.y+30*k)
		map_root.draw_rect(Rect2(pos,Vector2(w,37*k)),Color("101e1eee"))
		map_root.draw_line(pos,pos+Vector2(w,0),Palace.BRASS,1.5)
		Palace.text(map_root,title,pos+Vector2(0,18*k),px,Palace.PAPER,"serif",HORIZONTAL_ALIGNMENT_CENTER,w)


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
	# 全图只保留灰度晕渲，省去两张彩色地貌贴图。
	var sf := FileAccess.open(GP.d("generated/map_shade.bin"), FileAccess.READ)
	if sf != null:
		var sb := sf.get_buffer(sf.get_length())
		sf.close()
		var simg := Image.create_from_data(8192, 4096, false, Image.FORMAT_R8, sb)
		simg.generate_mipmaps()
		_map_mat.set_shader_parameter("hill_tex", ImageTexture.create_from_image(simg))
		print("[地图] 阴影底图 %d MB" % int(sb.size() / 1048576))
	_map_mat.set_shader_parameter("lat_limit", LAT_LIMIT)
	# 细节层就绪前按全图高程绘制。
	var blank := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	blank.fill(Color(0, 0, 0, 1))
	_map_mat.set_shader_parameter("detail_tex", ImageTexture.create_from_image(blank))
	_map_mat.set_shader_parameter("detail_on", 0.0)
	_map_mat.set_shader_parameter("detail_org", Vector2.ZERO)
	_map_mat.set_shader_parameter("detail_span", Vector2.ONE)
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
	if destination.selected.get("id")==r.id: return 2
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


## 聚落位置保留实际坐标，重叠时压缩为小点。
var _settle_pos := {}
var _settle_vis: Array = []      # 当前缩放下要画的（按尺寸降序），绘制/拾取都遍历它
var _settle_order: Array = []    # 加载时按尺寸排一次序，避免每次重建都 sort 6535 行
var _layout_key := ""
# 大幅放大时只遍历相交的五度分区，保留大城优先的既有顺序。
var _folios := {}
func _in_view(box: Rect2) -> Array:
	if _vec_ppd<=0.0 or box.size.x<=1.0 or box.size.x/_vec_ppd>72.0:return _settle_order
	if _folios.is_empty():
		for i in _settle_order.size():
			var r: Dictionary = _settle_order[i]
			var key := Vector2i((Vector2(r.lon,r.lat)/5.).floor())
			if not _folios.has(key):_folios[key]=[]
			_folios[key].append(i)
	var a := (box.position-_vec_org)/Vector2(_vec_ppd,-_vec_ppy)+Vector2(-180,LAT_LIMIT)
	var b := (box.end-_vec_org)/Vector2(_vec_ppd,-_vec_ppy)+Vector2(-180,LAT_LIMIT)
	var ids := []
	for x in range(floori(a.x/5.),floori(b.x/5.)+1):
		for y in range(floori(b.y/5.),floori(a.y/5.)+1):
			ids.append_array(_folios.get(Vector2i(x,y),[]))
	ids.sort()
	var selected := []
	for i in ids:selected.append(_settle_order[i])
	return selected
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
	key += "|"+toolbar.nation+"|"+str(destination.selected.get("id",""))
	if key == _layout_key and not _settle_vis.is_empty():
		return
	_layout_key = key
	_settle_pos.clear()
	_settle_vis.clear()
	if _settle_order.is_empty():
		_settle_order = places.rows.duplicate()
		_settle_order.sort_custom(func(a, b): return _settle_size(str(a.get("type", ""))) > _settle_size(str(b.get("type", ""))))
	var view := cr.grow(160.0) if cr.size.x > 1.0 else Rect2()
	for r in _in_view(view):
		if not _settle_visible(r) or (toolbar.nation!="" and r.get("faction")!=toolbar.nation):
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
	var k := clampf(minf(vp_size.x/1440.0,vp_size.y/810.0),.78,2.1)
	var busy: Array[Rect2] = [Rect2(0,0,vp_size.x,83*k), Rect2(0,vp_size.y-64*k,vp_size.x,64*k)]
	busy.append(Rect2(Vector2((city_panel.position.x if city_panel.visible else vp_size.x)-90*k,74*k),Vector2(86,103)*k))
	# 为导航旗、玩家和收藏留白，避免旗杆恰好压住选中的地名。
	if has_pin:
		busy.append(Rect2(_lonlat_to_screen_off(pin_ll,0.)-Vector2(5,45)*k,Vector2(40,51)*k))
	if destination.origin.is_finite():
		busy.append(Rect2(_lonlat_to_screen_off(destination.origin,0.)-Vector2(19,22)*k,Vector2(38,41)*k))
	for mark in marks.saved:
		busy.append(Rect2(_lonlat_to_screen_off(mark.ll,0.)-Vector2.ONE*10*k,Vector2.ONE*20*k))
	var badges: Array[Dictionary] = []
	for row: Dictionary in _settle_vis:
		var p: Vector2 = _settle_pos[row.id]
		if not cr.has_point(p):continue
		var fac := str(row.faction) if row.get("faction") else ""
		var political := toolbar.political
		var lit: bool = _hover_id==row.id or destination.selected.get("id")==row.id or (toolbar.nation!="" and toolbar.nation==fac)
		var major: bool = row.type in ["capital","city"]
		var prominent: bool = lit or (not _settle_crowded.get(row.id,false) and _settle_mode(row)==2)
		if not prominent:
			_add_dot(colors.banner(fac) if political else Color("453d30bc"),p,2.1*k)
			continue
		badges.append(row)
		var span := 22*k if major else 15*k
		busy.append(Rect2(p-Vector2.ONE*span*.5,Vector2.ONE*span))
	_flush_dots()
	colors.begin(busy)
	for row in badges:
		var p: Vector2 = _settle_pos[row.id]
		var lit: bool = _hover_id==row.id or destination.selected.get("id")==row.id
		colors.symbol(map_root,row,p,k,toolbar.political,lit)
		var capital: bool = row.type=="capital"
		if _hover_id==row.id or (map_zoom<100 and not lit):continue
		if map_zoom<185 and row.type not in ["capital","city"] and not lit:continue
		var px := maxi(13,roundi(k*(22 if capital else 18 if row.type=="city" else 16)))
		colors.label(map_root,p,str(row.name),px,Color("592c20") if capital else Color("332b22"),vp_size,(20 if capital else 14)*k)


func _map_point_pub(lon: float, lat: float) -> Vector2:
	# 和地图底图同一个变换（_vec_org/_vec_ppd 是画布投影）。
	# 别再换成 _lonlat_to_screen_off：那是屏幕坐标，两者不在一个空间。
	return _vec_org + Vector2((lon + 180.0) * _vec_ppd, (LAT_LIMIT - lat) * _vec_ppy)
