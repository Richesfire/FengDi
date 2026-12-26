extends RefCounted
const Keys := preload("res://scripts/input/bindings.gd")
## 右侧第一层为六个固定入口，第二层仅展示当前卷中的条目。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const UI := preload("res://scripts/ui/common/journey_ui.gd")
const Index := preload("res://scripts/ui/character/atlas_index.gd")
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Mastery := preload("res://action/scripts/weapon_mastery.gd")
const Preview := preload("res://scripts/ui/character/attire_preview.gd")
const Kit := preload("res://scripts/army/unit_kit.gd")
const SHORTCUTS := {"forces":{"troops":"队伍","affairs":"军务","field":"野外军情"}, "identity":{"char":"角色详情","people":"故交名录"},
	"nations":{"town":"当地城镇","states":"势力军籍"}, "diplomacy":{"reports":"来往战报"}, "lore":{"route":"行程方位"}}
const SUB := {"identity":["名誉","影响力","封地"],"lore":["历史","现在","将来"]}
const DIP := {"交战国":"war","同盟国":"ally","协约国":"pact"}
const GOLD := Color("e5c38c")
const WHITE := Color("f3ead5")
const FAINT := Color("c0b7a5")
const MID := HORIZONTAL_ALIGNMENT_CENTER
const RIGHT := HORIZONTAL_ALIGNMENT_RIGHT
var index := Index.new()
var _sheet
var _world: Node
var _game: Campaign
var _pane: Control
var _fold: Control
var _rail: ScrollContainer
var _stack: VBoxContainer
var _page := ""
var _group := ""
var _item := ""
var _rows := {}
var _stamp := []
var _member := {}
var _camera: Camera3D
var _lens: SubViewportContainer
var _missing: Label
var _fallback: Preview
var _kit := []
var _uniform := {}
var _issued_preview := false
var _unit := ""
var _nodes := {}
var _unit_caption: Label
var _unit_note: Label


func _clear(panel: Node) -> void:
	for child in panel.get_children():
		panel.remove_child(child)
		child.queue_free()


func close() -> void:
	if _page == "":
		return
	_camera = null
	_fallback = null
	_lens = null
	_missing = null
	_member = {}
	_nodes.clear()
	_clear(_pane)
	_clear(_fold)
	_page = ""


func open(sheet, page: String) -> void:
	_sheet = sheet
	_world = sheet._world
	_game = sheet._game
	_page = page
	_pane = sheet._panes[page]
	_fold = sheet._folds[page]
	_item = ""
	_group = ""
	_unit = ""
	_stamp = []
	_rail = _scroll(_fold,15,106,317,486)
	_stack = VBoxContainer.new()
	_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stack.add_theme_constant_override("separation",2)
	_rail.add_child(_stack)
	var links: Dictionary = SHORTCUTS.get(page,{})
	var span := floori(312.0/maxi(1,links.size()))-6
	if links.is_empty():
		_rail.size.y = 541
	else:
		UI.edge(_fold,Vector2(22,604),Vector2(322,604))
		for i in links.size():
			var key: String = links.keys()[i]
			_button(_fold,"Info_"+key,links[key],20+i*(span+6),618,span,42,sheet.select.bind(key))
	_sheet._hint.text = "点选条目查看详情　　方向键切换　　%s 关闭"%Keys.caption("wheel")
	_reindex()


func _version() -> Array:
	return [_game.armies.revision,_game.war.revision,_game.war.ownership_revision,_world.world_time.country,
		floori(_world.clock_min / 1440.0),_game.parties.revision if _page == "forces" else 0]


func refresh() -> void:
	if _page == "" or not _sheet.visible:
		return
	if _stamp != _version():
		_reindex()
	if is_instance_valid(_camera):
		_look()


