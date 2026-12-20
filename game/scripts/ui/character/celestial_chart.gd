extends Control
## 天赋只看自身。四象的星位是展示分组，修习属性和等级直接读取成长数据。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Growth := preload("res://scripts/world/world_growth.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const IVORY := Color("f6ead2")
const GOLD := Color("ffd597")
const DIM := Color("b1bdc0")
const SIGNS := ["东方青龙","北方玄武","西方白虎","南方朱雀"]
const ATTR := ["力","智","敏","魅"]
const TONES := [Color("9dd7c0"),Color("a6cae0"),Color("efd5ab"),Color("efa18b")]
const CHAIN := [
	["负重","铁骨","盾防","武器掌握","强击"],
	["工机","教练","巫术","俘虏管理"],
	["强弓","骑射","骑术","跑动","强掷"],
	["声乐","识人","统御","口才"],
]
# 星图从盾防开始。角度和下方名签使用同一位置，允许跨过一周的起点。
const FIRST := 2
const ALTS := [[27,-52,19,71,-38],[-36,58,-71,15],[-33,54,-41,18,-62],[-43,37,-31,40]]
const THREADS := [[0,1,1,2,2,3,3,4,1,4],[0,1,1,2,2,3,0,2],[0,1,0,2,1,3,2,3,3,4],[0,1,1,2,2,3,0,2]]
var _book
var _game: Campaign
var _labels := {}
var _points := {}
var _buttons := {}
var _glyph: Texture2D
var _mist: Texture2D
var _light: Texture2D
var _beasts: Texture2D
var _details: Label
var _level: Label
var _back: Button
var _ring: Array[String] = []
var _sectors: Array[int] = []
var _altitude: Array[float] = []
var _axis: Array[float] = []
var _angles := {}
var _sky_dust := PackedVector3Array()
var _center := Vector2.ZERO
var _radius := 0.0
var _yaw := 0.0
var _goal := 0.0
var _zoom := 0.0
var _zoom_to := 0.0
var _lift := 0.0
var _lift_to := 0.0
var _origin := 0.0
var _anchor := Vector2.ZERO
var _holding := false
var _dragged := false
var _last_scroll := -100
var _chosen := ""
var _display := ""
var _root_info := false
var _advance := 0.0
var _header_layer := 0


func build(book,width: float) -> void:
	name = "CelestialChart"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(width,720)
	_book = book
	_game = book._game
	_header_layer = book._header.z_index
	book._header.z_index = book._body.z_index + 1
	_center = Vector2(width*.5,269)
	_radius = width*.5
	_glyph = Ink.art("celestial_guardians")
	_beasts = Ink.art("celestial_beasts")
	_light = Ink.art("celestial_light")
	_mist = Ink.art("celestial_mist")
	for i in 4:
		_axis.append(_ring.size() + (CHAIN[i].size()-1)*.5)
		for j in CHAIN[i].size():
			var key: String = CHAIN[i][j]
			assert(key in Growth.PERSONAL or key in Growth.MIXED)
			_ring.append(key)
			_sectors.append(i)
			_altitude.append(float(ALTS[i][j]))
			var label := _key("Skill_"+key,Vector2(170,68),_select.bind(key))
			label.accessibility_name = "%s，自身 %d 级" % [key,_game.growth.level(key)]
			label.draw.connect(_caption.bind(key,label))
			_labels[key] = label
			var b := _key("Star_"+key,Vector2(65,65),_select.bind(key))
			b.accessibility_name = key
			b.draw.connect(_star.bind(key,b))
			_buttons[key] = b
	_goal = posmod(book._bearing+FIRST,_ring.size())
	_yaw = _goal
	_top_band()
	var mastery := _key("OpenMastery",Vector2(187,48),book._mastery_page.bind(true))
	mastery.text = "兵器熟练度  〉"
	mastery.position = Vector2(width-240,84)
	mastery.add_theme_font_size_override("font_size",21)
	mastery.add_theme_color_override("font_color",GOLD)
	mastery.draw.connect(func(): Ink.rule(mastery,Vector2(14,46),Vector2(173,46),.67,false))
	for step: int in [-1,1]:
		var arrow := _key("SkyPrevious" if step<0 else "SkyNext",Vector2(57,55),turn.bind(step))
		arrow.text = "〈" if step<0 else "〉"
		arrow.add_theme_font_size_override("font_size",33)
		arrow.position = Vector2(_center.x+step*159-28,82)
		arrow.accessibility_name = "上一项" if step<0 else "下一项"
	_level = book._label(book._body,"",38,522,width-76,42,17,GOLD,HORIZONTAL_ALIGNMENT_CENTER)
	_level.name = "SkillProgress"
	_details = book._note(book._body,"",_center.x-486,573,972,74,18,Ink.TEXT)
	_details.name = "LedgerDescription"
	_details.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_details.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_details.add_theme_constant_override("line_spacing",3)
	_back = Ink.button(book._body, "〈  返回环视", 18, "script")
	_back.name = "SkillBack"
	Ink.at(_back,22,660,155,45)
	_back.pressed.connect(_return_to_ring)
	var rnd := RandomNumberGenerator.new()
	rnd.seed = 20928
	for n in 426:
		_sky_dust.append(Vector3(rnd.randf_range(-PI,PI),rnd.randf_range(-224,211),rnd.randf_range(.3,1.68)))
	set_process(false)
	inspect(book._skill,false)
	book._message("拖动、滚轮或 ← → 环顾　　　点选近看　　　Q / E 切换四象　　　右键返回", DIM)


