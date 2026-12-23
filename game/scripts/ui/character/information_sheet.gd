extends Control

const Keys := preload("res://scripts/input/bindings.gd")
## 长按 Tab 右划。角色、部队、城镇和世界军情都查询正在运行的世界。
const Palace := preload("res://scripts/ui/common/palace_ui.gd")
const UI := preload("res://scripts/ui/common/journey_ui.gd")
const MID := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
const WagonSheet := preload("res://scripts/ui/army/wagon_sheet.gd")
const ArmySheet := preload("res://scripts/ui/army/army_sheet.gd")
const Party := preload("res://scripts/ui/character/information_party.gd")
const Preview := preload("res://scripts/ui/character/attire_preview.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Location := preload("res://scripts/world/world_location.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const WorldInfo := preload("res://scripts/ui/character/information_world.gd")
const Atlas := preload("res://scripts/ui/character/information_atlas.gd")
const TABS := {"forces":"军队", "identity":"身份", "nations":"国家", "diplomacy":"外交", "tree":"兵种", "lore":"背景"}
const CHILD := {"troops":"forces","field":"forces","affairs":"forces","char":"identity","people":"identity","town":"nations",
	"states":"nations","reports":"diplomacy","route":"lore"}
var atlas := Atlas.new()
var duties := preload("res://scripts/ui/character/information_duties.gd").new()
var directory := WorldInfo.new()
var captives := preload("res://scripts/ui/character/information_captives.gd").new()
const SIZE := Vector2(1000, 584)
const INK := Palace.PAPER
const GOLD := Palace.GOLD
const MUTED := Palace.MUTED
const RULE := Color("705737")
const DARK := Color("171917fb")
signal dismissed
signal changed(page: String)
var page := "forces"
var army := ArmySheet.new()
var cargo := WagonSheet.new()
var _division_panel: Control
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
var _back: Button
var _shade: ColorRect
var _veil := UI.veil(true)
var _wide := UI.SIZE.x
var _record: Control
var _turn: Label
var _contact_card: Control
var _known := {}
var _selected_id := ""
var _dial: Control
var _heading := 0.0
var _destination := false
var _outfit_key := []
var _party: Party
var _subtabs := {}
var _folds := {}
var _team_aside: Control
var _division_list: Control
var _strip: Control
var _sub_caption: Label


func _ready() -> void:
	visibility_changed.connect(func():
		if not visible:
			if page=="cargo":
				cargo.motion.reset()
			atlas.close())
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_shade = ColorRect.new()
	add_child(_shade)
	Palace.fill(_shade)
	_shade.color = Color("0c1114af")
	_panel = Panel.new()
	add_child(_panel)
	_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_panel.draw.connect(_frame)
	UI.bands(_panel,true)
	_strip = Control.new()
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_strip)
	_sub_caption = _text(_strip,"",23,23,226,54,27,INK)
	_sub_caption.add_theme_font_override("font",Palace.font("serif"))
	UI.edge(_strip,Vector2(22,92),Vector2(322,92))
	UI.edge(_strip,Vector2(366,92),Vector2(505,92))
	_title = _text(_panel,"信 息",0,24,160,58,38,GOLD,RIGHT)
	_title.add_theme_font_override("font",Palace.font("title"))
	_subtitle = _text(_panel,"",0,665,431,36,17,INK,RIGHT)
	_back = _button("Back","返回  Esc",36,32,106,41)
	UI.open_button(_back,false,19)
	_back.pressed.connect(request_back)
	for i in TABS.size():
		var id: String = TABS.keys()[i]
		var tab := _button("Info_" + id,"",0,106+i*88,158,82)
		tab.accessibility_name = TABS[id]
		UI.open_button(tab)
		tab.draw.connect(_draw_tab.bind(tab,id))
		tab.pressed.connect(select.bind(id))
		tab.gui_input.connect(_tab_wheel)
		_tabs[id] = tab
	for id: String in TABS.keys() + CHILD.keys():
		var content := Control.new()
		_panel.add_child(content)
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.size = Vector2(684,720)
		var fold := Control.new()
		fold.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_strip.add_child(fold)
		fold.size = Vector2(344,720)
		_folds[id] = fold
		_panes[id] = content
	var roster: Control = _panes.troops
	var choices: Control = _folds.troops
	for i in 4:
		var key: String = ["roster","skills","groups","captives"][i]
		var b := _button(["TeamRoster","TeamSkills","ManageGroups","TeamCaptives"][i],["随行名册","队伍技能","管理编组","俘虏"][i],14,97+34*i,316,33)
		b.reparent(choices,false)
		UI.open_button(b,false,21)
		b.draw.connect(_draw_choice.bind(b))
		b.pressed.connect(_team.bind(key))
		_subtabs[key] = b
	UI.edge(choices,Vector2(21,236),Vector2(321,236))
	_labels.roster_title = _text(roster,"随行名册",0,110,327,61,34,GOLD)
	_labels.roster_info = _text(roster,"",331,115,353,51,17,INK,RIGHT)
	_army_details = Control.new()
	roster.add_child(_army_details)
	Palace.at(_army_details,0,188,684,396)
	_army_details.add_child(army)
	army.size = Vector2(684,332)
	_army_details.add_child(status)
	status.clip_text = true
	Palace.at(status,0,355,684,35)
	status.horizontal_alignment = MID
	status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status.add_theme_font_override("font",Palace.font())
	status.add_theme_font_size_override("font_size",16)
	status.add_theme_color_override("font_color",GOLD)
	_team_aside = Control.new()
	choices.add_child(_team_aside)
	Palace.at(_team_aside,0,250,344,424)
	_labels.recovery = _text(_team_aside,"",13,0,318,41,17,INK,MID)
	_labels.morale = _text(_team_aside,"",12,48,320,36,16,MUTED,MID)
	_wagon = Panel.new()
	_wagon.name = "TrainStatus"
	_wagon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wagon.position = Vector2(60,87)
	_wagon.size = Vector2(224,326)
	_wagon.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
	_team_aside.add_child(_wagon)
	_wagon.draw.connect(_draw_wagon)
	_wagon_count = _text(_wagon,"",6,122,212,40,21,GOLD,MID)
	_wagon_state = _text(_wagon,"",2,173,220,31,17,INK,MID)
	_wagon_where = _text(_wagon,"",-42,208,308,31,15,MUTED,MID)
	_text(_wagon,"靠近车身按 %s 装卸"%Keys.caption("interact"),3,264,218,40,16,MUTED,MID)
	_pace = _button("MarchPace","",38,127,268,45)
	_pace.reparent(_team_aside,false)
	UI.open_button(_pace,true,19)
	UI.mark(_pace,true)
	UI.accent(_pace)
	_pace.pressed.connect(_pace_change)
	_panel.add_child(cargo)
	cargo.position = Vector2(46,83)
	cargo.back.connect(dismissed.emit)
	cargo.transfer.connect(_move_cargo)
	_make_character()
	_make_people()
	_make_route()
	_hint = _text(_panel,"",34,665,685,36,15,MUTED)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_division_panel = Control.new()
	roster.add_child(_division_panel)
	Palace.at(_division_panel,0,182,684,414)
	_division_list = Control.new()
	choices.add_child(_division_list)
	Palace.at(_division_list,15,252,314,400)
	_division_list.hide()
	_division_panel.hide()
	_party = Party.new()
	_party.build(roster,choices)
	captives.build(self,roster,choices)
	directory.build(self)
	duties.build(self)
	_party.rest_requested.connect(_party_rest)
	resized.connect(_fit)
	_fit()
	hide()