func _reindex() -> void:
	_stamp = _version()
	if _page in ["tree","nations"] or index.catalog.is_empty() or index._game != _game:
		index.setup(_world)
	if _page in SUB:
		_rows = {"":SUB[_page]}
	elif _page == "forces":
		_rows = index.armies(_world)
	elif _page in ["tree","nations"]:
		_rows = index.nations()
	elif _page == "diplomacy":
		_rows = {"交战国":[],"同盟国":[],"协约国":[]}
		for key: String in _game.war.fronts:
			if _game.war.fronts[key].war:
				_rows["交战国"].append(key)
		for key: String in _game.war.treaties:
			_rows["同盟国" if _game.war.treaties[key].kind == "ally" else "协约国"].append(key)
	if _group == "-":
		return
	if not _rows.has(_group):
		_group = index.continent if _page in ["tree","nations"] else _rows.keys()[0]
	if _item not in _rows[_group]:
		_item = "" if _rows[_group].is_empty() else _rows[_group][0]
	_menu()
	_detail()


func _scroll(parent: Node,x:int,y:int,w:int,h:int) -> ScrollContainer:
	var box := ScrollContainer.new()
	parent.add_child(box)
	box.position = Vector2(x,y)
	box.size = Vector2(w,h)
	box.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.follow_focus = true
	return box


func _button(parent: Control,id: String,title: String,x:int,y:int,w:int,h:int,action:Callable) -> Button:
	var b: Button = _sheet._button(id,title,x,y,w,h)
	b.reparent(parent,false)
	b.pressed.connect(action)
	b.accessibility_name = title
	return b