func _exit_tree() -> void:
	if is_instance_valid(_book) and is_instance_valid(_book._header):
		_book._header.z_index = _header_layer


func _key(id: String, wh: Vector2, action: Callable) -> Button:
	var b := Ink.button(_book._body,"",18,"script")
	b.name = id
	b.size = wh
	b.pivot_offset = wh*.5
	b.focus_mode = FOCUS_NONE
	b.pressed.connect(action)
	b.mouse_entered.connect(b.queue_redraw)
	b.mouse_exited.connect(b.queue_redraw)
	return b


func _top_band() -> void:
	var growth := _game.growth
	var gift := growth.roots()
	var root_button := _key("Roots",Vector2(180,53),_toggle_root)
	root_button.position = Vector2(146,12)
	root_button.text = "根骨　" + (str(gift.name) if growth.root!="" else "未定")
	root_button.add_theme_font_size_override("font_size",21)
	root_button.add_theme_color_override("font_color",IVORY)
	var limit := Ink.label(_book._body, "技能上限　%d 级" % growth.skill_limit(),19,IVORY,"script",HORIZONTAL_ALIGNMENT_CENTER)
	Ink.at(limit,size.x-334,13,173,51)
	for i in 4:
		var b := _key("Guardian_"+str(i),Vector2(139,57),_house.bind(i))
		b.position = Vector2(_center.x+(i-1.5)*145-69.5,10)
		b.accessibility_name = "%s，%s %d" % [SIGNS[i],ATTR[i],growth.attributes[ATTR[i]]]
		b.tooltip_text = "转向"+SIGNS[i]
		b.draw.connect(_guardian.bind(i,b))


func _current() -> int:
	return posmod(roundi(_yaw),_ring.size())


func _front() -> int:
	return _sectors[_current()]


func _delta_to(index: int) -> int:
	var half := _ring.size()/2
	return wrapi(index-roundi(_goal),-half,half)


func _house(index: int) -> void:
	var place := roundi(_axis[posmod(index,4)])
	_set_target(roundf(_goal)+_delta_to(place))


func turn(step: int) -> void:
	_set_target(roundf(_goal)+step)


func _select(key: String) -> void:
	if _dragged or not _labels.has(key):
		return
	_set_target(roundf(_goal)+_delta_to(_ring.find(key)),key)


func _set_target(target: float, key := "") -> void:
	_holding = false
	_root_info = false
	_goal = target
	_book._bearing = posmod(roundi(target)-FIRST,_ring.size())
	if Ink.reduced_motion:
		_yaw = target
	_book._inspect_skill(key)


func _return_to_ring() -> void:
	_root_info = false
	_book._inspect_skill("")


