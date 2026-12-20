extends "res://tests/gameplay/campaign_scene_test.gd"
## --headless --script res://tests/gameplay/celestial_chart_test.gd -- --fresh
## 可选 --book-shots=目录。只在内存中建立新战役，不读取也不写入存档。
const Growth := preload("res://scripts/world/world_growth.gd")
const Regions := preload("res://scripts/world/world_regions.gd")
const Ink := preload("res://scripts/ui/common/palace_ui.gd")

class Walker extends CharacterBody3D:
	var riding := false


func _start() -> void:
	var clock := Clock.new()
	var armies := Armies.new(clock)
	var rules := Rules.new(clock,armies)
	var places := Regions.new()
	places.load_world(clock,true)
	clock.set_country("秦")
	_game = Campaign.new(clock,armies,rules,places)
	check(armies.load_catalog() and rules.setup() and _game.setup(),"正式物品和战役数据")
	check(_game.choose_origin("military","taiwei"),"军户与太微垣")
	_game.practice("盾防",7.25)
	_game.practice("骑术",11.5)
	_game.practice("武器掌握",5.8)
	_game.practice("统御",2.5)
	_game.practice("教练",4.0)
	for n in 123:
		_game.growth.weapon_practice("polearm")
		if n%2==0:
			_game.growth.weapon_practice("bow")
		if n%5==0:
			_game.growth.weapon_practice("side")
	armies.register("guest.xianyang","季蘅","hero",29,"player")
	armies.register("guest.chen","杜羽","hero",38,"player")
	_hero = Walker.new()
	root.add_child(_hero)
	_book = Book.new()
	root.add_child(_book)
	root.size = Vector2i(1280,720)
	await _frames()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.has("--fresh"):
		quit(2)
		return
	for arg in args:
		if arg.begins_with("--book-shots="):
			_shots = arg.trim_prefix("--book-shots=")
	await _start()
	var before := _game.growth.snapshot()
	var equipped := _game.gear.snapshot()
	var header_layer := _book._header.z_index
	var sections := []
	_book.section_changed.connect(func(section: String): sections.append(section))
	_book.show_book(_game,_hero,{},"study")
	await create_timer(.3).timeout
	check(sections==["skills"] and _book._sky.visible and _book._sky.get_parent()==_book._root,"进入星空")
	check(_book._buttons.is_empty() and not _book._nav.visible and not _book.find_child("Tab_party",true,false),"无筛选和队伍入口")
	var stars := _book._stars
	check(_book._header.z_index>_book._body.z_index,"天赋和返回按钮不被星空遮挡")
	for caption in ["武器掌握 10","俘虏管理 10"]:
		var px := stars._caption_size(caption,1.0,170.0)
		check(Ink.font("script").get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x<=166,"十级四字技能名完整")
	var all := Growth.PERSONAL + Growth.MIXED
	check(stars._ring.size()==all.size() and stars._labels.size()==all.size(),"个人和兼修合计 18 项")
	for key: String in Growth.PARTY:
		check(not _book._body.has_node("Skill_"+key) and not _book._body.has_node("Star_"+key) and not stars._ring.has(key),"没有队伍技能 "+key)
	await _shot("ZenithEntry")
	var initial := stars._points.duplicate()
	await _click("Skill_盾防")
	await _settled()
	check(_book._skill=="盾防" and stars._details.text.contains("格挡") and stars._zoom>.99,"点选盾防推近")
	await _shot("ZenithShield")
	await _mouse(MOUSE_BUTTON_RIGHT,Vector2(778,318))
	await _settled()
	check(_book._skill=="" and stars._zoom==0.0,"右键退出近看")
	await _drag(-88)
	check(absf(stars._yaw-2.5)<.05,"拖动至半格")
	await _shot("ZenithBetween")
	await _release(-88)
	await _settled()
	check(stars._display=="武器掌握" and _book._skill=="","拖动不误选")
	await _mouse(MOUSE_BUTTON_WHEEL_UP,Vector2(701,328))
	await _settled()
	check(stars._display=="盾防","滚轮回转")
	await _click("SkyNext")
	await _settled()
	check(stars._display=="武器掌握","下一项")
	await _click("SkyPrevious")
	await _settled()
	check(stars._display=="盾防","上一项")
	await _click("Roots")
	check(stars._root_info and stars._details.text.contains("工机") and not stars._details.text.contains("医术"),"根骨也只显示自身技能")
	await _shot("ZenithRoots")
	await _click("SkillBack")
	var original := _game.growth.root
	_game.growth.root = "tianshi"
	await _click("Roots")
	check(stars._details.text.contains("天市垣") and not stars._details.text.contains("擅长") and not stars._details.text.contains("交易"),"天市垣不列空白擅长项")
	_game.growth.root = original
	await _click("SkillBack")
	await _tap(KEY_E)
	await _settled()
	check(stars._front()==1,"跳到玄武")
	await _shot("ZenithNorth")
	await _click("Skill_教练")
	await _settled()
	check(_game.effective("教练")==2 and _book._skill=="教练" and stars._level.text.contains("自身 0 级") and not stars._details.text.contains("同行"),"兼修只显示自身")
	await _shot("ZenithOwn")
	await _click("Guardian_2")
	await _settled()
	check(stars._front()==2,"点按白虎")
	await _shot("ZenithWest")
	await _tap(KEY_E)
	await _settled()
	check(stars._front()==3,"跳到朱雀")
	await _shot("ZenithSouth")
	await _click("Guardian_0")
	await _settled()
	check(stars._display=="盾防","四象闭合")
	for id: String in all:
		check(initial[id].distance_to(stars._points[id])<.02,"整圈投影无接缝 "+id)
	for i in 5:
		await _tap(KEY_LEFT)
	await _settled()
	check(stars._display=="识人","连续左转五格")
	Ink.reduced_motion = true
	await _click("Guardian_0")
	await _drag(-14)
	await _release(-14)
	check(stars._display=="盾防" and _book._skill=="","星位上短拖不误点")
	await _drag(-99)
	stars.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	await _frames(2)
	await _release(-99)
	check(stars._display=="武器掌握" and not stars._holding,"拖动途中失焦归位 "+stars._display+" / "+str(stars._yaw))
	await _tap(KEY_LEFT)
	for i in all.size():
		var key := stars._display
		await _click("Star_"+key)
		check(_book._skill==key and key in all,"实点星位 "+key)
		_check_layout()
		await _click("Skill_"+key)
		check(_book._skill==key,"实点技能名 "+key)
		await _tap(KEY_RIGHT)
	check(stars._display=="盾防","按键完整一周 "+stars._display+" / "+str(stars._yaw))
	await _tap(KEY_ENTER)
	check(_book._skill=="盾防","回车近看")
	for wh in [Vector2i(1680,720),Vector2i(1024,768)]:
		root.size = wh
		await _frames(5)
		_check_layout()
		check(_book._skill=="盾防" and _book._sky.size.is_equal_approx(_book._root.size),"窗口缩放保留选择")
		await _shot("Zenith"+str(wh.x))
		await _click("SkyNext")
		await _click("Skill_武器掌握")
		check(_book._skill=="武器掌握","缩放后点技能")
		await _tap(KEY_LEFT)
		await _click("Star_盾防")
	await _click("OpenMastery")
	await create_timer(.22).timeout
	check(is_instance_valid(_book._arms) and not is_instance_valid(_book._stars),"兵器星图单独浏览")
	if is_instance_valid(_book._arms):
		for k: String in Growth.Mastery.KEYS:
			await _click("Mastery_"+k)
			check(_book._arms.selected==k and _book._arms._progress.text.contains("熟练度"),"实点熟练度 "+k)
			var detail := _book._arms._detail
			check(detail.get_visible_line_count()==detail.get_line_count() and detail.get_minimum_size().x<=detail.size.x,"效果完整 "+k)
		await _tap(KEY_RIGHT)
		check(_book._arms.selected=="side","七类首尾相接")
		await _click("Mastery_pole")
		root.size = Vector2i(1280,720)
		await _frames(8)
		check(_book._arms.selected=="pole" and _book._arms._detail.text.contains("长矛"),"重排时保留长杆")
		await _shot("MasteryPole")
		await _click("Mastery_bow")
		await _shot("MasteryBow")
		await _mouse(MOUSE_BUTTON_RIGHT,Vector2(701,328))
		check(_book._skill=="盾防" and is_instance_valid(_book._stars),"返回原星位")
		await _click("OpenMastery")
		await _click("BackToStars")
		check(is_instance_valid(_book._stars) and _book._skill=="盾防","按钮返回星宿")
	var dismissed := []
	_book.dismissed.connect(func(): dismissed.append(true))
	await _tap(KEY_TAB)
	await _click("Close")
	check(dismissed.size()==2,"Tab 与返回各触发一次")
	_book._enter("post")
	check(_book._header.z_index==header_layer,"离开星空时还原标题层级")
	check(not _book._sky.visible and not _book._expanded and sections.back()=="town" and _book._nav.visible,"恢复城务布局")
	check(_game.growth.snapshot()==before and equipped==_game.gear.snapshot(),"浏览不改变历练或装备")
	Ink.reduced_motion = false
	print("[环视] 核对 ",_checks," 项，失败 ",_errors)
	quit(0 if _errors==0 else 1)