func _label(title: String,y: int,h := 40,px := 19,tint := WHITE,x := 25,w := 630,align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	return _sheet._text(_pane,title,x,y,w,h,px,tint,align)


func _title(top: String, title: String, note := "") -> void:
	_label(top,29,41,16,GOLD,152,502,RIGHT)
	_label(title,96,56,34,WHITE).add_theme_font_override("font",Ink.font("serif"))
	if note != "":
		_label(note,150,38,17,FAINT)
	UI.edge(_pane,Vector2(25,197),Vector2(654,197))


func _paragraph(body:String,y := 220,height := 300) -> void:
	var label := _label(body,y,height,20,WHITE,28,610)
	label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_constant_override("line_spacing",9)


func _row(id: String,title: String,action: Callable,active:bool,heading:bool) -> Button:
	var b := _button(_stack,id,"",0,0,295,46,action)
	b.accessibility_name = title
	b.custom_minimum_size.y = 47 if heading else 41
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.open_button(b,active)
	b.draw.connect(_paint_row.bind(b,title,active,heading))
	return b


func _paint_row(b:Button,title:String,active:bool,heading:bool) -> void:
	var y := b.size.y*.5
	var tint := GOLD if active or b.is_hovered() else WHITE if heading else FAINT
	if b.is_hovered() or (active and not heading):
		Ink.wash(b,Rect2(Vector2.ZERO,b.size),Color("aa78433e"),.45)
	if heading:
		var p := Vector2(14,y)
		var pts := PackedVector2Array([p+Vector2(-4,-6),p+Vector2(5,0),p+Vector2(-4,6)])
		if active:
			pts = PackedVector2Array([p+Vector2(-6,-3),p+Vector2(6,-3),p+Vector2(0,5)])
		b.draw_colored_polygon(pts,tint)
		Ink.text(b,str(_rows.get(title,[]).size()),Vector2(b.size.x-52,y),15,FAINT,"body",RIGHT,40)
	elif active:
		Ink.diamond(b,Vector2(17,y),3.5,GOLD)
	if not heading and _page == "diplomacy":
		var pair := title.split("|")
		Ink.text(b,pair[0],Vector2(22,y),16,tint,"body",RIGHT,109)
		Ink.text(b,pair[1],Vector2(171,y),16,tint,"body",HORIZONTAL_ALIGNMENT_LEFT,121)
		_sign(b,Vector2(151,y),DIP[_group],tint)
	else:
		Ink.text(b,title,Vector2(31,y),21 if heading else 17,tint,"script" if heading else "body",HORIZONTAL_ALIGNMENT_LEFT,239 if heading else 264)


func _sign(b: Control,p: Vector2,kind: String,ink: Color) -> void:
	b.draw_set_transform(p)
	if kind == "war":
		for k in [-1,1]:
			b.draw_line(Vector2(-9*k,10),Vector2(9*k,-10),ink,2,true)
			b.draw_line(Vector2(-9*k,3),Vector2(-3*k,9),ink,1.8,true)
			b.draw_line(Vector2(9*k,-10),Vector2(8*k,-5),ink,1.5,true)
	elif kind == "ally":
		b.draw_colored_polygon(PackedVector2Array([Vector2(-13,-7),Vector2(-3,-4),Vector2(1,0),Vector2(8,-9),Vector2(6,-2),Vector2(13,-3),Vector2(5,3),Vector2(-4,7),Vector2(-8,10),Vector2(-6,4)]),ink)
	else:
		b.draw_rect(Rect2(-7,-8,14,16),ink,false,1.5)
		for y in [-9,9]:
			b.draw_line(Vector2(-10,y),Vector2(10,y),ink,2)
		for y in [-3,1,5]:
			b.draw_line(Vector2(-4,y),Vector2(4,y),ink,1)
	b.draw_set_transform(Vector2.ZERO)


func _menu(reset := false) -> void:
	var saved := _rail.scroll_vertical
	_clear(_stack)
	var header: Button
	for group: String in _rows:
		var expanded := _group == group
		if group != "":
			var h := _row("Group_"+group,group,_toggle.bind(group),expanded,true)
			if expanded: header = h
		if not expanded:
			continue
		for key: String in _rows[group]:
			var title: String = Index.coords(index.groups[key].ll) if _page == "forces" else key
			var b := _row("Entry_"+key,title,_pick.bind(key),_item == key,false)
			if _page == "forces":
				b.tooltip_text = index.groups[key].name
	if reset and header != null:
		_rail.ensure_control_visible.call_deferred(header)
	else:
		_rail.set_deferred("scroll_vertical",saved)


func _toggle(group: String) -> void:
	if _group == group:
		_group = "-"
		_menu()
		_clear(_pane)
		_camera = null
		_title(_sheet.TABS[_page],"选择一项查阅")
		return
	_group = group
	_item = "" if _rows[group].is_empty() else _rows[group][0]
	_unit = ""
	_member = {}
	_menu(true)
	_detail()


func _pick(key: String) -> void:
	_item = key
	_member = {}
	_unit = ""
	_menu()
	_detail()


func _detail() -> void:
	_camera = null
	_fallback = null
	_lens = null
	_nodes.clear()
	_clear(_pane)
	if _item == "":
		_title(_sheet.TABS[_page],_group)
		_paragraph("尚无已登记的"+_group+"。" if _page == "diplomacy" else "目前没有可查阅的记录。")
		return
	match _page:
		"forces": _army()
		"identity": _identity()
		"nations": _nation()
		"diplomacy": _diplomacy()
		"tree": _tree()
		"lore": _lore()


func _army() -> void:
	var record: Dictionary = index.groups[_item]
	if _item != "player":
		_title(_group,record.name,Index.coords(record.ll))
		var distance := "距你 %.1f 公里" % (record.distance / 1000.0)
		if record.has("guard"):
			var g: Dictionary = record.guard
			_paragraph("%s　　%s\n\n守军　%d / %d 人\n\n%s\n城防人数已含由该城派出的巡军。" % [g.owner,_game.war.attitude(g.owner),g.men,g.cap,distance])
		else:
			var row: Dictionary = record.row
			var lines := PackedStringArray()
			var lost: Dictionary = _game.battle.current.get("lost",{}).get(row.id,{})
			for id: String in row.units:
				var count := int(row.units[id])-int(lost.get(id,0))
				if count > 0:
					lines.append("%s　× %d" % [_game.armies.template(id).name,count])
			_paragraph("%s　·　%s　　%s\n士气　%d\n\n%s" % [record.status,record.mode,distance,row.morale,"\n".join(lines)])
		return
	var roster := _game.armies.roster()
	if not _member.is_empty():
		var rows: Array = roster.members if _member.hero else roster.units
		for p: Dictionary in rows:
			if p.id == _member.id:
				_dialogue(p)
				return
		_member = {}
	_title("正在统御　 /　"+Index.coords(record.ll),"随行军队","士兵 %d 人　　 将领与伙伴 %d 人　　 士气 %d" % [roster.soldiers,roster.members.size(),_game.morale])
	_label("军中问话",215,38,22,GOLD)
	_label("按兵种选一名士兵交谈",215,38,16,FAINT,328,324,RIGHT)
	if roster.members.is_empty() and roster.units.is_empty():
		_paragraph("你正独自行军。\n\n去城中各坊附近寻找愿意应募的士兵，也可以去酒肆结识同行的伙伴。",285)
		return
	var scroll := _scroll(_pane,23,266,638,366)
	var box := VBoxContainer.new()
	scroll.add_child(box)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for p: Dictionary in roster.members + roster.units:
		var hero := p.has("role")
		var caption: String = ("伙伴　" if p.role == "hero" else "将领　")+p.name if hero else "%s　× %d" % [p.label,p.count]
		var b := _button(box,"Talk_"+p.id,"",0,0,610,51,_talk.bind(p.id,hero))
		b.accessibility_name = "交谈 "+caption
		b.custom_minimum_size.y = 51
		UI.open_button(b)
		_sheet._text(b,caption,16,0,420,50,19,WHITE)
		_sheet._text(b,"交 谈　›",466,0,134,50,17,GOLD,RIGHT)
		UI.edge(b,Vector2(9,49),Vector2(598,49))


func _talk(id: String, hero: bool) -> void:
	_member = {"id":id,"hero":hero,"mode":""}
	_detail()


func _dialogue(p: Dictionary) -> void:
	var hero: bool = _member.hero
	var spec: Dictionary = {"tier":3,"name":p.name,"division":1} if hero else _game.armies.template(p.id)
	var guest := _game.visitor(p.id.trim_prefix("guest.")) if hero and p.id.begins_with("guest.") else {}
	var words := "同伍共 %d 人，听候调遣。" % p.get("count",1) if p.get("count",1)>1 else "属下在，听候调遣。"
	if hero:
		words = "身子还有些不适，待我休养片刻。" if p.ill else "我在。有什么吩咐？"
		if not guest.is_empty() and not p.ill:
			words = "我在。队中若有%s上的事，就交给我吧。" % guest.skill
	_title("军中问话　 /　"+("同行伙伴" if hero else "士兵代表"),p.name,"「"+words+"」")
	_button(_pane,"EndTalk","结束交谈",25,579,240,44,_pick.bind("player"))
	_button(_pane,"ViewKit","查看装备",292,219,167,43,_mode.bind("gear"))
	_button(_pane,"ViewSkills","查看技能",473,219,172,43,_mode.bind("skills"))
	_lens = SubViewportContainer.new()
	_lens.name = "FieldView"
	_pane.add_child(_lens)
	_lens.position = Vector2(25,220)
	_lens.size = Vector2(240,342)
	_lens.stretch = true
	_lens.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vp := SubViewport.new()
	vp.world_3d = _world.player.get_world_3d()
	vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	vp.disable_3d = false
	vp.handle_input_locally = false
	_lens.add_child(vp)
	_camera = Camera3D.new()
	vp.add_child(_camera)
	_camera.fov = 46.0
	vp.msaa_3d = Viewport.MSAA_2X
	_camera.near = .05
	_camera.current = true
	var serial := int(_member.get("serial",0))
	var issued := Kit.issue(spec, hero, serial)
	_kit = Kit.arms(issued, int(spec.get("division",1)) in [3,4])
	_uniform = issued.wear
	_issued_preview = _member.mode == "gear" and issued.has("protection")
	var note := "队列在视野外　·　装备预览"
	if _issued_preview:
		note = "军装%s式　·　拖动转身" % ("甲" if serial == 0 else "乙")
		if Kit.Profile.issue_for(p.id,0).key != Kit.Profile.issue_for(p.id,1).key:
			_button(_pane,"OtherKit","查看%s式" % ("乙" if serial == 0 else "甲"),292,579,167,44,_switch_kit)
	_missing = _label(note,532,33,14,FAINT,25,240,MID)
	_look()
	if _member.mode == "skills":
		var skill := Mastery.new()
		skill.base = Mastery.tier(spec.tier)
		if hero: skill.points = _game.armies.training(p.id)
		var y := 285
		if not guest.is_empty():
			_label("%s　%d 级" % [guest.skill,guest.level],y,33,18,GOLD,296,340)
			y += 39
		for key: String in Mastery.KEYS:
			_label(Mastery.NAMES[key],y,35,17,FAINT,296,150)
			_label(str(skill.level(key)),y,35,18,WHITE,480,157,RIGHT)
			y += 39
	elif _member.mode == "gear":
		var items := _kit.duplicate()
		items.append_array(_uniform.values())
		if issued.get("barding","") != "":
			items.append(issued.barding)
		var y := 283
		var spacing := mini(33,276 / maxi(1,items.size()-items.count("")))
		for id: String in items:
			if id == "": continue
			var name := _game.gear.display_name(id)
			if name == "": continue
			_label(name,y,spacing,17,WHITE,297,345)
			y += spacing
	else:
		_label("随行伙伴" if hero else "兵种　·　%d 阶" % p.tier,289,45,23,GOLD,292,346)
		_label("%d 岁" % p.age if hero else _game.armies.division_name(_game.armies.division(p.id)),350,44,19,WHITE,294,340)


func _mode(mode: String) -> void:
	_member.mode = mode
	_detail()


func _switch_kit() -> void:
	_member.serial = 1 - int(_member.get("serial",0))
	_detail()


func _look() -> void:
	var pose: Variant = null
	# 大队行军会合批简绘。查配发时按军装表逐件加载，保持预览与右列实物一致。
	if not _issued_preview and _world.field_column != null:
		pose = _world.field_column.ranks.member_pose(_member.id,_member.hero)
	_lens.visible = pose is Transform3D
	_missing.visible = not _lens.visible
	if is_instance_valid(_fallback):
		_fallback.visible = not _lens.visible
	if not _lens.visible:
		if not is_instance_valid(_fallback):
			_fallback = Preview.new()
			_fallback.name = "KitPreview"
			_pane.add_child(_fallback)
			Ink.at(_fallback,25,215,240,310)
			var clothes := _uniform.duplicate()
			for i in _kit.size():
				if _kit[i] != "":
					clothes["武"+str(i+1)] = _kit[i]
			_fallback.fit(clothes,_kit[0],_kit[1],"rear")
		return
	var center: Vector3 = pose.origin + Vector3.UP*.97
	var front: Vector3 = pose.basis.z.normalized()
	_camera.look_at_from_position(center+front*2.30+Vector3.UP*.29,center,Vector3.UP)


func _identity() -> void:
	var war := _game.war
	var title := war.allegiance+"军中人" if war.allegiance!="" else "游士"
	_title("身份　 /　"+_item,title,"军籍　"+(war.allegiance if war.allegiance != "" else "未投效"))
	var good := 0
	var bad := 0
	var names := PackedStringArray()
	for country: String in war.relation:
		var value := int(war.relation[country])
		good += maxi(0,value)
		bad += maxi(0,-value)
		if value != 0:
			names.append("%s　%+d" % [country,value])
	match _item:
		"名誉":
			_paragraph("军中声名　%d\n\n正名　%d　　　　恶名　%d\n\n各方对你的好感与敌意分别累计。战后援助一方，可能同时招致另一方的敌意。" % [war.renown,good,bad])
		"影响力":
			_label("影响范围　%d 方　　　　关系强度　%d" % [names.size(),good+bad],219,48,22,GOLD)
			var sc := _scroll(_pane,26,290,620,332)
			var label: Label = _sheet._text(sc,"尚未与各方建立往来。" if names.is_empty() else "\n".join(names),0,0,595,330,19,WHITE)
			label.custom_minimum_size = Vector2(580,maxi(35,names.size()*35))
			label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
			label.add_theme_constant_override("line_spacing",6)
		"封地":
			if war.fiefs.is_empty():
				_paragraph("尚无受封的城邑。\n\n投效后参与攻城，声望达到 10 时可在新占城邑的「攻守军令」中请封。")
				return
			var sc := _scroll(_pane,26,223,630,395)
			var box := VBoxContainer.new()
			sc.add_child(box)
			for seat: String in war.fiefs:
				var town := _game.region.place(seat)
				var row: Label = _sheet._text(box,"%s　·　%s　　 %s" % [town.name,town.kind,Index.coords(Vector2(town.lon,town.lat))],0,0,588,44,19,WHITE)
				row.custom_minimum_size = Vector2(588,44)


func _nation() -> void:
	var war := _game.war
	var st: Dictionary = war.states.get(_item,{})
	var count: int = index.troops[_item].size()
	if st.is_empty():
		_title(_group+"　 /　非国家势力",_item,"兵种　%d 种" % count)
		var men := 0
		var bands := 0
		for row: Dictionary in _game.parties.groups.values():
			if Index.BANDS.get(row.kind,"") == _item and not row.units.is_empty():
				bands += 1
				men += _game.parties.count(row.units)
		_paragraph("已知野外队伍　%d 支\n已知兵力　%d 人" % [bands,men] if _item in Index.BANDS.values() else "兵种名录中有此势力的记载，当前没有独立的城邑与军籍记录。")
	else:
		var town := _game.region.place(st.home)
		var total := 0
		for id: String in st.seats:
			total += int(war.garrisons[id].men)
		_title(_group+"　 /　"+war.attitude(_item),_item,"治所　"+(town.get("name","迁徙中") if not st.seats.is_empty() else "已失守"))
		var enemies := PackedStringArray(war.enemies(_item))
		_paragraph("军镇　%d 处　　　　驻军　%d 人\n机动兵力　%d / %d 人　　　　士气　%d\n兵种　%d 种\n\n交战　%s" % [st.seats.size(),total,st.army,st.cap,st.morale,count,"、".join(enemies) if not enemies.is_empty() else "无"])
	_button(_pane,"ToTree","查看兵种树",26,565,216,47,_open_tree.bind(_item))


func _open_tree(nation: String) -> void:
	_sheet.select("tree")
	_group = index.lands[nation]
	_pick(nation)


func _diplomacy() -> void:
	var war := _game.war
	var pair := _item.split("|")
	var a := pair[0]
	var b := pair[1]
	var stats: Dictionary = war.history.get(_item,{})
	var kind: String = DIP[_group]
	var names := [a,b]
	var bars := []
	if kind == "war":
		var front: Dictionary = war.fronts[_item]
		_title("交战国　 /　双方战绩",a+"　与　"+b,"本轮交锋 %d 回合　　 历次合计伤亡 %d 人" % [front.engaged,front.casualties])
		bars = [["胜场",stats.get("wins",[0,0])],["折损人数",stats.get("losses",[0,0])],["现有兵力",[war.states[a].army,war.states[b].army]]]
		var seat: String = war.council.at_front(war,front)
		if seat!="":
			var s: Dictionary = war.council.camps[seat]
			_label("%s围%s　围军 %d　驻军 %d　城防 %d%%　第 %d 轮" % [s.a,_game.region.place(seat).name,s.men,war.garrisons[seat].men,s.wall,s.rounds+1],590,39,16,FAINT)
		else:
			_label("分国战绩自开始记载时累计，早期伤亡仅列合计。",590,39,16,FAINT)
	else:
		var days := floori(maxf(0.0,_world.clock_min-war.treaties[_item].since)/1440.0)
		_title(_group+"　 /　"+("盟情" if kind == "ally" else "贸易往来"),a+"　与　"+b,"缔约已有 %d 日" % days)
		if kind == "ally":
			var common := PackedStringArray()
			for enemy: String in war.enemies(a):
				if enemy in war.enemies(b): common.append(enemy)
			bars = [["机动兵力",[war.states[a].army,war.states[b].army]],["军镇",[war.states[a].seats.size(),war.states[b].seats.size()]],["士气",[war.states[a].morale,war.states[b].morale]]]
			_label("共同敌军　"+("、".join(common) if not common.is_empty() else "暂无"),590,39,17,FAINT)
		else:
			bars = [["出口额 · 钱",stats.get("exports",[0,0])],["成交笔数",stats.get("sales",[0,0])]]
			_label("按军籍与集市归属，累计你经手的跨国货款。",590,39,16,FAINT)
	var plot := Control.new()
	plot.name = "Comparison"
	_pane.add_child(plot)
	plot.position = Vector2(25,216)
	plot.size = Vector2(624,351)
	plot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plot.draw.connect(_plot.bind(plot,names,bars))


func _plot(plot: Control,names: Array,bars: Array) -> void:
	var colors := [Color("e0b373"),Color("84bcb6")]
	for i in 2:
		var x := 64 + 298*i
		Ink.diamond(plot,Vector2(x,21),5.0,colors[i])
		Ink.text(plot,names[i],Vector2(x+15,21),18,colors[i],"body")
	for n in 5:
		plot.draw_line(Vector2(4,292-52*n),Vector2(620,292-52*n),Color("ae98743a"))
	for j in bars.size():
		var values: Array = bars[j][1]
		var maximum := maxi(1,maxi(values[0],values[1]))
		var center := (j+.5)*624.0/bars.size()
		for i in 2:
			var height := 200.0*float(values[i])/maximum
			var x := center+float(i*2-1)*29.0
			if height>0.0:
				plot.draw_rect(Rect2(x-18,292-height,36,height),Color(colors[i],.68))
				plot.draw_line(Vector2(x-18,292-height),Vector2(x+18,292-height),colors[i],2)
			Ink.text(plot,str(values[i]),Vector2(x-41,274-height),15,colors[i],"body",MID,82)
		Ink.text(plot,bars[j][0],Vector2(center-95,324),17,WHITE,"body",MID,190)


func _tree() -> void:
	var ids: Array = index.troops[_item]
	_title(_group+"　 /　兵种谱系",_item,"共 %d 种　　点选兵种查看晋升路线，滚动查看各阶" % ids.size())
	if ids.is_empty():
		_paragraph("本势力尚无独立兵种记录。")
		return
	var levels := {}
	var widest := 1
	for id: String in ids:
		var rank: int = index.catalog[id].tier
		if not levels.has(rank): levels[rank] = []
		levels[rank].append(id)
		widest = maxi(widest,levels[rank].size())
	var sc := _scroll(_pane,22,213,642,326)
	sc.name = "TreeScroll"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	var canvas := Control.new()
	sc.add_child(canvas)
	var step := clampi(612/widest,104,158)
	var width := maxi(612,step*widest)
	var pos := {}
	var y := 14
	var tiers := levels.keys()
	tiers.sort()
	for rank: int in tiers:
		var layer: Array = levels[rank]
		for n in layer.size():
			var id: String = layer[n]
			var point := Vector2((n+.5)*width/layer.size(),y)
			pos[id] = point
			var b := _button(canvas,"Unit_"+id,index.catalog[id].name,roundi(point.x)-step/2+3,y,step-6,40,_pick_unit.bind(id))
			b.tooltip_text = "%s　·　%d 阶" % [index.catalog[id].name,rank]
			b.add_theme_font_size_override("font_size",14 if step < 125 else 15)
			_nodes[id] = b
		y += 79
	canvas.custom_minimum_size = Vector2(width,y-24)
	var edges := []
	for id: String in ids:
		for dest: String in _game.armies.branches(id):
			if pos.has(dest):
				edges.append([id,dest])
	canvas.draw.connect(_branches.bind(canvas,pos,edges))
	_unit_caption = _label("",548,41,22,GOLD)
	_unit_note = _label("",591,40,17,WHITE)
	_pick_unit(_unit if _unit in ids else ids[0])


func _branches(canvas: Control,points: Dictionary,edges: Array) -> void:
	for line: Array in edges:
		var a: Vector2 = points[line[0]]+Vector2(0,40)
		var b: Vector2 = points[line[1]]
		var tint := GOLD if _unit in line else Color("a4957b9e")
		canvas.draw_polyline(PackedVector2Array([a,a+Vector2(0,9),b-Vector2(0,9),b]),tint,1.8,true)
		Ink.diamond(canvas,b-Vector2(0,4),3.0,tint)


func _pick_unit(id: String) -> void:
	_unit = id
	var spec: Dictionary = index.catalog[id]
	_unit_caption.text = "%s　　 %d 阶　·　%s　　 熟练度 %d" % [spec.name,spec.tier,_game.armies.DIVISIONS[spec.division],Mastery.tier(spec.tier)]
	var next := PackedStringArray()
	for child: String in _game.armies.branches(id):
		next.append(index.catalog[child].name)
	_unit_note.text = "已达本支最高阶" if next.is_empty() else "可晋升　"+"、".join(next)
	_unit_note.tooltip_text = _unit_note.text
	for key: String in _nodes:
		var b: Button = _nodes[key]
		b.add_theme_color_override("font_color",GOLD if key == id else WHITE)
		b.add_theme_stylebox_override("normal",_sheet._box(Color("6d432aca") if key == id else Color("201f1cdb"),GOLD if key == id else Ink.RULE))
	_nodes[id].get_parent().queue_redraw()


func _lore() -> void:
	var war := _game.war
	match _item:
		"历史":
			_title("背景　 /　历史","天下初一","秦末　·　旧国与新郡")
			_paragraph("六国的关隘换过了旗号，旧日的乡音却没改。沿着驿道出关，每过一座城，都能听到不同的故国旧事。\n\n有人替郡县守门，有人跟着故主招集旧部。你在坊间遇见的士兵，仍按家乡的习惯执兵。")
		"现在":
			var wars := 0
			for f: Dictionary in war.fronts.values():
				wars += int(f.war)
			_title("背景　 /　现在","烽烟所及",_world._clock_text())
			_paragraph("眼下共有 %d 方势力据有军镇，%d 条战线正在交兵。\n\n%s\n\n%s" % [war.states.values().filter(func(st):return not st.seats.is_empty()).size(),wars,
					"你正行至"+_world.world_time.country+"境内。" if _world.world_time.country!="" else "你正行在各国疆界之外。",
					"尚未收到军报。" if war.dispatches().is_empty() else "近报　"+war.dispatches()[0].title])
		"将来":
			_title("背景　 /　将来","去向未定","行路与抉择")
			var path := "你尚无军籍。可去城中寻访长官，也可带着自己的队伍走商、护送书信。" if war.allegiance == "" else "你已投效%s。边境军情与所部的去向息息相关。" % war.allegiance
			_paragraph(path+"\n\n城池会易主，旧敌也会停战。下一次出关时，记得先看战报，再决定与谁同行。")