func _toggle_root() -> void:
	_root_info = not _root_info
	_book._inspect_skill("")


func inspect(key: String, animate := true) -> void:
	if key != "" and not _labels.has(key):
		return
	_chosen = key
	_zoom_to = 0.0 if key=="" else 1.0
	_lift_to = 0.0 if key=="" else clampf(-_altitude[_ring.find(key)]*.75,-36.0,38.0)
	_back.visible = _root_info or key!=""
	_display = ""
	if not animate or Ink.reduced_motion:
		_zoom = _zoom_to
		_lift = _lift_to
		_project()
	else:
		_update_text()
		set_process(true)


func _update_text() -> void:
	var key := _ring[_current()]
	if _display == key:
		return
	_display = key
	var growth := _game.growth
	var gift := growth.roots()
	if _root_info:
		var strong := PackedStringArray()
		for skill: String in gift.skills:
			if _labels.has(skill):
				strong.append(skill)
		_level.text = "%s出身　　　所长　%s　　　学习速度　×%.1f" % [_game.rules.origin_name(),gift.focus,gift.speed]
		var specialty := "个人技能均按%s的学习速度修习。" % gift.name if strong.is_empty() else "擅长　" + "、".join(strong)
		_details.text = specialty+"\n智力每十点，技能上限提高一级。等待时读书能增长智力。"
		_advance = -1.0
		return
	var grade := growth.level(key)
	var xp := float(growth.xp.get(key,0.0))
	var need := (grade+1)*10.0
	var full := grade >= growth.skill_limit()
	var rate := float(gift.speed)*(1.25 if key in gift.skills else 1.0)
	_advance = 1.0 if full else clampf(xp/need,0,1)
	var progress := "已达当前上限" if full else "历练　%.1f / %d" % [xp,roundi(need)]
	_level.text = "%s　·　%s　　　自身 %d 级　　　%s　　　学习速度　×%.2f" % [
		"兼修" if key in Growth.MIXED else "个人",Growth.ASPECT.get(key,"智"),grade,progress,rate]
	_details.text = "在城镇晋升士兵时获得历练。" if key=="教练" else _book.LEARNING.get(key,"尚无专门的修习途径。")


func _finish_drag(interrupted := false) -> void:
	var goal := roundi(_yaw)
	if absf(_yaw-_origin)>.25 and goal==roundi(_origin):
		goal += 1 if _yaw > _origin else -1
	_set_target(goal)
	if not interrupted:
		_release_drag.call_deferred()


func _release_drag() -> void:
	_dragged = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and _holding:
		_holding = false
		if _dragged:
			_finish_drag(true)


func route_input(event: InputEvent) -> bool:
	if event is InputEventKey:
		if event.keycode not in [KEY_LEFT,KEY_RIGHT,KEY_Q,KEY_E,KEY_ENTER,KEY_KP_ENTER]:
			return false
		if event.pressed and not event.echo:
			var step := 1 if event.keycode in [KEY_RIGHT,KEY_E] else -1
			if event.keycode in [KEY_LEFT,KEY_RIGHT]:
				turn(step)
			elif event.keycode in [KEY_Q,KEY_E]:
				_house(_sectors[posmod(roundi(_goal),_ring.size())]+step)
			else:
				_select(_ring[posmod(roundi(_goal),_ring.size())])
		return true
	if not event is InputEventMouse:
		return false
	var p: Vector2 = get_global_transform_with_canvas().affine_inverse()*event.position
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP:
				if event.pressed and Time.get_ticks_msec()-_last_scroll>=85:
					_last_scroll = Time.get_ticks_msec()
					turn(1 if event.button_index==MOUSE_BUTTON_WHEEL_DOWN else -1)
				return true
			MOUSE_BUTTON_RIGHT:
				if event.pressed:
					if _chosen!="" or _root_info:
						_return_to_ring()
					else:
						_book._dismiss()
				return true
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					_holding = p.y>136 and p.y<521
					_dragged = false
					_anchor = p
					_origin = _yaw
				elif _holding:
					_holding = false
					if _dragged:
						_finish_drag()
				elif _dragged:
					_release_drag.call_deferred()
	elif event is InputEventMouseMotion and _holding:
		if (event.button_mask & MOUSE_BUTTON_MASK_LEFT)==0:
			_holding = false
			if _dragged:
				_finish_drag(true)
			return false
		var dx := p.x-_anchor.x
		if absf(dx)>7 or _dragged:
			_dragged = true
			if _chosen!="" or _root_info:
				_return_to_ring()
			_yaw = _origin-dx/(_radius*.275)
			_goal = _yaw
			_project()
			return true
	return false


