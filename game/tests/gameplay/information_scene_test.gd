extends "res://tests/gameplay/navigation_scene_test.gd"
## 右划信息实测。--start --fresh --choose-origin --at=108.71,34.33
## 仅修改临时新局，人物、部队和驿信不写入正式存档。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Sheet := preload("res://scripts/ui/character/information_sheet.gd")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not (args.has("--start") and args.has("--fresh") and args.has("--choose-origin")):
		quit(2)
		return
	for arg in args:
		if arg.begins_with("--book-shots="):
			_shots = arg.trim_prefix("--book-shots=")
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	_world = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_world)
	current_scene = _world
	var deadline := Time.get_ticks_msec() + 100000
	while Time.get_ticks_msec() < deadline and (_world.boot_layer != null or _world.journey == null or not _world.recruit_dialog.visible):
		await process_frame
	if not check(_world.journey != null and _world.recruit_dialog.visible, "完整新局"):
		quit(1)
		return
	_ctl = _world.journey
	_book = _ctl.book
	_game = _world.campaign
	_hero = _world.player
	await _click("Origin1",_world.recruit_dialog)
	await _click("ConfirmOrigin",_world.recruit_dialog)
	await create_timer(0.9).timeout
	check(_game.money.gold==1000 and _game.gear.worn("qin_body_t1") and _game.gear.active_set=="civil","入城平民装和一千钱")
	await _wheel(1)
	var sheet := _world.sheet_panel
	await create_timer(.38).timeout
	if not check(_world.sheet_open and sheet.page == "forces" and sheet._tabs.size()==6, "右划进入六卷军队页"):
		quit(1)
		return
	await _click("Info_affairs",sheet)
	check(sheet.page=="affairs" and sheet.find_child("Gift",true,false).disabled,"无部下时军务不可犒赏")
	await _shot("Affairs")
	await _click("DutyReturn",sheet)
	await _atlas(sheet)
	await _click("Info_identity",sheet)
	await _click("Info_char",sheet)
	await create_timer(.25).timeout
	await _portrait(sheet)
	await _journey(sheet)
	await _party(sheet)
	await _dispatches(sheet)
	await _layout(sheet)
	print("[信息] 核对 ", _checks, " 项，失败 ", _errors)
	quit(0 if _errors==0 else 1)


func _portrait(sheet: Sheet) -> void:
	var gear := _game.gear.snapshot()
	check(sheet._preview.large and sheet._labels.money.text=="1000 钱","实装人物和盘缠")
	var primary: Rect2 = sheet._panel.get_node("PrimaryBand").get_global_rect()
	var secondary: Rect2 = sheet._panel.get_node("SecondaryBand").get_global_rect()
	check(is_equal_approx(primary.position.x,secondary.end.x) and primary.position.y<=0.0 and primary.end.y>=root.size.y and secondary.position.y<=0.0 and secondary.end.y>=root.size.y,"右侧两条带无缝且贯通上下")
	await _shot("InfoCharacter")
	var src: Vector2 = sheet._preview.get_global_transform_with_canvas()*(sheet._preview.size*.5)
	var before: float = sheet._preview._angle
	for n in 7:
		var m := InputEventMouseMotion.new()
		m.position = src+Vector2(n*20,0)
		m.global_position = m.position
		m.relative = Vector2(20,0)
		m.button_mask = MOUSE_BUTTON_MASK_LEFT if n>0 else 0
		Input.parse_input_event(m)
		await _frames(2)
		if n in [0,6]:
			var b := InputEventMouseButton.new()
			b.pressed = n==0
			b.button_index = MOUSE_BUTTON_LEFT
			b.position = m.position
			b.global_position = b.position
			b.button_mask = MOUSE_BUTTON_MASK_LEFT if n==0 else 0
			Input.parse_input_event(b)
			await _frames(2)
	check(absf(before-sheet._preview._angle)>.1 and _game.gear.snapshot()==gear,"拖动转身不改穿戴")
	await _shot("InfoTurn")
	var rail: Button = sheet._tabs.identity
	await _mouse(MOUSE_BUTTON_WHEEL_UP,rail.get_global_transform_with_canvas()*(rail.size*.5))
	check(sheet.page=="forces" and gear==_game.gear.snapshot(),"侧栏滚轮翻页，不换武器")
	await _click("Info_forces",sheet)
	await _click("Info_troops",sheet)
	await create_timer(.21).timeout
	check(sheet.army.is_visible_in_tree() and not sheet._wagon.is_visible_in_tree() and not sheet.cargo.visible,"仅名册")
	await _shot("InfoSolo")


