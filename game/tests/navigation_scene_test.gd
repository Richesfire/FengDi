extends "res://tests/campaign_scene_test.gd"
## Tab 四向、城镇边界和菜单间输入隔离。必须用临时新局。
var _horse: CharacterBody3D


func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)
	await _frames(2)


func _press_mouse(button: MouseButton, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = down
	e.position = root.size * 0.5
	Input.parse_input_event(e)
	await _frames(2)


func _move(change: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.relative = change
	Input.parse_input_event(e)
	await _frames(2)


func _wheel(index: int, heading := "") -> void:
	var facing := Vector2(_hero.cam_yaw, _hero.cam_pitch)
	await _key(KEY_TAB,true)
	await create_timer(0.39).timeout
	check(_world.tab_held and _world.tab_cross.is_visible_in_tree() and _hero.world_ui_blocked, "长按显示轮盘")
	if index >= 0:
		await _move([Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT][index] * 120.0)
	check(_world.tab_sel == index and _world.tab_cross.selected == index, "选中方向 " + str(index))
	check(facing.is_equal_approx(Vector2(_hero.cam_yaw,_hero.cam_pitch)), "轮盘不会带偏镜头")
	await create_timer(0.15).timeout
	if heading != "":
		await _shot(heading)
	await _key(KEY_TAB,false)
	check(not _world.tab_held and not _hero.riding and not _hero.is_mounting, "松手收轮盘，不误交互")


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
	check(_game.money.gold == 1000 and _hero.loadout.shield and _hero.loadout.single() and _game.gear.worn("qin_body_t2"), "军户开局轻甲剑盾和一千钱")
	var saved := _game.gear.snapshot()
	var town := _ctl.town_menu
	check(town.is_visible_in_tree() and town.place_id == "xianyang" and town.position.y < root.size.y*0.2, "咸阳左上角箭头标签")
	check(town.kind == "都城" and town.affiliation == "秦　·　内史" and town.width_m == 3000, "咸阳层级、辖属和实际城宽")
	await _shot("MilitaryStart")
	await _key(KEY_TAB,true)
	await _frames(1)
	check(not town.expanded and not _world.tab_held, "按下 Tab 不抢先打开城镇")
	await _tap(KEY_ESCAPE)
	await _key(KEY_TAB,false)
	check(not town.expanded and not _world.pause_menu.visible, "短按途中撤销")
	await _wheel(-1,"Wheel")
	check(not paused and not _hero.world_ui_blocked and not _world.map_open and not _world.sheet_open and not _book.visible, "不选直接松开")
	await _wheel(0,"WheelSkills")
	check(_book.visible and _book.page == "study" and paused, "向上技能")
	check(_book.section=="skills" and not _book._buttons.has("market"), "技能页独立分组")
	await _click("Skill_盾防")
	check(_book._skill=="盾防", "盾防历练说明")
	await _shot("Skills")
	await _click("Tab_party")
	check(_book._body.has_node("Skill_医术") and not _book._body.has_node("Skill_盾防"), "队伍技能筛选")
	await _tap(KEY_TAB)
	await _wheel(3,"WheelItems")
	check(_book.visible and _book.page == "bag" and paused, "向左物品")
	check(_book.section=="items" and not _book._buttons.has("inn"), "物品页独立分组")
	await _click("Tab_worn")
	check(_book._items.size()==3,"军户的三件随身装备")
	await _shot("Items")
	await _tap(KEY_RIGHT)
	check(_book.page=="bag" and _book._tab_key=="bag" and _book.section=="items" and not _book._buttons.has("supplies"),"物品只在随身行囊和穿戴间切换")
	await _tap(KEY_ESCAPE)
	await _wheel(1,"WheelInfo")
	check(_world.sheet_open and _world.sheet_panel.page == "char", "向右信息")
	await _shot("Info")
	await _click("Info_troops",_world.sheet_panel)
	check(_world.army_sheet.is_visible_in_tree(), "鼠标切部队")
	check(not _world.sheet_panel._wagon.is_visible_in_tree() and not _world.sheet_panel.has_method("open_wagon"), "没马车不显示辎重入口")
	await _tap(KEY_ENTER)
	check(not _world.sheet_panel.cargo.visible, "没马车不能用键盘打开辎重")
	await _shot("PartyNoWagon")
	await _tap(KEY_RIGHT)
	check(_world.sheet_panel.page == "people" and _world.sheet_panel._rows.get_child_count() == 0, "没有虚构的故交")
	await _tap(KEY_RIGHT)
	check(_world.sheet_panel.page == "route" and _world.sheet_panel._labels.place.text == "咸阳", "行程显示当前城镇")
	await _shot("Route")
	await _tap(KEY_TAB)
	await _wheel(2,"WheelMap")
	check(_world.map_open and _hero.world_ui_blocked and not town.visible, "向下地图")
	await _mouse(MOUSE_BUTTON_WHEEL_UP,Vector2(600,350))
	await _tap(KEY_X)
	check(_game.gear.snapshot() == saved, "地图滚轮与快捷键不改装备")
	await _tap(KEY_TAB)
	check(not _world.map_open and not _hero.world_ui_blocked and not _hero.riding, "Tab 关闭地图不误上马")
	await _key(KEY_TAB,true)
	await create_timer(0.34).timeout
	await _tap(KEY_RIGHT)
	check(_world.tab_sel == 1,"方向键辅助选择")
	await _tap(KEY_ESCAPE)
	await _key(KEY_TAB,false)
	check(not _world.sheet_open and not _hero.world_ui_blocked and not _world.pause_menu.visible and not _hero.riding, "Esc 撤销轮盘不误暂停")
	await _key(KEY_TAB,true)
	await create_timer(0.34).timeout
	await _press_mouse(MOUSE_BUTTON_RIGHT,true)
	await _press_mouse(MOUSE_BUTTON_RIGHT,false)
	await _key(KEY_TAB,false)
	check(not _world.tab_held and not _hero.is_blocking and not _hero.riding, "右键取消")
	await _hold_checks()
	await _town_checks()
	await _town_layout_checks()
	print("[导航] 核对 ",_checks," 项，失败 ",_errors)
	print("[导航] ", "PASS" if _errors == 0 else "FAIL")
	quit(0 if _errors == 0 else 1)


func _hold_checks() -> void:
	await _key(KEY_F,true)
	await _tap(KEY_M)
	await _key(KEY_F,false)
	check(_world.map_open and not _hero.riding and not _hero.is_mounting and not _world._short_interact, "未达到长按时开地图，松 F 不上马")
	await _tap(KEY_M)
	for code: Key in [KEY_M, KEY_P, KEY_ESCAPE]:
		for button: MouseButton in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
			await _press_mouse(button,true)
			check(_hero.is_charging if button==MOUSE_BUTTON_LEFT else _hero.is_blocking,"进入攻防准备")
			var before: int = _hero.attack_gen
			await _tap(code)
			check(_world.map_open if code==KEY_M else _world.sheet_open if code==KEY_P else _world.pause_menu.visible,"打开目标界面 " + str(code))
			await _press_mouse(button,false)
			await _tap(code)
			await create_timer(0.46).timeout
			check(not _hero.lmb_held and _hero.kit_ready() and _hero.weapon_hitbox.disabled and _hero.attack_gen==before, "菜单松手不继续出招")
	await _key(KEY_QUOTELEFT,true)
	await _tap(KEY_M)
	await _key(KEY_QUOTELEFT,false)
	await _tap(KEY_M)
	check(not _hero.is_holding_cam and not _hero.world_ui_blocked,"开图释放自由观察")


func _town_checks() -> void:
	var town := _ctl.town_menu
	await _tap(KEY_TAB)
	await create_timer(0.56).timeout
	check(town.expanded and not _book.visible and not _hero.is_processing_input() and not paused, "城务展开保留街景")
	for person in _world.recruit_street.people.values():
		check(not person.label.visible,"菜单内不重现街头标签")
	check(not _world.city_hint.visible and town._tip.text.contains("按 F 交谈"), "城务内只给一处募兵指引")
	check(town._choices.get_global_rect().end.y <= root.size.y and town.position.x == 0, "菜单完整落在屏内")
	check(town.OPTIONS.size() == 5 and not town.has_node("Town_supplies") and not "supplies" in _book.TOWN, "城镇没有辎重")
	await _tap(KEY_6)
	check(town.expanded and not _book.visible, "原有第六项不会误触")
	await _shot("TownMilitary")
	await _tap(KEY_DOWN)
	await _tap(KEY_ENTER)
	check(_book.visible and _book.page=="forge" and not town.expanded,"回车进入铁匠铺")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_TAB)
	for i in range(10):
		await _tap(KEY_0+i)
		check(town.expanded and not _book.visible and not town.in_market,"数字键不选城务")
	await _tap(KEY_ENTER)
	check(town.in_market and not _book.visible,"市集有二级菜单")
	await _tap(KEY_ESCAPE)
	check(not town.in_market and town.expanded,"返回一级")
	await _tap(KEY_ESCAPE)
	for key in ["army","inn","post"]:
		await _town_option(key)
		check(_book.visible and _book.page==key and _book._buttons.is_empty(),"独立城务 "+key)
		await _tap(KEY_ESCAPE)
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	check(not town.expanded and _hero.is_processing_input() and not _hero.world_ui_blocked, "第二次 Tab 收起")
	var gear_before := _game.gear.snapshot()
	await _tap(KEY_TAB)
	await _tap(KEY_X)
	await _mouse(MOUSE_BUTTON_WHEEL_UP,Vector2(760,315))
	check(town.expanded and town._cursor == town.OPTIONS.size()-1 and _game.gear.snapshot() == gear_before, "城务内滚轮回绕且不切换装备")
	await _mouse(MOUSE_BUTTON_RIGHT,Vector2(760,315))
	check(not town.expanded and not _hero.is_blocking and not _hero.world_ui_blocked, "右键关闭城务")
	await _key(KEY_F,true)
	await _tap(KEY_TAB)
	await _key(KEY_F,false)
	check(town.expanded and not _world.tab_held and not _hero.riding and not _hero.is_mounting, "短按 F 未松开时 Tab 打开城务不误上马")
	await _tap(KEY_ESCAPE)
	check(not _world.pause_menu.visible and not town.expanded and not _hero.world_ui_blocked, "Esc 只关城务")
	await _tap(KEY_TAB)
	await _mouse(MOUSE_BUTTON_LEFT,Vector2(760,315))
	check(not town.expanded and not _hero.is_charging and not _hero.lmb_held, "点空白处关闭城务不出招")
	var save_pos := _hero.global_position
	var place := _world.recruit_street.place
	var outside: Vector3 = place.center + Vector3(float(place.half)+12.0,0,0)
	outside.y = _world._street_ground(outside.x,outside.z) + 0.15
	await _tap(KEY_TAB)
	_hero.global_position = outside
	await _frames(6)
	check(not town.visible and not town.expanded and _hero.is_processing_input() and not _hero.world_ui_blocked, "越过实际城界自动收签")
	await _tap(KEY_TAB)
	check(not town.expanded and not _book.visible and not paused, "城外不办理城务")
	_hero.global_position = save_pos
	await _frames(8)
	check(town.visible and not town.expanded and town.town_name=="咸阳", "回城恢复标签")


func _town_layout_checks() -> void:
	# 独立标签只检查全表文字边界，不移动角色，也不影响城务上下文。
	var sample := Controller.TownMenu.new()
	_world.ui_layer.add_child(sample)
	var font := sample.get_theme_default_font()
	var count := 0
	var widest := 0.0
	var missed := []
	for place: Dictionary in _game.region._places.values():
		var label: String = place.name
		var width := font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,21).x
		if width <= 126.0:
			continue
		sample.mark(place, false, 64)
		for line in sample._ribbon_name.split("\n"):
			var actual := font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,sample._ribbon_size).x
			widest = maxf(widest,actual)
			if actual > sample._edge - 168.0 and missed.size() < 4:
				missed.append(label)
		count += 1
	check(count > 0 and missed.is_empty(), "外域长地名完整显示 " + str(missed))
	print("[导航] 全表 ", _game.region._places.size(), " 个聚落，长地名 ",count," 个，最长行 ",widest," / 126")
	sample.queue_free()
	await _frames()