func _process(delta:float) -> void:
	if not is_visible_in_tree():
		set_process(false)
		return
	if not _holding:
		_yaw = lerpf(_yaw,_goal,1.0-exp(-delta*10.5))
	_zoom = lerpf(_zoom,_zoom_to,1.0-exp(-delta*9.7))
	_lift = lerpf(_lift,_lift_to,1.0-exp(-delta*9.7))
	if absf(_yaw-_goal)<.0007 and absf(_zoom-_zoom_to)<.001 and absf(_lift-_lift_to)<.05:
		_yaw = _goal
		_zoom = _zoom_to
		_lift = _lift_to
		set_process(false)
	_project()


func _angle(i: float) -> float:
	return wrapf((i-_yaw)*TAU/_ring.size(),-PI,PI)


func _project() -> void:
	for i in _ring.size():
		var key := _ring[i]
		var a := _angle(i)
		var z := 1.0/(1.0+.85*(1.0-cos(a)))
		var side := sin(a*.5)*_radius
		var height := _altitude[i]*z*(1.0+.25*_zoom) + _lift + (1.0-z)*69.0
		var point := _center+Vector2(side*(1.31+.39*_zoom),height)
		_points[key] = point
		_angles[key] = a
		var star: Button = _buttons[key]
		star.visible = point.x>5 and point.x<size.x-5 and absf(a)<1.86
		if star.visible:
			star.position = point-star.pivot_offset
			star.scale = Vector2.ONE*(.36+.64*z+.18*_zoom)
			star.modulate.a = 1.0-smoothstep(1.05,1.77,absf(a))
			star.mouse_filter = MOUSE_FILTER_STOP if star.modulate.a>.42 else MOUSE_FILTER_IGNORE
			star.queue_redraw()
		var b: Button = _labels[key]
		var x := _center.x+1.59*side
		var prominence := 1.0-smoothstep(0.0,.38,absf(a))
		b.visible = x>0 and x<size.x
		if b.visible:
			b.position = Vector2(x,486.0+absf(a)*8)-b.pivot_offset
			b.scale = Vector2.ONE*(.82+.18*prominence)
			b.modulate.a = (1.0-smoothstep(.82,1.32,absf(a)))*(.82+.18*prominence)
			b.mouse_filter = MOUSE_FILTER_STOP if b.modulate.a>.4 else MOUSE_FILTER_IGNORE
			b.queue_redraw()
	var sky: TextureRect = _book._sky
	sky.pivot_offset = sky.size*.5
	sky.scale = Vector2.ONE*(1.09+_zoom*.049)
	var phase := _yaw*TAU/_ring.size()
	sky.position = Vector2(-sin(phase)*sky.size.x*.035,cos(phase)*sky.size.y*.018+_lift*.095)
	_update_text()
	for i in 4:
		_book._body.get_node("Guardian_"+str(i)).queue_redraw()
	queue_redraw()