func _journey(sheet: Sheet) -> void:
	await _tap(KEY_DOWN)
	await _click("Info_people",sheet)
	check(sheet.page=="people" and sheet._rows.get_child_count()==0,"下翻无故交")
	await create_timer(.2).timeout
	await _shot("InfoEmpty")
	await _click("Info_lore",sheet)
	await _click("Info_route",sheet)
	check(sheet.page=="route" and sheet._labels.place.text=="咸阳" and not sheet._destination,"本地朝向")
	await create_timer(.2).timeout
	await _shot("InfoRoute")
	var options := _game.routes("xianyang")
	if check(not options.is_empty(),"有驿信去处"):
		check(_game.execute("xianyang","accept",options[0].id).ok,"签收驿信")
		sheet.refresh()
		check(sheet._destination and sheet._labels.job.text.contains(options[0].name),"罗盘指向收信地")
		await _shot("InfoPost")


func _party(sheet: Sheet) -> void:
	_game.armies.register("a","杜衡","general",37,"player")
	_game.armies.register("b","陆昭","hero",28,"player")
	_game.armies.register("c","卫岚","hero",24,"player")
	_game.armies.add_troops("player","qin_t1_01",22)
	_game.armies.add_troops("player","qin_t2_01",15)
	_game.armies.add_troops("player","qin_t3_03",6)
	_world.world_time.schedule("b",_world.world_time.minute,"ill","染病，留在营中休养。")
	await _click("Info_forces",sheet)
	await _click("Talk_qin_t1_01",sheet)
	await _click("ViewKit",sheet)
	check(sheet.atlas._member.mode=="gear" and sheet.atlas._camera != null,"士兵代表装备和队列视口")
	check(sheet.atlas._issued_preview and sheet.atlas._fallback.visible and not sheet.atlas._lens.visible,"查军装按实际配发试穿")
	var kit_a: Array = sheet.atlas._kit.duplicate()
	await _click("OtherKit",sheet)
	check(sheet.atlas._member.serial == 1 and sheet.atlas._kit != kit_a
			and sheet.atlas._fallback._equipped["身"] == sheet.atlas._uniform["身"],"切换乙式配发与试穿一致")
	await _click("OtherKit",sheet)
	check(sheet.atlas._kit == kit_a,"甲式配发可切回")
	await _shot("TalkKit")
	await _click("ViewSkills",sheet)
	await _click("EndTalk",sheet)
	await _click("Talk_b",sheet)
	await _click("ViewSkills",sheet)
	check(sheet.atlas._member.hero and sheet.atlas._member.id=="b","独立伙伴技能")
	await _shot("TalkHero")
	await _click("Info_identity",sheet)
	await _click("Info_people",sheet)
	await create_timer(.2).timeout
	check(sheet._rows.get_child_count()==3,"三位熟人")
	await _click("Contact_b",sheet)
	await create_timer(.2).timeout
	check(sheet._labels.person.text=="陆昭" and sheet._labels.news.text.contains("染病"),"点击故交查看消息")
	await _shot("InfoPeople")
	_world.world_time.schedule("b",_world.world_time.minute,"well")
	sheet.refresh()
	check(sheet._labels.person.text=="陆昭" and sheet._labels.news.text.contains("病愈"),"近况变化保留选择并刷新")
	await _tap(KEY_UP)
	await _click("Info_forces",sheet)
	await _click("Info_troops",sheet)
	await create_timer(.2).timeout
	check(sheet.page=="troops","向上切部队")
	await _shot("InfoParty")
	await _skills(sheet)
	await _click("ManageGroups",sheet)
	await create_timer(.2).timeout
	await _click("Group5",sheet)
	sheet._division_name.text="前队"
	await _click("SaveName",sheet)
	await _click("Assign_qin_t1_01",sheet)
	check(_game.armies.division("qin_t1_01")==5 and _game.armies.division_name(5)=="前队","实点编组和改名")
	await _shot("InfoDivision")
	sheet._division_name.grab_focus()
	await _tap(KEY_DOWN)
	check(sheet.page=="troops" and sheet.editing_name(),"编组改名期间方向键不翻页")
	await _tap(KEY_ESCAPE)
	await _click("TeamRoster",sheet)
	check(sheet.army.is_visible_in_tree() and not sheet._division_panel.visible,"名册与编组互斥")
	await _click("Info_identity",sheet)
	await _click("Info_char",sheet)
	await create_timer(.2).timeout


