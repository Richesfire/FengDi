extends Control
## 地图自己的固定工具栏和侧栏。输入框编辑时世界快捷键不接管文字。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Field := preload("res://scripts/ui/common/field_ink.gd")
const Marks := preload("res://scripts/ui/map/march_marks.gd")
const Place := preload("res://scripts/ui/map/map_destination.gd")
var atlas
var mode := ""
var political := false
var nation := ""
var drawer := Control.new()
var query := LineEdit.new()
var choices: Array[Button] = []
var rows := []
var page := 0
var tabs := {}
var prev: Button
var next: Button
var tools := Control.new()
var footer := Control.new()
var _cursor := 0
var _stamp := Vector2.ZERO
var _width := 0.0
const PAGE := 8

func setup(book) -> void:
	atlas = book
	mouse_filter = MOUSE_FILTER_IGNORE
	name = "AtlasTools"
	for part in [tools,footer,drawer]:
		add_child(part)
		part.mouse_filter = MOUSE_FILTER_STOP
		part.mouse_force_pass_scroll_events = false
	drawer.name = "Index"
	drawer.hide()
	drawer.draw.connect(_draw_drawer)
	tools.draw.connect(_head)
	footer.draw.connect(_foot)
	for id in ["山川","势力","寻地","地标","归位","全境","收起"]:
		var btn := Ink.button(tools,id,21,"serif")
		btn.name = id
		btn.pressed.connect(_press.bind(id))
		btn.focus_mode = FOCUS_NONE
		tabs[id] = btn
	drawer.add_child(query)
	query.name = "Query"
	query.placeholder_text = "地名、势力、郡属或原名"
	query.clear_button_enabled = true
	query.max_length = 48
	query.add_theme_font_override("font",Ink.font())
	query.add_theme_font_size_override("font_size",18)
	query.add_theme_color_override("font_color",Ink.PAPER)
	query.add_theme_color_override("font_placeholder_color",Ink.MUTED)
	query.add_theme_color_override("caret_color",Ink.GOLD)
	for id in ["normal","focus"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Color("0a1314dc")
		box.border_width_bottom = 1
		box.border_color = Ink.GOLD if id=="focus" else Ink.RULE
		box.content_margin_left = 14
		box.content_margin_right = 10
		query.add_theme_stylebox_override(id,box)
	query.text_changed.connect(func(_value): refresh())
	query.text_submitted.connect(func(_v): choose(_cursor))
	for i in PAGE:
		var b := Ink.button(drawer,"",18,"serif")
		b.name = "Result"+str(i)
		b.pressed.connect(choose.bind(i))
		b.mouse_entered.connect(_highlight.bind(i))
		b.draw.connect(_draw_row.bind(i))
		b.focus_mode = FOCUS_NONE
		choices.append(b)
	prev = Ink.button(drawer,"上一页",16)
	next = Ink.button(drawer,"下一页",16)
	prev.pressed.connect(turn.bind(-1))
	next.pressed.connect(turn.bind(1))
	var collapse := Ink.button(drawer,"合起",16)
	collapse.name = "Fold"
	collapse.pressed.connect(fold)
	for button in [prev,next,collapse]:
		button.focus_mode = FOCUS_NONE
	drawer.gui_input.connect(_wheel)

func layout(vs: Vector2, edge: float) -> void:
	if vs == _stamp and is_equal_approx(edge,_width): return
	_stamp = vs
	_width = edge
	var k := minf(vs.x/1440.0,vs.y/810.0)
	scale = Vector2.ONE*k
	size = vs/k
	var w := edge/k
	Ink.at(tools,0,0,w,78)
	Ink.at(footer,0,size.y-58,w,58)
	for i in 4:
		Ink.at(tabs[["山川","势力","寻地","地标"][i]],w*.5-178+i*90,14,86,49)
	for i in 3:
		Ink.at(tabs[["归位","全境","收起"][i]],w-263+i*80,16,77,44)
	Ink.at(drawer,0,78,346,size.y-136)
	Ink.at(drawer.get_node("Fold"),260,10,68,32)
	Ink.at(query,24,55,298,45)
	var dy := (drawer.size.y-177)/PAGE
	for i in PAGE:
		Ink.at(choices[i],16,112+dy*i,314,dy)
	Ink.at(prev,21,drawer.size.y-54,82,36)
	Ink.at(next,244,drawer.size.y-54,82,36)
	tools.queue_redraw()
	footer.queue_redraw()
	drawer.queue_redraw()

func blocks(p: Vector2) -> bool:
	return tools.get_global_rect().has_point(p) or footer.get_global_rect().has_point(p) or (drawer.visible and drawer.get_global_rect().has_point(p))

func _press(id: String) -> void:
	if id=="收起":
		atlas.close_requested.emit()
		return
	if id=="山川":
		political = false
		fold()
	elif id=="归位" or id=="全境":
		fold()
		atlas.destination._fold()
		atlas.fly(atlas.destination.origin if id=="归位" else Vector2.ZERO, maxf(16.0,atlas.map_zoom) if id=="归位" else 1.0)
	elif id==mode:
		fold()
	else:
		if id=="势力": political = true
		expand(id)
	renew()

func renew() -> void:
	tools.queue_redraw()
	footer.queue_redraw()
	atlas._redraw()

func expand(id: String) -> void:
	mode = id
	nation = ""
	query.text = ""
	query.placeholder_text = "按国名筛选" if id=="势力" else ("筛选收藏的地标" if id=="地标" else "地名、势力、郡属或原名")
	drawer.show()
	Ink.show_in(drawer,Vector2(-90,0),.25)
	refresh()
	if id=="寻地": query.grab_focus()
	else: query.release_focus()
	renew()

func fold() -> void:
	mode = ""
	nation = ""
	query.release_focus()
	Ink.cancel(drawer)
	drawer.hide()
	renew()

func editing(e: InputEventKey) -> bool:
	if not e.pressed: return query.has_focus()
	if e.keycode==KEY_F and e.ctrl_pressed:
		expand("寻地")
	elif e.keycode==KEY_ESCAPE and drawer.visible:
		fold()
	elif e.keycode==KEY_ESCAPE and atlas.city_panel.visible:
		atlas.destination._fold()
	elif query.has_focus():
		if e.keycode in [KEY_DOWN,KEY_UP]:
			var step := 1 if e.keycode==KEY_DOWN else -1
			var dst := clampi(page*PAGE+_cursor+step,0,maxi(rows.size()-1,0))
			page = floori(float(dst)/PAGE)
			_display()
			_highlight(dst%PAGE)
		elif e.keycode==KEY_TAB: query.release_focus()
		else: return true
	elif e.keycode == KEY_HOME: _press("归位")
	elif e.keycode == KEY_DELETE and atlas.has_pin: atlas.marks.guide({})
	else: return false
	get_viewport().set_input_as_handled()
	return true

func _highlight(i: int) -> void:
	_cursor = i
	for btn in choices: btn.queue_redraw()

func _wheel(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		turn(1 if e.button_index==MOUSE_BUTTON_WHEEL_DOWN else -1)
		drawer.accept_event()

func turn(step: int) -> void:
	page = clampi(page+step,0,maxi(ceili(rows.size()/float(PAGE))-1,0))
	_display()

func refresh() -> void:
	if not drawer.visible: return
	rows.clear()
	page = 0
	var term := query.text.strip_edges()
	if mode=="地标":
		for m in atlas.marks.saved:
			if term=="" or m.name.contains(term): rows.append(m)
	elif mode=="势力":
		var war = atlas.war
		if war:
			var names: Array = war.states.keys()
			names.sort_custom(func(a,b):return war.states[a].seats.size()>war.states[b].seats.size())
			for fac: String in names:
				if term=="" or fac.contains(term): rows.append({"nation":fac})
	else:
		for hit in atlas.places.search(term,atlas.destination.origin,nation):
			rows.append(hit[2])
	_display()

func _display() -> void:
	prev.disabled = page==0
	next.disabled = (page+1)*PAGE>=rows.size()
	for i in PAGE:
		var n := page*PAGE+i
		choices[i].visible = n<rows.size()
		if n<rows.size():
			var row: Dictionary = rows[n]
			choices[i].tooltip_text = str(row.get("name",row.get("nation","")))
	_highlight(0)
	drawer.queue_redraw()

func choose(i: int) -> void:
	var n := page*PAGE+i
	if n<0 or n>=rows.size(): return
	var row: Dictionary = rows[n]
	if mode=="势力":
		nation = row.nation
		mode = "寻地"
		query.text = ""
		query.placeholder_text = "在"+nation+"属地中查找"
		refresh()
		query.release_focus()
		renew()
		return
	var mark := row if row.has("ll") else Marks.entry(Vector2(row.lon,row.lat),row.name,row.id)
	var place: Dictionary = atlas.places.by_id(mark.id)
	if place.is_empty(): atlas.destination.open_mark(mark)
	else: atlas.destination.open_settle(place)
	query.release_focus()
	atlas.fly(mark.ll,maxf(35.0,atlas.map_zoom) if atlas.map_zoom<65 else atlas.map_zoom)
	_highlight(i)
	renew()

func _head() -> void:
	var w := tools.size.x
	Field.fade(tools,Rect2(0,0,w,78),Color("101d1dff"),Color("102020ee"),true)
	Field.fade(tools,Rect2(0,78,w,38),Color("0e151685"),Color("0e151600"),true)
	Ink.rule(tools,Vector2(20,77),Vector2(w-20,77),.96,false)
	Field.seal(tools,Vector2(28,14),"山河",.98)
	Ink.text(tools,"天下舆图",Vector2(72,38),36,Ink.PAPER,"script")
	for id: String in tabs:
		var btn: Button = tabs[id]
		var lit := id==mode if mode!="" else id==("势力" if political else "山川")
		var tone := Ink.GOLD if lit else Ink.TEXT
		if btn.get_theme_color("font_color")!=tone: btn.add_theme_color_override("font_color",tone)
		if lit:
			var pt := Vector2(btn.position.x+btn.size.x*.5,76)
			Field.fade(tools,Rect2(pt.x-41,16,82,60),Color("cc974c00"),Color("c4904929"),true)
			tools.draw_line(pt-Vector2(39,0),pt+Vector2(39,0),Ink.GOLD,1.5)
			Ink.diamond(tools,pt,5,Ink.GOLD)

func _foot() -> void:
	var w := footer.size.x
	var a: Dictionary = atlas.marks.active
	Field.fade(footer,Rect2(0,-24,w,24),Color("0e151600"),Color("0e151672"),true)
	footer.draw_rect(Rect2(0,0,w,58),Color("0f1c1cf7"))
	Ink.rule(footer,Vector2(20,1),Vector2(w-20,1),.89,false)
	var km_px: float = 111.32*cos(deg_to_rad(atlas.map_center.y))*scale.x/atlas._map_scale().x
	var estimate := km_px*121
	var step := pow(10.0,floorf(log(estimate)/log(10.0)))
	var km := step*(5 if estimate>=5*step else 2 if estimate>=2*step else 1)
	var start := Vector2(30,41)
	var end := start+Vector2(km/km_px,0)
	footer.draw_line(start,end,Ink.GOLD,1.5)
	for v in [start,start.lerp(end,.5),end]:
		footer.draw_line(v,v-Vector2(0,6),Ink.GOLD,1.3)
	Ink.text(footer,"%d 公里" % roundi(km) if km>=1 else "%d 米" % roundi(km*1000),Vector2(30,20),15,Ink.GOLD)
	var text := "左键拖动　·　滚轮缩放　·　右键插旗　·　Ctrl + F 寻地"
	if not a.is_empty():
		text = "%s　 %s　 ·　回车出发　 ·　Delete 撤旗"%[a.name.left(10),Place.distance_text(atlas.destination.origin,a.ll)]
	Ink.text(footer,text,Vector2(153,29),17,Ink.PAPER if not a.is_empty() else Ink.TEXT,"body",HORIZONTAL_ALIGNMENT_CENTER,w-335)
	Ink.text(footer,"M  /  Tab   收起",Vector2(w-174,29),16,Ink.GOLD,"body",HORIZONTAL_ALIGNMENT_RIGHT,143)

func _draw_drawer() -> void:
	var h := drawer.size.y
	Field.fade(drawer,Rect2(0,0,346,h),Color("122121fd"),Color("11201ff3"))
	Field.fade(drawer,Rect2(346,0,24,h),Color("0b13135e"),Color("0b131300"))
	drawer.draw_line(Vector2(345,0),Vector2(345,h),Ink.BRASS)
	var title := "聚落索引" if mode=="寻地" else ("诸国兵力" if mode=="势力" else "我的地标")
	if nation!="": title = nation+" · 属地"
	Ink.text(drawer,title+"    "+str(rows.size()),Vector2(25,29),20,Ink.GOLD,"serif")
	var pages := maxi(1,ceili(rows.size()/float(PAGE)))
	Ink.text(drawer,"%d  /  %d"%[page+1,pages],Vector2(0,h-36),16,Ink.PAPER,"body",HORIZONTAL_ALIGNMENT_CENTER,346)
	if rows.is_empty():
		Ink.text(drawer,"选中地点后，可在地志中收藏" if mode=="地标" else "未找到匹配的地点或势力",Vector2(0,180),17,Ink.MUTED,"body",HORIZONTAL_ALIGNMENT_CENTER,346)

func _draw_row(i: int) -> void:
	var n := page*PAGE+i
	if n>=rows.size():return
	var row: Dictionary = rows[n]
	var c := choices[i]
	var h := c.size.y
	var title := str(row.get("name",""))
	var sub := ""
	var right := ""
	var tint := Ink.GOLD
	if row.has("nation"):
		title = row.nation
		var war = atlas.war
		var state: Dictionary = war.states[title]
		right = war.attitude(title)
		sub = "据点 %d　兵力 %d　士气 %d"%[state.seats.size(),state.army,state.morale]
		tint = atlas.colors.banner(title).lightened(.37)
	else:
		var ll: Vector2 = row.ll if row.has("ll") else Vector2(row.lon,row.lat)
		right = Place.distance_text(atlas.destination.origin,ll)
		var fac := str(row.get("faction","")) if row.get("faction")!=null else ""
		sub = Place.coordinates(ll) if row.has("ll") else "   ".join([fac,str(row.get("kind","")),str(row.get("region","")) if row.get("region") else ""])
		if not row.has("ll") and str(row.id).begins_with("pw_"):sub=sub.replace("县治","邑")
		if fac!="": tint = atlas.colors.banner(fac).lightened(.37)
	if _cursor==i:
		Field.fade(c,Rect2(0,0,314,h),Color("8d422dca"),Color("8d422d11"))
		c.draw_rect(Rect2(0,4,2,h-8),Ink.GOLD)
	c.draw_line(Vector2(10,h),Vector2(304,h),Ink.RULE)
	Ink.diamond(c,Vector2(18,h*.48),5,tint)
	Ink.text(c,title,Vector2(35,h*.32),20,Ink.PAPER,"serif",HORIZONTAL_ALIGNMENT_LEFT,164)
	Ink.text(c,right,Vector2(196,h*.34),15,Ink.GOLD,"body",HORIZONTAL_ALIGNMENT_RIGHT,105)
	Ink.text(c,sub,Vector2(35,h*.73),14,Ink.TEXT,"body",HORIZONTAL_ALIGNMENT_LEFT,265)