func _guardian(index: int,b: Button) -> void:
	var attr: String = ATTR[index]
	var value := int(_game.growth.attributes[attr])
	var effort := float(_game.growth.effort.get(attr,0.0))
	var part := 1.0 if value>=100 else clampf(effort/(20.0 if value<20 else 100.0),0,1)
	var tone: Color = TONES[index]
	var lit := _front()==index or b.is_hovered()
	var side := float(_glyph.get_height())
	if lit:
		b.draw_texture_rect(_light,Rect2(-9,-5,71,71),false,Color(tone,.28))
	b.draw_texture_rect_region(_glyph,Rect2(1,3,51,51),Rect2(side*index,0,side,side),Color(Color.WHITE,1.0 if lit else .7))
	Ink.text(b,attr,Vector2(59,24),20,tone,"script")
	Ink.text(b,str(value),Vector2(80,23),21,IVORY,"serif",HORIZONTAL_ALIGNMENT_RIGHT,36)
	b.draw_line(Vector2(58,43),Vector2(119,43),Color(tone,.35),1)
	if part>0:
		b.draw_line(Vector2(58,43),Vector2(58+61*part,43),tone,2)
	if lit:
		Ink.diamond(b,Vector2(69,65),4,GOLD)


func _caption_size(label: String,prominence: float,width: float) -> int:
	var px := roundi(25+8*prominence)
	var face := Ink.font("script")
	while px>18 and face.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width-4:
		px -= 1
	return px


func _caption(key: String,b: Button) -> void:
	var a: float = _angles[key]
	var main := 1.0-smoothstep(0.0,.38,absf(a))
	var grade := _game.growth.level(key)
	var c := IVORY.lerp(GOLD,main)
	if b.is_hovered():
		c = Color("fff4d4")
	var label := "%s %d" % [key,grade]
	var size_px := _caption_size(label,main,b.size.x)
	var p := Vector2(0,31)
	Ink.text(b,label,p+Vector2(1,2),size_px,Color("040912"),"script",HORIZONTAL_ALIGNMENT_CENTER,b.size.x)
	Ink.text(b,label,p,size_px,c,"script",HORIZONTAL_ALIGNMENT_CENTER,b.size.x)
	if key in _game.growth.roots().skills:
		Ink.diamond(b,Vector2(b.size.x*.5,5),3.5,Ink.GOLD,true)


func _star(key: String,b: Button) -> void:
	var a: float = _angles[key]
	var main := 1.0-smoothstep(0.0,.38,absf(a))
	var bright := key == _chosen or b.is_hovered()
	var c: Color = TONES[_sectors[_ring.find(key)]].lerp(GOLD,main)
	var p := b.pivot_offset
	var r := 8.0 + main*8.0 + (3.0 if bright else 0.0)
	var spread := r*5.2
	b.draw_texture_rect(_light,Rect2(p-Vector2.ONE*spread,Vector2.ONE*spread*2),false,c)
	b.draw_arc(p,r,0,TAU,60,Color(c,.77),1.1,true)
	if main>.04 or bright:
		Ink.diamond(b,p,r+6,Color(c,1.0 if bright else main*.86),true)
	if key in _game.growth.roots().skills:
		Ink.diamond(b,p,r+1,Color(GOLD,.86),true)
	Ink.diamond(b,p,4.4+main*3,IVORY)
	b.draw_circle(p,2.5,Color.WHITE,true,-1,true)