func _draw_choice(b:Button) -> void:
	var chosen: bool = b.get_meta("chosen",false)
	if chosen or b.is_hovered():
		Palace.wash(b,Rect2(Vector2.ZERO,b.size),Color("b48c4a40") if chosen else Color("a5835626"),.5)
	if chosen:
		Palace.diamond(b,Vector2(26,b.size.y*.5),3.6,GOLD)
		Palace.diamond(b,Vector2(b.size.x-26,b.size.y*.5),3.6,GOLD)


func _team(key:String) -> void:
	if page!="troops":
		return
	if key=="groups" and _division_panel.visible:
		return
	var roster := key=="roster"
	var groups := key=="groups"
	var skills := key=="skills"
	_team_aside.visible = roster
	_army_details.visible = roster
	_division_panel.visible = groups
	_division_list.visible = groups
	_labels.roster_title.visible = not skills
	_labels.roster_info.visible = not skills
	_labels.roster_title.text = "部队编组" if groups else "随行名册"
	_party.set_open(skills)
	captives.set_open(key=="captives")
	for id in _subtabs:
		UI.mark(_subtabs[id],key==id)
	if key=="captives":
		_labels.roster_title.text = "俘虏与失陷"
	elif groups:
		_edit_group(_division_group)
		Palace.show_in(_division_panel,Vector2(10,0),.15)
	elif skills:
		_party.refresh(_game,_world.player)
		_hint.text = "选择技能查看等级、来源与效果"
		Palace.show_in(_party.panel,Vector2(10,0),.15)
	else:
		_hint.text = "方向键切换　　%s 或 %s 关闭"%[Keys.caption("troops"),Keys.caption("wheel")]
		_refresh_wagon()


func _party_rest(activity:String) -> void:
	if page!="troops" or not _party.panel.is_visible_in_tree() or not _world.sheet_open:
		return
	if _party._go.disabled or not _party._go.is_visible_in_tree() or activity.is_empty():
		return
	if _world._enemies_near():
		_party.labels.condition.text = "附近有敌人，无法等待"
		return
	# 只预选等待项目。沿用主世界的战斗、受伤、粮食检查，确认前不推进时间。
	dismissed.emit()
	_world._open_wait()
	var wait: Control = _world.wait_menu
	if not wait.visible:
		return
	var choices := wait.find_child("Activity",true,false) as OptionButton
	if choices!=null:
		for i in choices.item_count:
			if choices.get_item_text(i).begins_with(activity) and not choices.is_item_disabled(i):
				choices.select(i)
				break