func _skills(sheet: Sheet) -> void:
	_game.armies.register("guest.xianyang","季蘅","hero",29,"player")
	await _click("TeamSkills",sheet)
	await create_timer(.24).timeout
	var p := sheet._party
	check(p.buttons.size()==12 and p.panel.is_visible_in_tree() and not sheet.army.is_visible_in_tree(),"队伍列出十项技能与两项兼修")
	check(p.selected=="医术" and p.labels.effective.text=="2 级" and p.labels.source.text.contains("季蘅"),"同行医术来源及取高")
	check(p._go.disabled and p.labels.effect.text.contains("%.1f" % _game.recovery_rate()),"满血不能养伤且恢复量取自战役")
	check(p.labels.practice.text.contains("0.0 / 10.0") and p.labels.practice.text.contains("×1.25"),"队伍技能保留自身修习进度及根骨加成")
	_world.world_time.schedule("guest.xianyang",_world.world_time.minute,"ill")
	sheet.refresh()
	check(p.labels.other.text=="0 级" and p.labels.source.text.contains("患病") and p.labels.effective.text==p.labels.own.text,"患病同行者不提供加成")
	_world.world_time.schedule("guest.xianyang",_world.world_time.minute,"well")
	_hero.health = 71.0
	sheet.refresh()
	await _shot("InfoSkills")
	await _click("PartySkill_教练",sheet)
	check(p.selected=="教练" and p.labels.rule.text.contains("相加") and p._go.text=="安排操练","教练采用叠加规则")
	await _click("PartySkill_俘虏管理",sheet)
	check(p.selected=="俘虏管理" and not p._go.visible and p.labels.kind.text=="兼修技能","兼修单列")
	await _click("PartySkill_医术",sheet)
	check(p.labels.effective.text=="2 级" and not p._go.disabled,"康复后重新生效")
	await create_timer(.22).timeout
	# 面板沿用实际行军时钟，鼠标按下到松开之间世界仍在正常走时。
	var before_wait := []
	sheet.dismissed.connect(func(): before_wait.append([_world.world_time.minute,_hero.health]),CONNECT_ONE_SHOT)
	await _click("PartyRest",sheet)
	check(_world.wait_menu.visible and _world.wait_menu.activity()=="养伤" and not _world.sheet_open,"安排养伤只预选等待活动")
	check(paused and before_wait==[[_world.world_time.minute,_hero.health]],"等待确认前不推进时间、不恢复")
	await _tap(KEY_T)
	await _tap(KEY_P)
	await create_timer(.27).timeout
	check(sheet.page=="troops" and sheet.army.is_visible_in_tree(),"取消等待后可正常返回名册")
	await _click("TeamSkills",sheet)
	await create_timer(.22).timeout
	await _click("PartyRest",sheet)
	var start: float = _world.world_time.minute
	var health: float = _hero.health
	var ok: Button = _world.wait_menu._ok
	await _mouse(MOUSE_BUTTON_LEFT,ok.get_global_transform_with_canvas()*(ok.size*.5))
	var minutes: float = _world.world_time.minute-start
	check(not paused and not _world.wait_menu.visible and minutes>=180 and minutes<185,"确认三小时只推进一次")
	check(_hero.health>health and _game.growth.xp.get("医术",0.0)>0.0,"确认养伤后恢复并积累医术")
	await _tap(KEY_P)
	await create_timer(.26).timeout
	await _click("TeamSkills",sheet)
	check(p._progress.size.x>0.0,"练习后的个人历练条实时更新")