func _draw() -> void:
	if _points.is_empty():
		return
	var phase := _yaw*TAU/_ring.size()
	var haze := _center+Vector2(-sin(phase)*_radius*.24,cos(phase)*28+_lift*.23)
	var ext := Vector2(_radius*2.71,725.0)*(1.0+_zoom*.18)
	draw_texture_rect(_mist,Rect2(haze-ext*.5,ext),false,Color(1,1,1,.78))
	for star: Vector3 in _sky_dust:
		var a := wrapf(star.x-phase,-PI,PI)
		if absf(a)>2.65:
			continue
		var point := _center+Vector2(_radius*1.10*sin(a*.5)*(1.0+_zoom*.08),star.y*(1.0-.19*cos(a))+_lift*.32+18*sin(a))
		var alpha := smoothstep(79,151,point.y)*(1.0-smoothstep(394,455,point.y))
		draw_circle(point,star.z,Color(Color("c1dded") if star.z<1.35 else Color("ffe1b3"),alpha*.62),true,-1.0,true)
		if star.z>1.43:
			draw_texture_rect(_light,Rect2(point-Vector2(11,11),Vector2(22,22)),false,Color(IVORY,alpha*.54))
	for g in 4:
		var a := _angle(_axis[g])
		if absf(a)>2.35:
			continue
		var z := 1.0/(1.0+.68*(1.0-cos(a)))
		var center := _center+Vector2(_radius*1.33*sin(a*.5)*(1.0+_zoom*.22),17.0*(1.0-z)+_lift*.64)
		var height := z*(353.0+44.0*_zoom)
		var wh := Vector2(height*2.0*(.76+.24*z),height)
		var art_w := float(_beasts.get_width())*.25
		var fade := 1.0-smoothstep(1.50,2.34,absf(a))
		draw_texture_rect_region(_beasts,Rect2(center-wh*.5,wh),Rect2(g*art_w,0,art_w,_beasts.get_height()),Color(Color.WHITE,fade*(.27+.34*z)))
		var tint: Color = TONES[g]
		for n in range(0,THREADS[g].size(),2):
			var first: String = CHAIN[g][THREADS[g][n]]
			var next: String = CHAIN[g][THREADS[g][n+1]]
			var p: Vector2 = _points[first]
			var q: Vector2 = _points[next]
			if absf(p.x-q.x)>size.x*.8:
				continue
			var v := p.direction_to(q)
			var lit := first == _display or next == _display
			var tone := GOLD if lit else tint
			var start := p+v*(17.0 if first==_display else 9.0)*z
			var end := q-v*(17.0 if next==_display else 9.0)*z
			draw_line(start,end,Color(tone,fade*(.78 if lit else .55)),1.4 if lit else 1.05,true)
			if p.distance_to(q)>124.0:
				var star := start.lerp(end,.42)
				Ink.diamond(self,star,2.6,Color(tone,fade))
				draw_texture_rect(_light,Rect2(star-Vector2(12,12),Vector2(24,24)),false,Color(tone,fade*.89))
	_draw_band()


func _fade_band(y: float,h: float,top: Color,bottom: Color) -> void:
	draw_polygon(PackedVector2Array([Vector2(0,y),Vector2(size.x,y),Vector2(size.x,y+h),Vector2(0,y+h)]),PackedColorArray([top,top,bottom,bottom]))


func _draw_band() -> void:
	var fog := Color("040a10f0")
	var clear := Color(fog,0)
	_fade_band(0,80,fog,Color(fog,.48))
	_fade_band(80,64,Color(fog,.48),clear)
	_fade_band(386,132,clear,fog)
	_fade_band(518,202,fog,Color("05090dfc"))
	Ink.rule(self,Vector2(45,75),Vector2(size.x-45,75),.74)
	for x: float in [139.0,size.x-155.0]:
		draw_line(Vector2(x,19),Vector2(x,55),Color(Ink.BRASS,.44),1.0)
	var index := _front()
	var title: String = SIGNS[index]
	var mid := _center.x
	Ink.text(self,title,Vector2(mid-122,109),25,TONES[index],"title",HORIZONTAL_ALIGNMENT_CENTER,244)
	for sign_dir: int in [-1,1]:
		Ink.rule(self,Vector2(mid+sign_dir*69,109),Vector2(mid+sign_dir*116,109),.52,false)
		Ink.diamond(self,Vector2(mid+sign_dir*71,109),2.8,Ink.GOLD)
	var steady := 1.0-smoothstep(.02,.105,absf(_yaw-roundf(_yaw)))
	if steady>0:
		for x: float in [mid-100,mid+100]:
			Ink.diamond(self,Vector2(x,486),3.7,Color(Ink.GOLD,steady))
	if _advance>=0:
		draw_line(Vector2(mid-246,565),Vector2(mid+246,565),Color(Ink.BRASS,.55),2.0)
		if _advance>0.0:
			draw_line(Vector2(mid-246,565),Vector2(mid-246+_advance*492.0,565),GOLD,2.0)
			Ink.diamond(self,Vector2(mid-246+_advance*492.0,565),3.1,GOLD)
		Ink.diamond(self,Vector2(mid-249,565),4,Ink.BRASS,true)
		Ink.diamond(self,Vector2(mid+249,565),4,Ink.BRASS,true)
	Ink.rule(self,Vector2(45,652),Vector2(size.x-45,652),.5,false)