func editing_name() -> bool:
	return visible and is_instance_valid(_division_name) and _division_name.is_visible_in_tree() and _division_name.has_focus()


func _edit_group(number:int, scroll_y:=0) -> void:
	_division_group = number
	var panel := _division_panel
	for c in panel.get_children()+_division_list.get_children():
		c.get_parent().remove_child(c)
		c.queue_free()
	var groups := _game.armies
	var totals := groups.division_counts()
	_hint.text = "右侧选择编组，左侧分配兵种"
	for i in 9:
		var n := i+1
		var b := _button("Group"+str(n),"%d　%s　·　%d 人" % [n,groups.division_name(n),totals.get(n,0)],0,i*44,314,40)
		b.reparent(_division_list,false)
		UI.open_button(b,false,19)
		UI.mark(b,n==number)
		b.draw.connect(_draw_choice.bind(b))
		b.tooltip_text = b.text if b.get_theme_font("font").get_string_size(b.text,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x>265 else ""
		b.pressed.connect(_edit_group.bind(n,0))
	_text(panel,"编组名称",0,0,104,42,18,GOLD)
	_division_name = LineEdit.new()
	_division_name.name = "DivisionName"
	panel.add_child(_division_name)
	_division_name.position = Vector2(109,1)
	_division_name.size = Vector2(372,40)
	_division_name.add_theme_font_override("font",Palace.font())
	_division_name.add_theme_font_size_override("font_size",17)
	_division_name.add_theme_color_override("font_color",INK)
	_division_name.add_theme_color_override("caret_color",GOLD)
	_division_name.add_theme_stylebox_override("normal",_box(Color("16171580"),Palace.RULE))
	_division_name.add_theme_stylebox_override("focus",_box(Color("211c1760"),GOLD))
	_division_name.max_length = 8
	_division_name.text = groups.division_name(number)
	_division_name.text_submitted.connect(func(_s): _save_name())
	var save := _button("SaveName","保存名称",500,1,184,40)
	save.reparent(panel,false)
	save.pressed.connect(_save_name)
	_rect(panel,Vector2(0,58),Vector2(684,1),RULE)
	var sc := ScrollContainer.new()
	panel.add_child(sc)
	sc.position = Vector2(0,73)
	sc.size = Vector2(684,362)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := Control.new()
	sc.add_child(box)
	var units: Array = groups.roster().units
	box.custom_minimum_size = Vector2(655,maxi(200,units.size()*52))
	if units.is_empty():
		_text(box,"还没有可编组的士兵",0,66,603,46,19,MUTED,HORIZONTAL_ALIGNMENT_CENTER)
	for i in units.size():
		var unit: Dictionary = units[i]
		var g := groups.division(unit.id)
		_text(box,unit.label,0,52*i,190,46,17,INK)
		_text(box,"%d 人" % unit.count,194,52*i,84,46,16,GOLD)
		_text(box,"%d　%s" % [g, groups.division_name(g)],280,52*i,182,46,16,MUTED)
		var b := _button("Assign_"+unit.id,"已在本组" if g==number else "编入本组",509,52*i+3,146,40)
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
	_labels.roster_info.text = _game.march.label_of(_game.tier(_world.player.riding))
	_wagon.visible = _game.carts > 0
	_pace.visible = not _wagon.visible and not _game.armies.has_companions()
	var wounded := _game.armies.wounded()
	var eta := _game.armies.recovery_eta()
	var leaving: int = _world.recruit_street.runners.size() if _world.recruit_street != null else 0
	if wounded > 0 or leaving > 0:
		_labels.roster_info.text += "　·　可战 %d 人" % maxi(0,_game.armies.soldier_count()-wounded-leaving)
	if leaving > 0:
		_labels.recovery.text = "出城中 %d　·　养伤 %d　·　到场后参战" % [leaving,wounded]
	elif wounded > 0:
		_labels.recovery.text = "伤兵 %d　·　最早 %d 时 %02d 分归队" % [wounded,eta/60,eta%60]
	else:
		_labels.recovery.text = "脱战恢复　%.1f 生命 / 日" % _game.recovery_rate()
	_labels.morale.text = "士气　%d　　每日变化　%+d" % [_game.morale,_game.daily_morale()]
	_pace.text = "独行改用常速" if _game.fast else "独行改用快马"
	if _wagon.visible:
		_wagon_count.text = "马车　%d 辆" % _game.carts
		var waiting: bool = _world.field_column != null and _world.field_column.waiting
		_wagon_state.text = "伙伴牵车入城" if waiting and _world.field_column.escort.car_number>0 else "城外候命" if waiting else "随队行军"
		_wagon_where.text = _world.field_column.bearing() if _world.field_column != null else ""


## 货单不注册为标签页，必须已持有当下的实体交互目标。
func display_cart(world: Node, number: int) -> bool:
	if world.sheet_open or world.field_column == null or number <= 0 or world.field_column.target() != number:
		return false
	if not cargo.inspect(world.campaign,number):
		return false
	_world = world
	_game = world.campaign
	page = "cargo"
	_strip.hide()
	_panel.get_node("PrimaryBand").hide()
	_panel.get_node("SecondaryBand").hide()
	_division_panel.hide()
	for key in TABS:
		_tabs[key].hide()
	for key in _panes:
		_panes[key].hide()
	army.hide()
	_title.text = "随 军 辎 重"
	_subtitle.text = _world._clock_text()
	_hint.add_theme_color_override("font_color",MUTED)
	_hint.text = "左右拖动或点击箭头转移一件　　所有马车共用一份辎重　　%s / Esc  返回"%Keys.caption("interact")
	show()
	_fit()
	cargo.motion.open()
	return true


func request_back() -> void:
	if page=="cargo" and cargo.visible:
		if get_viewport().gui_is_dragging():
			get_viewport().gui_cancel_drag()
			return
		cargo.motion.dismiss(dismissed.emit)
	else:
		dismissed.emit()


func _move_cargo(number: int, id: String, put: bool) -> void:
	if not visible or not cargo.visible or cargo.motion.closing or page != "cargo" or number != cargo.number:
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
	if not is_instance_valid(_back) or size.x < 1 or size.y < 1:
		return
	Palace.cancel(_panel)
	for pane in _panes.values():
		Palace.cancel(pane)
	if page == "cargo":
		_shade.material = null
		var k := minf(size.x/1440.,size.y/810.)
		_panel.size = Vector2(1440,810)
		_panel.scale = Vector2.ONE*k
		_panel.position = ((size-_panel.size*k)*.5).round()
		Palace.at(_title,46,16,308,60)
		_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_title.add_theme_font_size_override("font_size",32)
		Palace.at(_subtitle,505,20,430,52)
		_subtitle.horizontal_alignment = MID
		Palace.at(_back,1264,26,130,42)
		Palace.at(_hint,46,724,1348,53)
		cargo.motion.arrange(self,cargo.wings[0],cargo.wings[1])
	else:
		_shade.material = _veil
		_subtitle.horizontal_alignment = RIGHT
		var k := minf(size.x/UI.SIZE.x,size.y/UI.SIZE.y)
		_wide = roundf(size.x/k)
		_panel.size = Vector2(_wide,UI.SIZE.y)
		_panel.scale = Vector2.ONE*k
		_panel.position = Vector2(0,roundf((size.y-UI.SIZE.y*k)*.5))
		Palace.at(_title,_wide-166,20,148,60)
		_title.horizontal_alignment = MID
		_title.add_theme_font_size_override("font_size",36)
		Palace.at(_back,34,30,110,42)
		Palace.at(_hint,34,651,_wide-852,58)
		Palace.at(_subtitle,_wide-834,661,272,39)
		Palace.at(_strip,_wide-UI.STRIPS,0,UI.STRIPS,720)
		for i in _tabs.size():
			Palace.at(_tabs[TABS.keys()[i]],_wide-172,106+i*88,158,82)
		for pane in _panes.values():
			pane.position=Vector2(roundf((_wide-UI.STRIPS-684.0)*.5),0)
		_tint()
	_panel.queue_redraw()


func _tint() -> void:
	var width := UI.STRIPS if page == "char" else _wide*.75
	_veil.set_shader_parameter("side_width",width/_wide)


func _frame() -> void:
	if page != "cargo":
		return
	_panel.draw_rect(Rect2(Vector2(-1000,-500),Vector2(3440,1810)),Color("121716f9"))
	_panel.draw_rect(Rect2(610,136,220,503),Color("392e1d57"))
	Palace.rule(_panel,Vector2(46,80),Vector2(1394,80))
	Palace.rule(_panel,Vector2(46,709),Vector2(1394,709))


func _draw_tab(b:Button,id:String) -> void:
	var picked: bool = b.get_meta("chosen",false)
	var light := picked or b.is_hovered()
	var ink := GOLD if light else MUTED
	if light:
		Palace.wash(b,Rect2(-14,0,180,b.size.y),Color("b5834540") if picked else Color("99795429"),.47)
		Palace.rule(b,Vector2(12,b.size.y-1), Vector2(141,b.size.y-1),.57,false)
	if picked:
		Palace.diamond(b,Vector2(-12,b.size.y*0.5),6.3,GOLD,true)
		Palace.diamond(b,Vector2(-12,b.size.y*0.5),2.9,GOLD)
	Palace.text(b,TABS[id].left(1)+" "+TABS[id].right(1),Vector2(57,b.size.y*0.5),24,INK if light else MUTED,"script",MID,94)
	# 透雕式小纹样，坐标都相对页签中心。
	b.draw_set_transform(Vector2(34,b.size.y*0.5))
	match id:
		"identity":
			b.draw_arc(Vector2(0,-5),6.5,0,TAU,24,ink,1.5,true)
			b.draw_arc(Vector2(0,15),11.5,PI+.07,TAU-.07,28,ink,1.5,true)
			b.draw_polyline(PackedVector2Array([Vector2(-8,-10),Vector2(-5,-14),Vector2(5,-14),Vector2(8,-10)]),ink,1.4,true)
		"forces":
			b.draw_line(Vector2(-9,-14),Vector2(-9,15),ink,1.7,true)
			b.draw_polyline(PackedVector2Array([Vector2(-9,-10),Vector2(12,-10),Vector2(7,-3),Vector2(12,4),Vector2(-9,4)]),ink,1.6,true)
			Palace.diamond(b,Vector2(-1,-3),3.1,ink,true)
		"diplomacy":
			for x in [-7,7]:
				b.draw_arc(Vector2(x,-5),4.7,0,TAU,20,ink,1.6,true)
				b.draw_arc(Vector2(x,11),7,PI,TAU,20,ink,1.5,true)
		"nations":
			b.draw_polyline(PackedVector2Array([Vector2(-15,11),Vector2(-15,-4),Vector2(-6,-4),Vector2(-6,-10),Vector2(6,-10),Vector2(6,-4),Vector2(15,-4),Vector2(15,11),Vector2(-15,11)]),ink,1.5,true)
			b.draw_polyline(PackedVector2Array([Vector2(-4,11),Vector2(-4,2),Vector2(4,2),Vector2(4,11)]),ink,1.5,true)
			b.draw_line(Vector2(-10,-13),Vector2(10,-13),ink,1.6,true)
		"tree":
			b.draw_polyline(PackedVector2Array([Vector2(0,-15),Vector2(12,-9),Vector2(11,6),Vector2(0,15),Vector2(-11,6),Vector2(-12,-9),Vector2(0,-15)]),ink,1.5,true)
			Palace.diamond(b,Vector2.ZERO,6,ink,true)
		"lore":
			b.draw_rect(Rect2(-10,-13,20,26),ink,false,1.5)
			for y in [-7,-1,5]:
				b.draw_line(Vector2(-6,y),Vector2(6,y),ink,1.5,true)
			if _game and _game.war.dispatches().any(func(event):return not event.read):
				Palace.diamond(b,Vector2(14,-13),3.2,GOLD,true)


func _tab_wheel(e:InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		cycle(-1 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
		get_viewport().set_input_as_handled()


func _unhandled_key_input(e:InputEvent) -> void:
	if not visible or page == "cargo" or editing_name() or not e.is_pressed() or e.is_echo():
		return
	if e is InputEventKey and e.keycode in [KEY_UP,KEY_DOWN]:
		cycle(-1 if e.keycode == KEY_UP else 1)
		get_viewport().set_input_as_handled()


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
	b.clip_text = true
	b.position = Vector2(x,y)
	b.size = Vector2(w,h)
	b.add_theme_stylebox_override("normal",_box(Color("2928204a"),Palace.RULE))
	b.add_theme_stylebox_override("hover",_box(Color("57412b"),GOLD))
	b.add_theme_stylebox_override("pressed",_box(Color("713b27"),GOLD))
	b.add_theme_color_override("font_color",INK)

	b.add_theme_font_override("font",Palace.font())
	b.add_theme_font_size_override("font_size",17)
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
	_record = _folds.char
	var paper := _record
	_labels.origin = _text(paper,"",23,107,298,47,26,GOLD)
	_labels.calling = _text(paper,"",23,150,298,32,15,MUTED)
	_text(paper,"生命",23,193,82,34,17,INK)
	_labels.hp = _text(paper,"",115,193,205,34,17,INK,RIGHT)
	_rect(paper,Vector2(24,231),Vector2(296,4),Color("4f3931"))
	_health = _rect(paper,Vector2(24,231),Vector2(296,4),Color("c57050"))
	var keys := ["strength","intellect","agility","charm"]
	for i in keys.size():
		var x := 22+i*75
		_text(paper,["力","智","敏","魅"][i],x,253,74,29,21,GOLD,MID)
		_labels[keys[i]] = _text(paper,"",x,285,74,30,18,INK,MID)
		if i<3:
			_rect(paper,Vector2(x+74,263),Vector2(1,46),Palace.RULE)
	UI.edge(paper,Vector2(22,333),Vector2(322,333))
	var fields := [["state","状态"],["money","盘缠"],["step","步速"],["weight","负重"],["defense","护甲减伤"],["level_cap","技能上限"]]
	for i in fields.size():
		var y := 348+i*39
		_text(paper,fields[i][1],24,y,120,35,16,MUTED)
		_labels[fields[i][0]] = _text(paper,"",139,y,182,35,17,INK,RIGHT)
	UI.edge(paper,Vector2(22,596),Vector2(322,596))
	_text(paper,"当前手持",24,610,260,33,16,MUTED)
	_labels.kit = _text(paper,"",24,642,297,47,22,INK)
	_turn = _text(c,"按住人物左右拖动转身",136,616,412,35,15,MUTED,MID)


func _make_people() -> void:
	var c: Control = _panes.people
	var side: Control = _folds.people
	_labels.known = _text(side,"",201,23,119,54,16,MUTED,RIGHT)
	_contact_card = Control.new()
	c.add_child(_contact_card)
	Palace.at(_contact_card,80,151,524,394)
	_labels.person = _text(_contact_card,"",0,22,517,65,42,INK)
	_labels.profile = _text(_contact_card,"",1,99,515,42,19,GOLD)
	UI.edge(_contact_card,Vector2(0,161),Vector2(524,161))
	_text(_contact_card,"相识",1,184,76,40,17,MUTED)
	_labels.met = _text(_contact_card,"",89,184,423,40,18)
	_text(_contact_card,"近况",1,240,76,40,17,MUTED)
	_labels.news = _text(_contact_card,"",89,247,423,140,18)
	_labels.news.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_labels.news.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_labels.news.mouse_filter = Control.MOUSE_FILTER_PASS
	_contacts = ScrollContainer.new()
	side.add_child(_contacts)
	Palace.at(_contacts,15,109,320,562)
	_contacts.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_rows = VBoxContainer.new()
	_contacts.add_child(_rows)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation",2)
	_labels.empty = _text(c,"尚未结识故交",0,358,684,55,29,INK,MID)
	_labels.first_meeting = _text(c,"到城中酒肆与来客交谈，相识后便会在此留名。",0,416,684,40,17,INK,MID)
	_labels.letters = Control.new()
	c.add_child(_labels.letters)
	_labels.letters.mouse_filter = Control.MOUSE_FILTER_IGNORE
	Palace.at(_labels.letters,0,224,684,111)
	_labels.letters.draw.connect(_draw_letters)


func _draw_letters() -> void:
	var c: Control = _labels.letters
	c.draw_set_transform(c.size*.5)
	Palace.rule(c,Vector2(-155,0),Vector2(-49,0),.5)
	Palace.rule(c,Vector2(49,0),Vector2(155,0),.5)
	for i in 7:
		var x := -27+8*i
		c.draw_rect(Rect2(x,-30,6,60),Color("96734260"))
		c.draw_rect(Rect2(x,-30,6,60),Color("c39b68"),false)
	for y in [-19,19]:
		c.draw_line(Vector2(-31,y),Vector2(31,y),GOLD,1.4,true)
	c.draw_rect(Rect2(-12,-12,24,24),Palace.SEAL)
	c.draw_rect(Rect2(-10,-10,20,20),GOLD,false)
	Palace.text(c,"友",Vector2(-10,1),16,INK,"script",MID,20)


func _make_route() -> void:
	var c: Control = _panes.route
	var side: Control = _folds.route
	_labels.place = _text(side,"",23,113,298,49,30,GOLD)
	_labels.coords = _text(side,"",23,165,302,34,15,MUTED)
	_dial = Control.new()
	_dial.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(_dial)
	Palace.at(_dial,139,151,405,340)
	_dial.draw.connect(_draw_dial)
	_labels.bearing = _text(c,"",0,528,684,47,25,INK,MID)
	var entries := [["region","政权"],["land","地貌"],["height","海拔"],["march","行军"],["daily","日行"],["sent","已送"],["job","在途"],["eta","预计"]]
	for i in entries.size():
		var y := 212+i*48+(25 if i>2 else 0)
		_text(side,entries[i][1],23,y,53,39,16,MUTED)
		_labels[entries[i][0]] = _text(side,"",75,y,246,39,17,INK,RIGHT)
	UI.edge(side,Vector2(22,364),Vector2(322,364))


func _draw_dial() -> void:
	var c := _dial
	var at := c.size*.5
	var brass := Color("cdac70bc")
	for r in [63,107,127,131]:
		c.draw_arc(at,r,0,TAU,120,brass if r==127 else Palace.RULE,1,true)
	for i in 72:
		var d := Vector2.UP.rotated(i*TAU/72.0)
		c.draw_line(at+d*125.0,at+d*(108.0 if i%9==0 else 114.0 if i%3==0 else 120.0),brass if i%3==0 else Palace.RULE,1.25,true)
	for i in 8:
		var d := Vector2.UP.rotated(i*PI*.25)
		var tip := at+d*(98.0 if i%2==0 else 71.0)
		var edge := at+d.orthogonal()*11.0
		var heel := at-d.orthogonal()*11.0
		c.draw_colored_polygon(PackedVector2Array([at,tip,edge]),Color("98724646"))
		c.draw_polyline(PackedVector2Array([heel,tip,edge]),Palace.RULE,1,true)
		if i%2==0:
			Palace.text(c,["北","东","南","西"][i>>1],at+d*151.0-Vector2(17,0),21,GOLD if i==0 else INK,"script",MID,34)
		else:
			Palace.diamond(c,at+d*131.0,4,brass)
	var forward := Vector2.UP.rotated(deg_to_rad(_heading))
	var flank := forward.orthogonal()*8.0
	var point := at+forward*116.0
	c.draw_colored_polygon(PackedVector2Array([at-flank,point,at+flank,at-forward*62.0]),Color("ac5437") if _destination else Color("c39557"))
	c.draw_colored_polygon(PackedVector2Array([at,point,at-flank]),Color("ffe7aa"))
	c.draw_circle(at,9,Palace.DARK)
	c.draw_circle(at,8,GOLD,false,1.6,true)
	Palace.diamond(c,at,4,GOLD)


func display(world:Node, which:String) -> void:
	if _game != world.campaign:
		_contact_revision = -1
		_selected_id = ""
		_outfit_key.clear()
	_world = world
	_game = world.campaign
	show()
	select(which)
	_fit()
	Palace.show_in(_panel,Vector2(36,0),.21)


func select(which:String) -> void:
	if page=="cargo":
		cargo.motion.reset()
	cargo.hide()
	_strip.show()
	_panel.get_node("PrimaryBand").show()
	_panel.get_node("SecondaryBand").show()
	_title.text = "信 息"
	_army_details.show()
	_hint.add_theme_color_override("font_color",MUTED)
	var previous := page
	atlas.close()
	page = which if which in _panes else "forces"
	var section: String = CHILD.get(page,page)
	_sub_caption.text = TABS.get(page,{"char":"角色概览","troops":"队 伍","affairs":"军 务","people":"故交名录","route":"行 程"}.get(page,WorldInfo.PAGE.get(page,"")))
	for key: String in _panes:
		_folds[key].visible = page==key
		_panes[key].visible = page==key
	for key: String in TABS:
		_tabs[key].show()
		UI.mark(_tabs[key],section==key)
	_division_panel.hide()
	_division_list.hide()
	_party.set_open(false)
	captives.set_open(false)
	_labels.roster_title.text = "随行名册"
	army.visible = page == "troops"
	status.visible = army.visible
	if page == "char" and not is_instance_valid(_preview):
		_preview = Preview.new()
		_preview.name = "Portrait"
		_preview.large = true
		_panes.char.add_child(_preview)
		_preview.visibility_changed.connect(func(): _preview._drag = false)
		Palace.at(_preview,101,6,482,608)
	_hint.text = "方向键切换　　%s 关闭"%Keys.caption("wheel")
	if page in TABS:
		atlas.open(self,page)
	elif page == "troops":
		_team("roster")
	elif page == "reports":
		directory.open_reports(_game)
	_tint()
	refresh()
	if previous != page and previous in TABS:
		var direction := 1 if TABS.keys().find(page) > TABS.keys().find(previous) else -1
		Palace.show_in(_panes[page],Vector2(0,14*direction),.15)
	changed.emit(page)


func cycle(dir:int) -> void:
	select(TABS.keys()[posmod(TABS.keys().find(CHILD.get(page,page))+dir,TABS.size())])


func refresh() -> void:
	if not visible or _world == null:
		return
	_subtitle.text = _world._clock_text()
	if page in TABS:
		atlas.refresh()
		return
	match page:
		"char": _character()
		"affairs": duties.refresh()
		"troops":
			if captives.panel.visible:
				captives.refresh()
			elif _party.panel.visible:
				_party.refresh(_game,_world.player)
			else:
				_refresh_wagon()
		"cargo":
			if not _world.field_column.can_use(cargo.number):
				dismissed.emit()
			else:
				cargo.refresh()
		"people":
			_people()
			_hint.text = "选择姓名查看近况" if not _known.is_empty() else "方向键切换　　%s 关闭"%Keys.caption("wheel")
		"route": _route()
		"town","states","field","reports":
			directory.refresh(page)


func _character() -> void:
	var hero: CharacterBody3D = _world.player
	var gear := _game.gear
	var root_name: String = _game.growth.roots().name if _game.growth.root != "" else "未定根骨"
	var key := [hash(_game.identity.face),gear.revision, gear.drawn, gear.primary(), gear.shield_ready(), gear.quiver]
	if _outfit_key != key:
		_outfit_key = key
		_preview.face = _game.identity.face
		_preview.fit(gear.bag.equipped_by("player"),gear.primary() if gear.drawn != "empty" else "",
				gear.shield_id() if gear.shield_ready() else "",gear.quiver,gear.throw_bags())
		_preview.queue_redraw()
	_labels.origin.text = "%s　·　%s" % [_game.rules.origin_name(),root_name]
	_labels.calling.text = "尚未择定根骨" if _game.growth.root == "" else "所长　%s　　修习速度　%d%%" % [_game.growth.roots().focus,roundi(float(_game.growth.roots().speed)*100)]
	_labels.hp.text = "%.1f / %.0f" % [hero.health,hero.max_health]
	_health.size.x = 296.0 * clampf(hero.health/maxf(1.0,hero.max_health),0,1)
	_labels.state.text = "骑乘" if hero.riding else "步行"
	_labels.money.text = "%d 钱" % _game.money.gold
	_labels.weight.text = "%.1f / %d" % [gear.weight(),_game.personal_capacity()]
	_labels.defense.text = "%.1f%%" % ((1.0-gear.incoming())*100.0)
	_labels.step.text = "%d%%" % roundi(gear.movement()*100)
	var traits := _game.growth.attributes
	_labels.strength.text = str(traits["力"])
	_labels.intellect.text = str(traits["智"])
	_labels.agility.text = str(traits["敏"])
	_labels.charm.text = str(traits["魅"])
	_labels.level_cap.text = "%d 级" % _game.growth.skill_limit()
	var title := "空手"
	if gear.drawn != "empty":
		title = gear.table.get_item(gear.primary()).name
	if gear.shield_ready():
		title = (title + "　·　" if gear.drawn != "empty" else "右手空　·　") + str(gear.table.get_item(gear.shield_id()).name)
	_labels.kit.text = title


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
	_labels.known.text = "%d 人" % people.size()
	_labels.letters.visible = people.is_empty()
	_labels.empty.visible = people.is_empty()
	_labels.first_meeting.visible = people.is_empty()
	_contact_card.visible = not people.is_empty()
	_contacts.visible = not people.is_empty()
	_known.clear()
	if people.is_empty():
		_selected_id = ""
		return
	for p in people:
		_known[p.id] = p
		var row := Palace.button(_rows,"")
		row.focus_mode = Control.FOCUS_NONE
		row.name = ("Contact_" + str(p.id)).validate_node_name()
		row.set_meta("contact",p.id)
		row.custom_minimum_size = Vector2(0,60)
		row.pressed.connect(_contact.bind(p.id))
		row.draw.connect(_draw_contact.bind(row))
		var state := "故去" if not p.alive else "患病" if p.ill else "同行" if p.army=="player" else "别处"
		_text(row,p.name,17,1,126,58,21,INK)
		_text(row,"将领" if p.role=="general" else "英雄",147,1,75,58,15,MUTED)
		var tone := Color("efa990") if state in ["患病","故去"] else Color("c3d49e") if state=="同行" else MUTED
		_text(row,state,218,1,69,58,15,tone,RIGHT)
	_contact(_selected_id if _known.has(_selected_id) else people[0].id)


func _draw_contact(row: Button) -> void:
	var chosen: bool = row.get_meta("chosen",false)
	if chosen or row.is_hovered():
		Palace.wash(row,Rect2(Vector2.ZERO,row.size),Color("c8955143") if chosen else Color("b9965b29"),.28)
	if chosen:
		Palace.diamond(row,Vector2(6,30),3.8,GOLD)
	Palace.rule(row,Vector2(12,59),Vector2(row.size.x-12,59),.37,false)


func _contact(id: String) -> void:
	var animate := _selected_id != id
	_selected_id = id
	for row in _rows.get_children():
		UI.mark(row,row.get_meta("contact")==id)
	var p: Dictionary = _known[id]
	var death := not bool(p.alive)
	_labels.person.text = p.name
	var role := "将领" if p.role=="general" else "英雄"
	var state := "故去" if death else "患病" if p.ill else "同行" if p.army=="player" else "别处"
	_labels.profile.text = "%s　·　%d 岁　·　%s" % [role,p.age,state]
	var days := maxi(0,_contact_day-floori(float(p.met)/Clock.DAY))
	_labels.met.text = "今日" if days==0 else "%d 日前" % days
	var last: Dictionary = p.last
	var news: String = {"death":"故去","well":"病愈","ill":"染病","event":"有新消息"}.get(last.get("kind",""),"暂无新消息")
	if last.get("detail","") != "":
		news = last.detail
	if last.has("at"):
		var age := maxi(0,_contact_day-floori(float(last.at)/Clock.DAY))
		news = ("今日" if age==0 else "%d 日前" % age)+"　"+news
	_labels.news.text = news
	_labels.news.tooltip_text = news
	if animate:
		Palace.show_in(_contact_card,Vector2(9,0),.14)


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
	var dest := {} if _game.job.is_empty() else _game.region.place(_game.job.to)
	if dest.is_empty():
		_bearing(_world._compass_heading(),false)
		return
	var km := Location.distance_km(ll, Vector2(dest.lon,dest.lat))
	if town.get("id","") != dest.id and km > .001:
		# 和距离采用同一球面，取大圆航线在此处的起始方位。
		var here := deg_to_rad(ll.y)
		var goal := deg_to_rad(dest.lat)
		var delta_lon := deg_to_rad(float(dest.lon)-ll.x)
		var east := sin(delta_lon)*cos(goal)
		var north := cos(here)*sin(goal)-sin(here)*cos(goal)*cos(delta_lon)
		_bearing(rad_to_deg(atan2(east,north)),true)
	else:
		_bearing(_world._compass_heading(),false)
	_labels.job.text = "送至%s　·　酬金 %d 钱" % [dest.name,_game.job.pay]
	_labels.eta.text = "已抵达，去驿站交信" if town.get("id","")==dest.id else ("%.1f 公里　约 %.1f 日" % [km,maxf(0.5,km/speed)] if speed>0.0 else "减轻负重后可启程")


func _bearing(angle:float,delivery:bool) -> void:
	var next := fposmod(angle,360.0)
	if is_equal_approx(_heading,next) and delivery == _destination and not _labels.bearing.text.is_empty():
		return
	_heading = next
	_destination = delivery
	var index := roundi(_heading/45.0)%8
	var compass := ["北","东北","东","东南","南","西南","西","西北"]
	_labels.bearing.text = "%s　·　%s　%03d°" % ["驿信方向" if delivery else "视线朝向",compass[index],roundi(_heading)%360]
	_dial.queue_redraw()