func _check_layout() -> void:
	var stars := _book._stars
	var body := _book._body
	var desc := body.get_node("LedgerDescription") as Label
	check(desc.position.y>560 and desc.get_visible_line_count()==desc.get_line_count(),"底部说明完整")
	check(is_equal_approx(desc.position.x+.5*desc.size.x,.5*body.size.x),"说明居中")
	check(body.get_node("Roots").position.y<60 and body.get_node("Guardian_2").position.y<60,"根骨、属性在上方")
	for controls: Dictionary in [stars._labels,stars._buttons]:
		var occupied: Array[Rect2] = []
		for b: Button in controls.values():
			if not b.visible or b.mouse_filter!=Control.MOUSE_FILTER_STOP:
				continue
			var area := b.get_global_rect()
			check(not occupied.any(func(prior: Rect2):return area.intersects(prior)), "无重叠 "+str(b.name))
			occupied.append(area)
		check(occupied.size()>=5,"可以同时看见相邻项")
	for key: String in Growth.PARTY:
		check(not desc.text.contains(key),"无队伍说明 "+key)


func _settled() -> void:
	var until := Time.get_ticks_msec()+2600
	while _book._stars.is_processing() and Time.get_ticks_msec()<until:
		await process_frame
	check(not _book._stars.is_processing(),"停稳后不再刷新")


func _drag(offset: float) -> void:
	var at := Vector2(640,286)
	var b := InputEventMouseButton.new()
	b.position = at
	b.global_position = at
	b.button_index = MOUSE_BUTTON_LEFT
	b.button_mask = MOUSE_BUTTON_MASK_LEFT
	b.pressed = true
	Input.parse_input_event(b)
	await _frames(2)
	for i in range(1,7):
		var m := InputEventMouseMotion.new()
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		m.position = at + Vector2(offset*i/6,0)
		m.global_position = m.position
		m.relative = Vector2(offset/6,0)
		Input.parse_input_event(m)
		await _frames(2)


func _release(offset: float) -> void:
	var b := InputEventMouseButton.new()
	b.position = Vector2(640+offset,286)
	b.global_position = b.position
	b.button_index = MOUSE_BUTTON_LEFT
	b.pressed = false
	Input.parse_input_event(b)
	await _frames(2)