func _dispatches(sheet: Sheet) -> void:
	var war := _game.war
	var directory := sheet.directory
	await _click("Info_nations",sheet)
	await _click("Info_town",sheet)
	var g: Dictionary = war.garrisons.xianyang
	check(directory._views.town.stats[1][1].text == "%d / %d 人" % [g.men,g.cap], "城镇名录的驻军与城防一致")
	await _click("Info_forces",sheet)
	await _click("Info_field",sheet)
	var patrol := ""
	for id: String in directory._rows.field:
		if _game.parties.patrol_post(directory._rows.field[id].data.row) == "xianyang":
			patrol = id
			break
	if check(patrol != "", "咸阳城防有外出巡军"):
		await _click(str(directory._buttons.field[patrol].button.name),sheet)
		check(directory._views.field.body.text.contains("咸阳驻军") and directory._views.field.body.text.contains("已含本队"), "野外名录说明所属城防且不双算")
		check(sheet._hint.text.contains("交谈") and not sheet._hint.text.contains("接战"),"中立巡军只提示交谈")
		await _shot("GarrisonPatrol")
		await _click("Filter_field_1",sheet)
		check(sheet._hint.text.contains("主动攻击") and not sheet._hint.text.contains("按 F"),"敌对队伍主动攻击，无需按键")
	var earlier := _world.world_time.minute
	war._news("交锋","秦","楚","咸阳守城","城门守军击退来敌。")
	var prior: Dictionary = war.reports.front()
	war._news("行军","秦","","驻留咸阳","队伍在城门外等候。",true)
	var personal: Dictionary = war.reports.front()
	war._news("遭遇","秦","","巡军回城","巡军击溃山贼。咸阳驻军尚余七十人。")
	var latest: Dictionary = war.reports.front()
	await _click("Info_diplomacy",sheet)
	await _click("Info_reports",sheet)
	await create_timer(.25).timeout
	var view: Dictionary = directory._views.reports
	check(view.heading.text == latest.title and latest.read and not prior.read and not personal.read, "只读最新一则，不代读同日军报或日志")
	check(directory._record.events.size()>=2 and directory._report_steps[0].disabled and not directory._report_steps[1].disabled, "同日军报归栏，先看最新")
	check(view.count.text.contains("1 日") and view.count.text.contains("2 则"), "分开统计天数与军报条数")
	await _shot("DailyReports")
	# 模拟玩家按住翻页按钮时世界时钟触发的刷新，松开仍只翻一页。
	var next: Button = directory._report_steps[1]
	var point := next.get_global_transform_with_canvas() * (next.size * 0.5)
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	Input.parse_input_event(motion)
	await _frames(2)
	for pressed in [true,false]:
		var click := InputEventMouseButton.new()
		click.position = point
		click.global_position = point
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		Input.parse_input_event(click)
		await _frames(2)
		if pressed:
			sheet.refresh()
			await _frames(2)
	check(view.heading.text==prior.title and prior.read and not personal.read, "翻到同日上一场战斗")
	sheet.refresh()
	check(view.heading.text==prior.title,"刷新保留正在看的军报")
	await _click("ReportPrev",sheet)
	check(view.heading.text==latest.title and directory._report_steps[0].visible, "可翻回最新消息")
	await _click("Filter_reports_1",sheet)
	check(view.heading.text==personal.title and personal.read and not directory._report_steps[1].visible, "日志不与当日军报混排")
	await _click("Filter_reports_0",sheet)
	_world.world_time.advance(Clock.DAY)
	war._news("停战","秦","楚","两军休战","各军退回原驻地。")
	directory.open_reports(_game)
	sheet.refresh()
	await _frames()
	check(directory._rows.reports.size()>=2 and view.heading.text=="两军休战" and floori(earlier/Clock.DAY) != floori(war.reports[0].at/Clock.DAY),"跨日分栏，焦点在新军报")
	var long_body := "援军依次回防，各营按册清点，守军和机动部队分开计数。".repeat(18)
	war._news("野战","秦","","援军战况",long_body,true)
	directory.open_reports(_game)
	sheet.refresh()
	await _frames(5)
	check(view.body.text==long_body, "长战报保留全文")
	check(view.scroll.get_v_scroll_bar().max_value > view.scroll.size.y and view.body.size.x <= view.scroll.size.x,
			"长战报纵向滚动，正文 %s / 视口 %s" % [view.body.size,view.scroll.size])
	await _click("Info_forces",sheet)
	await _click("Info_troops",sheet)


