extends Node
## 世界常驻界面。控件与舆图同属主界面层，镜头朝向由当前观察模式提供。
const COMPASS_MARK_Y := 9.0
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Field := preload("res://scripts/ui/common/field_ink.gd")
const Mini := preload("res://scripts/ui/hud/field_minimap.gd")
const Director := preload("res://scripts/army/field_director.gd")
var wilds: Director
const FieldColumn := preload("res://scripts/army/field_column.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
var terrain: Node3D
var player: Node3D
var field_column: FieldColumn
var campaign: Campaign
var _yaw: Callable
var _soul := false
var guidance: RefCounted
var hud_minimap: Mini
var compass: Control
var _compass_yaw := 1e9
var _health: ProgressBar
var _pace_label := ""

var toast_label: Label
var region_name := ""
var toast_timer: Timer
var soul_hint: Label
var minimap_position := Vector2(1e9, 1e9)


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

	compass.visible = false

	hud_minimap = Mini.new()
	hud_minimap.name = "FieldMap"
	ui_layer.add_child(hud_minimap)
	hud_minimap.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	hud_minimap.offset_left = -10 - Mini.FRAME.x
	hud_minimap.offset_right = -10
	hud_minimap.offset_top = 10
	hud_minimap.offset_bottom = 10 + Mini.FRAME.y
	hud_minimap.hide()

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


func _style_health() -> void:
	# 只改世界模式下原有血条的外观，生命值仍由角色更新。
	var bar := player.get_node_or_null("PlayerHUD/PlayerHealthBar") as ProgressBar
	if bar == null or bar.draw.is_connected(_health_text):
		return
	_health = bar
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
	if not _pace_label.is_empty():
		bar.draw_string_outline(f,Vector2(0,-10),_pace_label,HORIZONTAL_ALIGNMENT_LEFT,end-96,16,4,Field.NIGHT)
		bar.draw_string(f,Vector2(0,-10),_pace_label,HORIZONTAL_ALIGNMENT_LEFT,end-96,16,Ink.GOLD)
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
	return [hud_minimap, soul_hint, toast_label]


func update_heading(map_open: bool, observing: bool, force := false) -> void:
	if player == null:
		return
	if is_instance_valid(_health):
		var label := ""
		if not observing and player.riding and is_instance_valid(player.mount_horse):
			label = player.mount_horse.gait_label()
		if _pace_label != label:
			_pace_label = label
			_health.queue_redraw()
	compass.visible = not map_open
	if toast_label.visible and "focus_hud" in player and is_instance_valid(player.focus_hud):
		# 临时消息让出底部键位、名称和连续命中记录的位置。
		var reserve := maxf(90.0,float(player.focus_hud.clearance())+12.)
		toast_label.offset_top = -reserve-20.
		toast_label.offset_bottom = -reserve+20.
	var yaw: float = _yaw.call()
	# 主循环的世界时钟每 0.25 秒刷新一次。视角不能等那个时钟。
	if not map_open and hud_minimap:
		hud_minimap.follow(Vector2(player.global_position.x,player.global_position.z),yaw,force or _soul!=observing)
	if force or _soul != observing or absf(yaw - _compass_yaw) > 0.0004:
		_soul = observing
		_compass_yaw = yaw
		compass.queue_redraw()


func refresh_minimap(force := false) -> void:
	if player == null:
		return
	var pos := Vector2(player.global_position.x, player.global_position.z)
	var moved := force or pos.distance_squared_to(minimap_position)>(4.0 if hud_minimap.local_view else 144.0) or hud_minimap.roads_changed(terrain)
	if field_column != null or moved:
		compass.queue_redraw()
	if moved:
		minimap_position = pos
	# 只在换区、路网变化或移动超出缓冲区时重绘底图。
	hud_minimap.update_view(terrain,pos,_yaw.call(),moved,force)
	# 原地撤销追踪、队伍自行移动时，也要更新图记。旋转本身不会触发查询。
	if not _soul or force or hud_minimap.goal!=Vector2.ZERO or hud_minimap._party!=Vector2.ZERO:
		_route_mark()


func _route_mark() -> void:
	var row: Dictionary = guidance.active if guidance and not _soul else {}
	var offset := city_offset({"lon":row.ll.x,"lat":row.ll.y}) if not row.is_empty() and terrain else Vector2.ZERO
	hud_minimap.set_route(offset,str(row.get("name","")),Vector2(player.global_position.x,player.global_position.z),tracked_offset())
	compass.queue_redraw()


func set_region(town: Dictionary) -> void:
	var label := ""
	if not town.is_empty():
		label = town.name
		if town.country != "":
			label += " · " + town.country
		if town.parent != "" and town.parent != town.country:
			label += " · " + town.parent
	region_name = label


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


static func enemy_radius(meters: float) -> float:
	return 2.0 + 5.0 * (1.0 - clampf(meters / Director.INFO_RADIUS,0.,1.)) / (1.0 + meters / 350.0)


func _draw_enemies(heading: float, cx: float, ppd: float) -> void:
	if _soul or not is_instance_valid(wilds) or campaign == null:
		return
	var origin := Vector2(player.global_position.x,player.global_position.z)
	var marks := {}
	for row: Dictionary in wilds.nearby.values():
		if row.units.is_empty() or campaign.parties.status(row)!="敌对" or not campaign.parties.is_active(row):
			continue
		var delta := wilds.point(row)-origin
		var meters := delta.length()
		if meters>Director.INFO_RADIUS or meters<0.01:
			continue
		var angle := wrapf(rad_to_deg(atan2(delta.x,-delta.y))-heading,-180.,180.)
		if absf(angle)>105.:
			continue
		var x := cx+angle*ppd
		var slot := roundi(x/15.)
		if not marks.has(slot) or meters<marks[slot].y:
			marks[slot] = Vector2(x,meters)
	for mark: Vector2 in marks.values():
		var at := Vector2(mark.x,COMPASS_MARK_Y)
		var r := enemy_radius(mark.y)
		compass.draw_circle(at,r+1.2,Field.NIGHT,true,-1,true)
		compass.draw_circle(at,r,Color("ef503c"),true,-1,true)


func _draw_compass() -> void:
	if player == null:
		return
	var w: float = compass.size.x
	var h: float = compass.size.y
	var cx := w * 0.5
	var ppd := 2.05
	var heading := heading_degrees(_yaw.call())
	var font := Ink.font("serif")
	var gold := Color("ffe1a3")
	var dark := Color("151916cf")
	var axis := Vector2(cx,h-4)
	for sign_x: float in [-1.0,1.0]:
		var start := axis + Vector2(sign_x*9,0)
		var end := axis + Vector2(sign_x*218,0)
		for dy in [1,0]:
			var ink := dark if dy else gold
			compass.draw_polyline_colors(PackedVector2Array([start+Vector2(0,dy),end+Vector2(0,dy)]),
					PackedColorArray([ink,Color(ink,0)]),1.2,true)
	for deg in range(0,360,15):
		var d := wrapf(float(deg)-heading,-180.,180.)
		var alpha := 1.0-smoothstep(73.,105.,absf(d))
		if alpha<=0.: continue
		var x := cx+d*ppd
		var major := deg%45==0
		var base := Vector2(x,axis.y)
		if absf(x-cx)>8:
			var tip := base-Vector2(0,6 if major else 3)
			compass.draw_line(base,tip,Color(dark,alpha*.7),2.6,true)
			compass.draw_line(base,tip,Color(gold,alpha),1.1,true)
		if major:
			var nm: String = ["北","东北","东","东南","南","西南","西","西北"][deg/45]
			var fs := 19 if deg%90==0 else 15
			var pos := Vector2(x-32,h-15)
			compass.draw_string_outline(font,pos,nm,HORIZONTAL_ALIGNMENT_CENTER,64,fs,4,Color(dark,alpha*.85))
			compass.draw_string(font,pos,nm,HORIZONTAL_ALIGNMENT_CENTER,64,fs,Color(Ink.PAPER,alpha))
	var needle := PackedVector2Array([axis+Vector2(-6,-5),axis+Vector2(0,5),axis+Vector2(6,-5),axis+Vector2(0,-3),axis+Vector2(-6,-5)])
	compass.draw_polyline(needle,dark,3.5,true)
	compass.draw_colored_polygon(needle.slice(0,4),Ink.SEAL)
	compass.draw_polyline(needle,gold,1.3,true)

	_draw_enemies(heading,cx,ppd)
	var goal := hud_minimap.goal
	if goal.length()>2.0 and not _soul:
		var off := wrapf(rad_to_deg(atan2(goal.x,-goal.y))-heading,-180,180)
		var top := Vector2(cx+clampf(off,-103,103)*ppd,COMPASS_MARK_Y)
		Ink.diamond(compass,top,9,Field.NIGHT)
		Ink.diamond(compass,top,7,Color("ffb670"))
		Ink.diamond(compass,top,4,Ink.SEAL)
		if absf(off)>103:
			compass.draw_line(top,top+Vector2(signf(off)*13,0),Ink.GOLD,2.0,true)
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
				Ink.diamond(compass,marker,5,Field.NIGHT)
				Ink.diamond(compass,marker,3.5,tint,true)
