extends Control
## 长按 F 右划的四类信息。查询实际角色、军队和已结识的人物，不生成第二份状态。
const Palace := preload("res://scripts/core/palace_ui.gd")
const WagonSheet := preload("res://scripts/core/wagon_sheet.gd")
const ArmySheet := preload("res://scripts/core/army_sheet.gd")
const Preview := preload("res://scripts/core/attire_preview.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Location := preload("res://scripts/world/world_location.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const TG := preload("res://scripts/world/terrain_gen.gd")
const TABS := {"char":"角色", "troops":"部队", "people":"故交", "route":"行程"}
const SIZE := Vector2(1000, 584)
const INK := Palace.PAPER
const GOLD := Palace.GOLD
const MUTED := Palace.MUTED
const RULE := Color("705737")
const DARK := Color("171917fb")
signal dismissed
signal changed(page: String)
var page := "char"
var army := ArmySheet.new()
var cargo := WagonSheet.new()
var _division_panel: Control
var _manage: Button
var _division_group := 1
var _division_name: LineEdit
var _wagon: Panel
var _pace: Button
var _wagon_count: Label
var _wagon_state: Label
var _wagon_where: Label
var _army_details: Control
var _title: Label
var status := Label.new()
var _world: Node
var _game: Campaign
var _panel: Panel
var _tabs := {}
var _panes := {}
var _preview: Preview
var _labels := {}
var _health: ColorRect
var _contacts: ScrollContainer
var _contact_revision := -1
var _contact_day := -1
var _rows: VBoxContainer
var _subtitle: Label
var _hint: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color("0c1114af")
	_panel = Panel.new()
	add_child(_panel)
	_panel.size = SIZE
	var border := _box(DARK,Color("ae8b58"))
	border.shadow_size = 18
	border.shadow_color = Color("0b09079e")
	_panel.add_theme_stylebox_override("panel",border)
	_panel.draw.connect(_frame)
	_title = _text(_panel,"信 息",36,20,172,50,28,GOLD)
	_subtitle = _text(_panel,"",208,20,621,50,17,MUTED,HORIZONTAL_ALIGNMENT_RIGHT)
	var close := _button("Back","返回  Esc",855,26,110,39)
	close.pressed.connect(dismissed.emit)
	for i in TABS.size():
		var id: String = TABS.keys()[i]
		var tab := _button("Info_" + id, TABS[id],34+i*235,87,227,42)
		tab.pressed.connect(select.bind(id))
		_tabs[id] = tab
		var content := Control.new()
		_panel.add_child(content)
		content.position = Vector2(34,148)
		content.size = Vector2(932,376)
		_panes[id] = content
	var roster: Control = _panes.troops
	_army_details = Control.new()
	roster.add_child(_army_details)
	_army_details.size = roster.size
	_army_details.add_child(army)
	army.position = Vector2(124,0)
	army.size = Vector2(684,332)
	_army_details.add_child(status)
	status.position = Vector2(6,335)
	status.size = Vector2(920,32)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status.add_theme_font_override("font",Palace.font())
	status.add_theme_font_size_override("font_size",16)
	status.add_theme_color_override("font_color",GOLD)
	_wagon = Panel.new()
	_wagon.name = "TrainStatus"
	_wagon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wagon.position = Vector2(704,0)
	_wagon.size = Vector2(224,326)
	_wagon.add_theme_stylebox_override("panel",_box(Color("292820"),RULE))
	_army_details.add_child(_wagon)
	_wagon.draw.connect(_draw_wagon)
	_wagon_count = _text(_wagon,"",6,122,212,40,21,GOLD,HORIZONTAL_ALIGNMENT_CENTER)
	_wagon_state = _text(_wagon,"",2,173,220,31,17,INK,HORIZONTAL_ALIGNMENT_CENTER)
	_wagon_where = _text(_wagon,"",2,208,220,31,15,MUTED,HORIZONTAL_ALIGNMENT_CENTER)
	_text(_wagon,"靠近车身按 F 装卸",3,264,218,40,16,MUTED,HORIZONTAL_ALIGNMENT_CENTER)
	_pace = _button("MarchPace","",716,334,208,34)
	_pace.reparent(_army_details,false)
	_pace.pressed.connect(_pace_change)
	_panel.add_child(cargo)
	cargo.position = Vector2(34,107)
	cargo.back.connect(dismissed.emit)
	cargo.transfer.connect(_move_cargo)
	_make_character()
	_make_people()
	_make_route()
	_hint = _text(_panel,"",36,532,784,38,15,MUTED)
	_manage = _button("ManageGroups","管理编组",817,535,148,34)
	_manage.pressed.connect(_toggle_divisions)
	_division_panel = Control.new()
	roster.add_child(_division_panel)
	_division_panel.size = roster.size
	_division_panel.hide()
	resized.connect(_fit)
	_fit()
	hide()


func _toggle_divisions() -> void:
	if _division_panel.visible:
		select("troops")
		return
	_army_details.hide()
	_division_panel.show()
	_manage.text = "返回名册"
	_edit_group(1)


func editing_name() -> bool:
	return visible and is_instance_valid(_division_name) and _division_name.is_visible_in_tree() and _division_name.has_focus()


func _edit_group(number:int, scroll_y:=0) -> void:
	_division_group = number
	var panel := _division_panel
	for c in panel.get_children():
		panel.remove_child(c)
		c.queue_free()
	var groups := _game.armies
	var totals := groups.division_counts()
	_hint.text = "选中左侧编组，再点击右侧兵种分配。修改按兵种保存，数字键仅用于野外指挥。"
	for i in 9:
		var n := i+1
		var b := _button("Group"+str(n),"%d　%s　·　%d 人" % [n,groups.division_name(n),totals.get(n,0)],0,i*40,269,36)
		b.reparent(panel,false)
		b.pressed.connect(_edit_group.bind(n,0))
		if number == n:
			b.add_theme_stylebox_override("normal",_box(Color("793923"),GOLD))
	_text(panel,"编组名称",303,0,99,42,18,GOLD)
	_division_name = LineEdit.new()
	_division_name.name = "DivisionName"
	panel.add_child(_division_name)
	_division_name.position = Vector2(408,1)
	_division_name.size = Vector2(315,40)
	_division_name.max_length = 8
	_division_name.text = groups.division_name(number)
	_division_name.text_submitted.connect(func(_s): _save_name())
	var save := _button("SaveName","保存名称",739,1,184,40)
	save.reparent(panel,false)
	save.pressed.connect(_save_name)
	_rect(panel,Vector2(300,58),Vector2(624,1),RULE)
	var sc := ScrollContainer.new()
	panel.add_child(sc)
	sc.position = Vector2(301,73)
	sc.size = Vector2(627,294)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := Control.new()
	sc.add_child(box)
	var units: Array = groups.roster().units
	box.custom_minimum_size = Vector2(602,maxi(200,units.size()*52))
	if units.is_empty():
		_text(box,"还没有可编组的士兵",0,66,603,46,19,MUTED,HORIZONTAL_ALIGNMENT_CENTER)
	for i in units.size():
		var unit: Dictionary = units[i]
		var g := groups.division(unit.id)
		_text(box,unit.label,0,52*i,190,46,17,INK)
		_text(box,"%d 人" % unit.count,194,52*i,84,46,16,GOLD)
		_text(box,"%d　%s" % [g, groups.division_name(g)],280,52*i,182,46,16,MUTED)
		var b := _button("Assign_"+unit.id,"已在本组" if g==number else "编入本组",464,52*i+3,134,40)
		b.reparent(box,false)
		b.disabled = g==number or groups.available(unit.id)<=0
		b.pressed.connect(_assign_unit.bind(unit.id,sc))
	sc.set_deferred("scroll_vertical",scroll_y)


func _assign_unit(id:String,sc:ScrollContainer) -> void:
	if _game.armies.assign_division(id,_division_group):
		_world._save_game()
		_edit_group(_division_group,sc.scroll_vertical)


func _save_name() -> void:
	if _game.armies.rename_division(_division_group,_division_name.text):
		_world._save_game()
		_edit_group(_division_group)
	else:
		_hint.text = "请输入一至八个字的编组名"


func _draw_wagon() -> void:
	var c := _wagon
	c.draw_line(Vector2(20,251),Vector2(204,251),RULE)
	c.draw_line(Vector2(22,107),Vector2(198,107),RULE)
	for x in [75.0,143.0]:
		var hub := Vector2(x,90)
		c.draw_circle(hub,18,Color("261e16"))
		c.draw_arc(hub,17,0,TAU,40,GOLD,2,true)
		for j in 8:
			c.draw_line(hub,hub+Vector2.from_angle(PI*j/4.0)*16.0,Color("c7975a"),1.5,true)
		c.draw_circle(hub,4,GOLD)
	c.draw_line(Vector2(50,75),Vector2(168,75),GOLD,3.0,true)
	c.draw_line(Vector2(166,75),Vector2(194,62),GOLD,2,true)
	c.draw_rect(Rect2(55,50,107,21),Color("814431"))
	c.draw_rect(Rect2(55,50,107,21),GOLD,false,1.5)
	for x in [64,87,110,133,154]:
		c.draw_line(Vector2(x,47),Vector2(x,74),GOLD,1.7,true)
	for i in 3:
		c.draw_rect(Rect2(64+31*i,30+4*(i%2),27,19-4*(i%2)),Color("ab8150"))
		c.draw_line(Vector2(77+31*i,31+4*(i%2)),Vector2(77+31*i,48),Color("523122"),2.0)


func _pace_change() -> void:
	if not visible or page != "troops" or _game.carts > 0 or _game.armies.has_companions():
		return
	var reply := _game.execute("","pace")
	if reply.ok:
		_world._save_game()
		_world._refresh_army_sheet(true)
		_refresh_wagon()
	_hint.text = reply.message


func _refresh_wagon() -> void:
	_wagon.visible = _game.carts > 0
	_pace.visible = not _wagon.visible and not _game.armies.has_companions()
	status.size.x = 692 if _pace.visible else 920
	_pace.text = "独行改用常速" if _game.fast else "独行改用快马"
	army.position.x = 0 if _wagon.visible else 124
	if _wagon.visible:
		_wagon_count.text = "马车　%d 辆" % _game.carts
		var waiting: bool = _world.field_column != null and _world.field_column.waiting
		_wagon_state.text = "城外候命" if waiting else "随队行军"
		_wagon_where.text = _world.field_column.bearing() if _world.field_column != null else ""


## 只复用信息页的底框。货单不注册为标签页，必须已持有当下的实体交互目标。
func display_cart(world: Node, number: int) -> bool:
	if world.sheet_open or world.field_column == null or number <= 0 or world.field_column.target() != number:
		return false
	if not cargo.inspect(world.campaign,number):
		return false
	_world = world
	_game = world.campaign
	page = "cargo"
	_manage.hide()
	_division_panel.hide()
	for key in TABS:
		_tabs[key].hide()
		_panes[key].hide()
	army.hide()
	_title.text = "随 军 辎 重"
	_subtitle.text = _world._clock_text()
	_hint.add_theme_color_override("font_color",MUTED)
	_hint.text = "只能装卸未穿戴的物品。换车时请靠近另一辆马车，按 F 或 Esc 关闭当前货单。"
	show()
	_fit()
	Palace.show_in(_panel,Vector2(0,22))
	return true


func _move_cargo(number: int, id: String, put: bool) -> void:
	if not visible or not cargo.visible or page != "cargo" or number != cargo.number:
		return
	if not _world.field_column.can_use(number):
		dismissed.emit()
		return
	var reply := _game.transfer_cargo(number,id,put)
	if reply.ok:
		_world._save_game()
		cargo.refresh()
	_hint.text = reply.message
	_hint.add_theme_color_override("font_color",Color("b7ce98") if reply.ok else Color("f3a17f"))


func _fit() -> void:
	Palace.cancel(_panel)
	var k := minf(1.25,minf(size.x/(SIZE.x+42),size.y/(SIZE.y+48)))
	_panel.scale = Vector2.ONE*k
	_panel.position = ((size - SIZE*k)*0.5).round()


func _frame() -> void:
	_panel.draw_rect(Rect2(7,7,986,570),Color("735936"),false)
	for x in [15,985]:
		for y in [15,569]:
			var p := Vector2(x,y)
			_panel.draw_line(p,p+Vector2(25 if x<30 else -25,0),GOLD)
			_panel.draw_line(p,p+Vector2(0,25 if y<30 else -25),GOLD)
	Palace.rule(_panel, Vector2(34,527),Vector2(966,527))
	Palace.rule(_panel, Vector2(34,76),Vector2(966,76))


static func _box(fill:Color, border:Color) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = fill
	b.border_color = border
	b.set_border_width_all(1)
	b.set_corner_radius_all(2)
	return b


func _button(id:String,caption:String,x:int,y:int,w:int,h:int) -> Button:
	var b := Button.new()
	b.name = id
	b.text = caption
	b.position = Vector2(x,y)
	b.size = Vector2(w,h)
	b.add_theme_stylebox_override("normal",_box(Color("292820"),RULE))
	b.add_theme_stylebox_override("hover",_box(Color("57412b"),GOLD))
	b.add_theme_stylebox_override("pressed",_box(Color("713b27"),GOLD))
	b.add_theme_color_override("font_color",INK)
	var tab := id.begins_with("Info_")
	b.add_theme_font_override("font",Palace.font("script" if tab else "body"))
	b.add_theme_font_size_override("font_size",21 if tab else 17)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_panel.add_child(b)
	return b


func _text(parent:Control,caption:String,x:float,y:float,w:float,h:float,px:int=17,color:Color=INK,align:=HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var label := Label.new()
	label.text = caption
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.horizontal_alignment = align
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font",Palace.font("script" if px >= 22 else "body"))
	label.add_theme_font_size_override("font_size",px)
	label.add_theme_color_override("font_color",color)
	parent.add_child(label)
	label.position = Vector2(x,y)
	label.size = Vector2(w,h)
	return label


func _rect(parent:Control, pos:Vector2, extent:Vector2, color:Color) -> ColorRect:
	var bar := ColorRect.new()
	parent.add_child(bar)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.position = pos
	bar.size = extent
	bar.color = color
	return bar


func _make_character() -> void:
	var c: Control = _panes.char
	_rect(c,Vector2(286,2),Vector2(1,352),RULE)
	_labels.origin = _text(c,"",314,4,584,50,25,GOLD)
	_text(c,"生命",315,61,70,30,17,MUTED)
	_labels.hp = _text(c,"",681,61,225,30,17,INK,HORIZONTAL_ALIGNMENT_RIGHT)
	_rect(c,Vector2(316,98),Vector2(588,5),Color("52362b"))
	_health = _rect(c,Vector2(316,98),Vector2(588,5),Color("b96647"))
	var fields := [["state","状态"],["money","盘缠"],["weight","负重"],["defense","护甲减伤"],["step","步速"],["strength","力量"]]
	for i in fields.size():
		var x := 316 + (i%2)*306
		var y := 126 + floori(i/2.0)*55
		_text(c,fields[i][1],x,y,106,36,16,MUTED)
		_labels[fields[i][0]] = _text(c,"",x+104,y,166,36,18)
	_rect(c,Vector2(316,292),Vector2(588,1),RULE)
	_labels.kit = _text(c,"",316,306,587,44,17,INK)
	_text(c,"拖动查看行装",0,337,266,28,14,MUTED,HORIZONTAL_ALIGNMENT_CENTER)


func _make_people() -> void:
	var c: Control = _panes.people
	for col in [["姓名",12,144],["身份",160,92],["年龄",258,84],["近况",343,126],["相识",475,132],["最近消息",616,288]]:
		_text(c,col[0],col[1],0,col[2],42,16,GOLD)
	_rect(c,Vector2(0,43),Vector2(929,1),RULE)
	_contacts = ScrollContainer.new()
	c.add_child(_contacts)
	_contacts.position = Vector2(0,48)
	_contacts.size = Vector2(932,309)
	_contacts.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_rows = VBoxContainer.new()
	_contacts.add_child(_rows)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_labels.empty = _text(c,"还未结识故交。可到城中客舍与来客交谈。",0,133,930,76,19,MUTED,HORIZONTAL_ALIGNMENT_CENTER)


func _make_route() -> void:
	var c: Control = _panes.route
	for i in 2:
		var x := 12+i*482
		_text(c,["所处之地","行军与驿信"][i],x,0,418,46,22,GOLD)
		_rect(c,Vector2(x,54),Vector2(416,1),RULE)
	_rect(c,Vector2(462,4),Vector2(1,341),RULE)
	var entries := [["place","所在"],["region","政权"],["land","地貌"],["height","海拔"],["coords","经纬"],["march","行军"],["daily","日行"],["sent","已送"],["job","在途"],["eta","预计"]]
	for i in entries.size():
		var x := 12+floori(i/5.0)*482
		var y := 72+(i%5)*56
		_text(c,entries[i][1],x,y,80,42,16,MUTED)
		_labels[entries[i][0]] = _text(c,"",x+81,y,348,42,17)


func display(world:Node, which:String) -> void:
	_world = world
	_game = world.campaign
	show()
	_fit()
	select(which)
	Palace.show_in(_panel,Vector2(36,0),.21)


func select(which:String) -> void:
	cargo.hide()
	_title.text = "信 息"
	_army_details.show()
	_hint.add_theme_color_override("font_color",MUTED)
	var previous := page
	page = which if which in TABS else "char"
	for key: String in TABS:
		_tabs[key].show()
		_panes[key].visible = page == key
		_tabs[key].add_theme_stylebox_override("normal",_box(Color("7e3d2b") if page == key else Color("292820"),GOLD if page == key else RULE))
		_tabs[key].add_theme_color_override("font_color",INK if page == key else MUTED)
	_division_panel.hide()
	_manage.visible = page == "troops"
	_manage.text = "管理编组"
	army.visible = page == "troops"
	status.visible = army.visible
	if page == "char":
		if not is_instance_valid(_preview):
			_preview = Preview.new()
			_panes.char.add_child(_preview)
			_preview.size = Vector2(260,337)
		var gear := _game.gear
		_preview.fit(gear.bag.equipped_by("player"),gear.primary() if gear.drawn != "empty" else "",
				gear.shield_id() if gear.shield_ready() else "",gear.quiver)
	_hint.text = "←  → 切换信息　　　P 部队　　　B 军务　　　I 行囊　　　C 技能　　　F 或 Esc 关闭"
	refresh()
	if previous != page and previous in TABS:
		var direction := 1 if TABS.keys().find(page) > TABS.keys().find(previous) else -1
		Palace.show_in(_panes[page], Vector2(14 * direction, 0), .14)
	changed.emit(page)


func cycle(dir:int) -> void:
	select(TABS.keys()[posmod(TABS.keys().find(page)+dir,TABS.size())])


func refresh() -> void:
	if not visible or _world == null:
		return
	_subtitle.text = _world._clock_text()
	match page:
		"char": _character()
		"troops": _refresh_wagon()
		"cargo":
			if not _world.field_column.can_use(cargo.number):
				dismissed.emit()
			else:
				cargo.refresh()
		"people": _people()
		"route": _route()


func _character() -> void:
	var hero: CharacterBody3D = _world.player
	var gear := _game.gear
	var root_name: String = _game.growth.roots().name if _game.growth.root != "" else "未定根骨"
	_labels.origin.text = "%s　·　%s" % [_game.rules.origin_name(),root_name]
	_labels.hp.text = "%.1f / %.0f" % [hero.health,hero.max_health]
	_health.size.x = 588.0 * clampf(hero.health/maxf(1.0,hero.max_health),0,1)
	_labels.state.text = "骑乘" if hero.riding else "步行"
	_labels.money.text = "%d 钱" % _game.money.gold
	_labels.weight.text = "%.1f / %d" % [gear.weight(),_game.personal_capacity()]
	_labels.defense.text = "%.1f%%" % ((1.0-gear.incoming())*100.0)
	_labels.step.text = "%d%%" % roundi(gear.movement()*100)
	_labels.strength.text = str(gear.hero.strength)
	var title := "空手"
	if gear.drawn != "empty":
		title = gear.table.get_item(gear.primary()).name
	if gear.shield_ready():
		title = (title + "　·　" if gear.drawn != "empty" else "右手空　·　") + str(gear.table.get_item(gear.shield_id()).name)
	_labels.kit.text = "当前手持　　　" + title


func _people() -> void:
	var today := floori(float(_world.clock_min)/Clock.DAY)
	if _contact_revision == _game.armies.revision and _contact_day == today:
		return
	_contact_revision = _game.armies.revision
	_contact_day = today
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	var people := _game.armies.acquaintances()
	_labels.empty.visible = people.is_empty()
	for i in people.size():
		var p: Dictionary = people[i]
		var row := ColorRect.new()
		_rows.add_child(row)
		row.custom_minimum_size = Vector2(0,45)
		row.color = Color("ffffff09") if i % 2 == 0 else Color.TRANSPARENT
		var last: Dictionary = p.last
		var news: String = {"death":"故去","well":"病愈","ill":"染病","event":"有新消息"}.get(last.get("kind",""),"暂无新消息")
		if last.get("detail","") != "":
			news = last.detail
		var state := "故去" if not p.alive else "患病" if p.ill else "同行" if p.army=="player" else "别处"
		var days := maxi(0,today-floori(p.met/Clock.DAY))
		_text(row,p.name,12,0,139,45,17,INK)
		_text(row,"将领" if p.role=="general" else "英雄",160,0,92,45)
		_text(row,"%d 岁" % p.age,258,0,82,45)
		_text(row,state,343,0,125,45,17,Color("efa990") if state in ["患病","故去"] else Color("c3d49e"))
		_text(row,"今日" if days==0 else "%d 日前" % days,475,0,132,45)
		var label := _text(row,news,616,0,278,45,16,MUTED)
		label.mouse_filter = Control.MOUSE_FILTER_PASS
		label.tooltip_text = news


func _route() -> void:
	var ll: Vector2 = _world._player_lonlat()
	var h := TG.macro_height(ll.x,ll.y)
	var lf := TG.landform_kind(ll.x,ll.y,h)
	var riding: bool = _world.player.riding
	var speed := _game.speed(riding)
	var town: Dictionary = _world.journey.town() if _world.journey != null else {}
	_labels.place.text = town.get("name","野外")
	_labels.region.text = _world.world_time.country if _world.world_time.country != "" else "尚未确认"
	_labels.land.text = "%s · %s" % [TG.biome_name(TG.biome_at(ll.x,ll.y,h)),TG.LF_NAMES[clampi(lf,0,TG.LF_COUNT-1)]]
	_labels.height.text = "%d 米" % roundi(h)
	_labels.coords.text = "%s %.3f°　%s %.3f°" % ["东经" if ll.x>=0 else "西经",absf(ll.x),"北纬" if ll.y>=0 else "南纬",absf(ll.y)]
	_labels.march.text = _game.march.label_of(_game.tier(riding))
	_labels.daily.text = "%.1f 公里" % speed if speed>0.0 else "超载"
	_labels.sent.text = "%d 封驿信" % _game.deliveries
	_labels.job.text = "暂无待送驿信"
	_labels.eta.text = "—"
	if _game.job.is_empty():
		return
	var dest := _game.region.place(_game.job.to)
	if dest.is_empty():
		return
	var km := Location.distance_km(ll, Vector2(dest.lon,dest.lat))
	_labels.job.text = "送至%s　·　酬金 %d 钱" % [dest.name,_game.job.pay]
	_labels.eta.text = "已抵达，按 J 交信" if town.get("id","")==dest.id else ("%.1f 公里　约 %.1f 日" % [km,maxf(0.5,km/speed)] if speed>0.0 else "减轻负重后可启程")