func _layout(sheet: Sheet) -> void:
	var old_size := root.size
	root.size=Vector2i(1680,720)
	await create_timer(.25).timeout
	await _shot("InfoWide")
	var tab: Rect2 = sheet._tabs.identity.get_global_rect()
	check(tab.end.x <= root.size.x+1 and tab.end.x >= root.size.x-85,"宽屏侧栏靠右")
	root.size=Vector2i(1024,768)
	await create_timer(.25).timeout
	await _shot("InfoTall")
	await _click("Info_lore",sheet)
	await _click("Info_route",sheet)
	check(sheet.page=="route","窄屏可切换")
	root.size=old_size
	await _frames(4)
	await _click("Back",sheet)
	check(not _world.sheet_open and not _hero.world_ui_blocked,"返回释放操作")
	var motion := Ink.reduced_motion
	Ink.reduced_motion=true
	await _tap(KEY_P)
	check(sheet.page=="troops" and sheet._panel.modulate.a==1.0 and sheet._tabs.forces.is_visible_in_tree(),"减少动态效果时直接到位")
	await _tap(KEY_TAB)
	Ink.reduced_motion=motion


func _atlas(sheet: Sheet) -> void:
	var atlas := sheet.atlas
	check(atlas._rows.keys()==["正在统御","远方军队","邻近军队"],"军队按位置分组")
	await _click("Group_邻近军队",sheet)
	check(not atlas._rows["邻近军队"].is_empty(),"附近军队")
	await _click("Group_远方军队",sheet)
	check(not atlas._rows["远方军队"].is_empty(),"远方驻军")
	await _click("Info_nations",sheet)
	check(atlas._group=="亚洲" and atlas._item=="秦" and atlas._rows.size()==7,"七洲默认本洲和本国")
	await _shot("Nations")
	await _click("ToTree",sheet)
	check(sheet.page=="tree" and atlas._nodes.has("qin_t6_01"),"国家直达本国兵种树")
	await _click("Unit_qin_t2_01",sheet)
	check(atlas._unit=="qin_t2_01","点选晋升路线")
	await _shot("Tree")
	await _click("Group_欧洲",sheet)
	await _click("Entry_罗马",sheet)
	check(atlas._item=="罗马" and not atlas._nodes.is_empty(),"欧洲兵种")
	await _click("Group_南极洲",sheet)
	check(atlas._group=="南极洲","空洲可以收放")
	await _click("Info_diplomacy",sheet)
	check(sheet.find_child("Comparison",true,false)!=null,"实际战线直方图")
	await _shot("Wars")
	var war := _game.war
	await _click("Group_同盟国",sheet)
	check(atlas._item==war.pair("楚","项氏"),"新局同盟详情")
	await _shot("Allies")
	await _click("Group_协约国",sheet)
	check(atlas._item==war.pair("秦","南越") and sheet.find_child("Comparison",true,false)!=null,"新局协约贸易直方图")
	await _shot("Pacts")
	await _click("Info_identity",sheet)
	await _click("Entry_影响力",sheet)
	await _click("Entry_封地",sheet)
	await _click("Info_lore",sheet)
	await _click("Entry_现在",sheet)
	await _click("Entry_将来",sheet)
	check(atlas._item=="将来","背景查阅")
