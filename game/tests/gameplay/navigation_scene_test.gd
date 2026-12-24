extends "res://tests/gameplay/campaign_scene_test.gd"
## Tab 四向、城镇边界和菜单间输入隔离。必须用临时新局。
const Bindings := preload("res://scripts/input/bindings.gd")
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


func _open_wheel() -> void:
	# 实际手势用单调时钟计时。固定渲染帧率测试可能在 230 毫秒内跑完数十帧游戏时间。
	await _key(KEY_TAB,true)
	var limit := Time.get_ticks_msec() + 390
	while not _world.tab_held and Time.get_ticks_msec() < limit:
		await process_frame
	await _frames(2)


func _wheel(index: int, heading := "") -> void:
	var facing := Vector2(_hero.cam_yaw, _hero.cam_pitch)
	await _open_wheel()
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


func _tab_boundaries() -> void:
	var gesture := preload("res://scripts/input/tab_gesture.gd").new()
	var results: Array = []
	gesture.tapped.connect(func(): results.append("town"))
	gesture.opened.connect(func(): results.append("wheel"))
	gesture.closed.connect(func(choice: int): results.append(choice))
	var release := InputEventKey.new()
	release.keycode = KEY_TAB
	gesture.press(0)
	gesture.tick(229, true)
	check(gesture.handle(release, 229) and results == ["town"], "229 毫秒只短按一次")
	gesture.press(300)
	gesture.tick(530, true)
	check(gesture.active and results == ["town", "wheel"], "230 毫秒打开轮盘")
	var move := InputEventMouseMotion.new()
	move.relative = Vector2(4, 0)
	gesture.handle(move, 531)
	check(gesture.selected == -1, "轻微抖动不选中")
	move.relative = Vector2(0, -80)
	gesture.handle(move, 532)
	move.relative = Vector2(60, -16)
	gesture.handle(move, 533)
	check(gesture.selected == 0, "对角线不改变选择")
	gesture.handle(release, 534)
	check(not gesture.active and gesture.selected == -1 and results == ["town", "wheel", 0], "一次手势只有一个落点")
	gesture.press(600)
	gesture.tick(601, false)
	check(not gesture.handle(release, 602) and results.size() == 3, "按住时界面切换会取消")
	gesture.press(700)
	gesture.handle(release, 940)
	check(not gesture.pending and results.size() == 3, "掉帧越过长按阈值不误开城务")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not (args.has("--start") and args.has("--fresh") and args.has("--choose-origin")):
		quit(2)
		return
	_tab_boundaries()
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
	# 新局退出加载层时，视口还要结算一次出身面板的尺寸和焦点。
	await _frames(6)
	if not await _click("Origin1",_world.recruit_dialog) or not await _click("ConfirmOrigin",_world.recruit_dialog):
		quit(1)
		return
	await create_timer(0.9).timeout
	check(_game.money.gold == 1000 and _game.gear.active_set=="civil" and _game.gear.worn("qin_body_t1") and _hero.loadout.current_id=="", "军户入城穿布衣，盘缠一千钱")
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
	var source := root.get_camera_3d()
	if not check(is_instance_valid(source),"默认视口有实景相机"):
		quit(1)
		return
	await _wheel(0,"WheelSkills")
	check(_book.visible and _book.page=="study" and paused,"向上天赋")
	await _camera_enter(true,source)
	await _talent_checks()
	await _tap(KEY_TAB)
	_clean_view(source)
	await _wheel(3,"WheelItems")
	check(_book.visible and _book.page=="bag" and paused,"向左物品")
	await _inventory_checks()
	await _tap(KEY_ESCAPE)
	await _wheel(1,"WheelInfo")
	check(_world.sheet_open and _world.sheet_panel.page == "forces", "向右信息")
	await _shot("Info")
	await _click("Info_troops",_world.sheet_panel)
	check(_world.army_sheet.is_visible_in_tree(), "鼠标切部队")
	check(not _world.sheet_panel._wagon.is_visible_in_tree() and not _world.sheet_panel.has_method("open_wagon"), "没马车不显示辎重入口")
	await _tap(KEY_ENTER)
	check(not _world.sheet_panel.cargo.visible, "没马车不能用键盘打开辎重")
	await _shot("PartyNoWagon")
	await _team_checks()
	await _tap(KEY_RIGHT)
	await _click("Info_people",_world.sheet_panel)
	check(_world.sheet_panel.page == "people" and _world.sheet_panel._rows.get_child_count() == 0, "没有虚构的故交")
	await _click("Info_lore",_world.sheet_panel)
	await _click("Info_route",_world.sheet_panel)
	check(_world.sheet_panel.page == "route" and _world.sheet_panel._labels.place.text == "咸阳", "行程显示当前城镇")
	await _shot("Route")
	await _tap(KEY_TAB)
	await _wheel(2,"WheelMap")
	check(_world.map_open and _hero.world_ui_blocked and not town.visible, "向下地图")
	await _camera_enter(false,source)
	await _shot("Map")
	await _atlas_checks()
	await _mouse(MOUSE_BUTTON_WHEEL_UP,Vector2(600,350))
	await _tap(KEY_BACKSLASH)
	check(_game.gear.snapshot() == saved, "地图滚轮与快捷键不改装备")
	await _tap(KEY_TAB)
	check(not _world.map_open and not _hero.world_ui_blocked and not _hero.riding, "Tab 关闭地图不误上马")
	await _open_wheel()
	await _tap(KEY_RIGHT)
	check(_world.tab_sel == 1,"方向键辅助选择")
	await _tap(KEY_ESCAPE)
	await _key(KEY_TAB,false)
	check(not _world.sheet_open and not _hero.world_ui_blocked and not _world.pause_menu.visible and not _hero.riding, "Esc 撤销轮盘不误暂停")
	await _open_wheel()
	await _press_mouse(MOUSE_BUTTON_RIGHT,true)
	await _press_mouse(MOUSE_BUTTON_RIGHT,false)
	await _key(KEY_TAB,false)
	check(not _world.tab_held and not _hero.is_blocking and not _hero.riding, "右键取消")
	await _open_wheel()
	await _move(Vector2.LEFT * 80)
	_world.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _key(KEY_TAB,false)
	check(not _world.tab_held and not _hero.world_ui_blocked and not _book.visible and not _world.look_locked, "失焦取消轮盘并归还操作")
	await _hold_checks()
	await _town_checks()
	await _town_layout_checks()
	print("[导航] 核对 ",_checks," 项，失败 ",_errors)
	print("[导航] ", "PASS" if _errors == 0 else "FAIL")
	quit(0 if _errors == 0 else 1)


func _atlas_checks() -> void:
	var atlas := _world.atlas
	var ui := atlas.toolbar
	var posts := atlas.marks
	check(not atlas.city_panel.visible and posts.active.is_empty(),"开图只看当前位置")
	var hot := InputEventKey.new()
	hot.keycode=KEY_F
	hot.physical_keycode=KEY_F
	hot.ctrl_pressed=true
	hot.pressed=true
	Input.parse_input_event(hot)
	await _frames(2)
	hot = hot.duplicate()
	hot.pressed=false
	Input.parse_input_event(hot)
	await _frames(20)
	check(ui.query.has_focus() and ui.drawer.visible,"组合键打开寻地")
	await _tap(KEY_M)
	check(_world.map_open,"编辑地名时不触发收图")
	ui.query.text="洛阳"
	ui.refresh()
	if not check(ui.rows.size()>0 and ui.rows[0].name=="雒阳","按常用字找到古地名"):
		ui.fold()
		return
	var id: String = ui.rows[0].id
	await _click("Result0",ui)
	await _frames(25)
	check(atlas.destination.selected.get("id")==id and not atlas.destination._route_blocked,"选择真实聚落与行程")
	await _shot("AtlasPlace")
	await _click("Save",atlas.city_panel)
	await _click("Guide",atlas.city_panel)
	check(posts.saved.size()==1 and posts.active.get("id")==id,"收藏和导航相互独立")
	var copy := preload("res://scripts/ui/map/march_marks.gd").new()
	copy.restore(JSON.parse_string(JSON.stringify(_world._save_snapshot().cartography,"",true,true)))
	check(copy.saved==posts.saved and copy.active==posts.active,"单独读回本战役的地标和目标")
	copy.restore({"marks":[3,null,{"x":310.0,"y":1.0}],"active":true})
	check(copy.saved.is_empty() and copy.active.is_empty(),"不合法的坐标和类型被隔离")
	copy.restore({})
	check(copy.active.is_empty(),"旧档不带入别的战役目标")
	await _click("地标",ui)
	check(ui.rows.size()==1,"地标可回访")
	await _click("势力",ui)
	await _frames(20)
	check(ui.rows.size()==_game.war.states.size() and ui.political,"势力名册来自当前战役")
	await _shot("AtlasStates")
	await _click("山川",ui)
	await _click("归位",ui)
	await _frames(25)
	check(not atlas.city_panel.visible and not ui.drawer.visible and atlas.map_center.distance_to(atlas.destination.origin)<.001,"归位并收拢地志")
	await _shot("AtlasTrail")
	if not _shots.is_empty() and DisplayServer.get_name()!="headless":
		atlas._zoom_at(210.,Vector2(root.size)*.5)
		var detail_start := Time.get_ticks_msec()
		while Time.get_ticks_msec()-detail_start<9000:
			await process_frame
			if atlas.relief._fade>=.999:break
		print("[舆图] 近景等待 ",Time.get_ticks_msec()-detail_start,"ms，融合 ",atlas.relief._fade,"，可见 ",atlas._settle_vis.size(),"，倍率 ",atlas.map_zoom,"，任务 ",atlas.relief._job,"，稳定 ",atlas.relief._quiet)
		check(atlas.relief._fade>=.99 and not atlas._settle_vis.is_empty(),"高倍图完成实景高程采样并保留近处聚落")
		await _shot("AtlasClose")
		atlas._zoom_at(16.,Vector2(root.size)*.5)
		await _frames(4)
	await _tap(KEY_TAB)
	await _frames(4)
	check(not _world.map_open and _world.hud.hud_minimap.goal.length()>1000,"导航送到野外小地图")
	var mini := _world.hud.hud_minimap
	var heading := Vector2.UP.rotated(-mini._yaw)
	var far_point := mini.project_offset(heading*mini._span)
	var near_point := mini.project_offset(-heading*mini._span)
	check(absf(far_point.x-mini.CENTER.x)<.01 and far_point.y<mini.CENTER.y,"镜头朝向始终投到前方")
	check(far_point.distance_to(mini.CENTER)<near_point.distance_to(mini.CENTER),"倾斜投影近大远小")
	check(((mini.project_offset(mini.goal)-mini.CENTER)/mini.RADII).length()<=1.001,"远处目标留在边缘")
	check(mini._opacity(mini.CENTER)==1 and mini._opacity(mini.CENTER+mini.RADII*Vector2.RIGHT)==0,"图记边缘透明")
	await _shot("FieldTrail")
	await _tap(KEY_M)
	await _frames(45)
	await _tap(KEY_DELETE)
	check(not atlas.has_pin and posts.saved.size()==1,"撤旗保留收藏")
	var point := Vector2(root.size)*Vector2(.56,.64)
	await _mouse(MOUSE_BUTTON_RIGHT,point)
	check(atlas.has_pin and atlas._lonlat_to_screen_off(atlas.pin_ll,0).distance_to(point)<1,"右键标记与投影一致")
	posts.restore({})
	atlas.destination._fold()
	ui.fold()
	atlas.map_zoom=16.0
	atlas._redraw()
	await _frames(3)


func _camera_enter(sky: bool, source: Camera3D) -> void:
	# 逐帧采样当前视口。只看到最终界面或只改角色变量，都不能算镜头移动。
	var orbit := _world._wheel_camera
	var layer: CanvasItem = _book._root if sky else _world.atlas.map_root
	var label := "仰望" if sky else "俯视"
	var mode := &"sky" if sky else &"map"
	if not check(is_instance_valid(source) and orbit.mode==mode and is_instance_valid(orbit.lens),label+"启动独立入场镜头"):
		return
	var origin := source.global_transform
	var facing := Vector2(_hero.cam_yaw,_hero.cam_pitch)
	var current := true
	var turning := false
	var blending := false
	var near_opaque := false
	var was_dark := layer.modulate.a<.1
	var landscape := true
	var fade := 0.0
	var monotone := true
	var snapshot := not _shots.is_empty() and DisplayServer.get_name()!="headless"
	var highest := 0.0
	var pitch := -origin.basis.z.y
	var limit := Time.get_ticks_msec()+5000
	while orbit.mode==mode and is_instance_valid(orbit.lens) and Time.get_ticks_msec()<limit:
		var lens := orbit.lens
		current = current and lens!=source and lens==root.get_camera_3d()
		var up := -lens.global_basis.z.y
		var rise := lens.global_position.y-origin.origin.y
		highest = maxf(highest,rise)
		pitch = maxf(pitch,up) if sky else minf(pitch,up)
		var alpha := layer.modulate.a
		monotone = monotone and alpha+.001>=fade and alpha<=1.001
		fade = alpha
		if not sky and alpha<.98:
			landscape = landscape and _world.terrain.visible and _world._map_world.is_empty()
		if sky:
			turning = turning or (up>.1 and up<.95 and rise>.03 and rise<1.0)
		else:
			turning = turning or (up<-.45 and up>-.99 and rise>1.0 and rise<110.0)
		if alpha>.04 and alpha<.96:
			blending = true
		near_opaque = near_opaque or alpha>.85
		# 此处不能用 _shot 预等四帧，低帧率时那会直接错过中间姿态。
		if snapshot and (up>.41 if sky else rise>19.0):
			snapshot = false
			await RenderingServer.frame_post_draw
			var file := "FengDi-EnteringSky.png" if sky else "FengDi-EnteringMap.png"
			check(root.get_texture().get_image().save_png(_shots.path_join(file))==OK,"实拍"+label+"过渡")
		await process_frame
	check(current and turning and (pitch>.93 and highest<1.0 if sky else pitch<-.96 and highest>82.0),label+"有真实中间姿态和目标高度")
	check(was_dark and blending and near_opaque and monotone,label+"从实景渐显至界面")
	check(facing.is_equal_approx(Vector2(_hero.cam_yaw,_hero.cam_pitch)),label+"不改变角色视角")
	check(orbit.mode==&"" and orbit.lens==null and root.get_camera_3d()==source and is_equal_approx(layer.modulate.a,1.0),label+"完成归还相机与透明度")
	if not sky:
		check(landscape and not _world.terrain.visible and _world._map_world.has(_world.terrain),"地图遮满后才隐藏原来可见的地形")
	print("[导航] ",label," 最高 ",highest," 米，视线 Y ",pitch,"，最后采样不透明度 ",fade)


func _clean_view(source: Camera3D) -> void:
	var orbit := _world._wheel_camera
	check(orbit.lens==null and orbit.mode==&"" and root.get_camera_3d()==source and not _world.has_node("WheelCamera"),"入场镜头与临时节点均已释放")
	check(_world.terrain.visible and _world._map_world.is_empty() and _world._map_hidden.is_empty() and _world._map_hud.is_empty(),"地形和 HUD 恢复")
	for layer: CanvasItem in [_book._root,_world.atlas.map_root,_world.atlas.map_view,_world.atlas.map_hydro,_world.atlas.map_backdrop,_world.atlas.city_panel]:
		if layer!=null:
			check(is_equal_approx(layer.modulate.a,1.0),"入场层透明度复位 "+str(layer.name))
	check(not paused and not _book.visible and not _world.map_open and not _world.sheet_open and _hero.is_processing_input() and not _hero.world_ui_blocked,"恢复到角色操作")


func _transition_checks(source:Camera3D) -> void:
	# 点击与按键走和玩家相同的事件链，取消后再等超过原本时长，识别迟到的结束回调。
	await _wheel(0)
	check(_world._wheel_camera.mode==&"sky" and _book._root.modulate.a<1.0,"星空打开途中")
	await _tap(KEY_J)
	check(_book.visible and _book.page=="post" and _book.section=="town" and not _book._sky.visible and _world._wheel_camera.lens==null and _book._root.modulate.a==1.0,"仰望中按 J 切进驿站并立即复位")
	await _tap(KEY_J)
	await _tap(KEY_C)
	check(_world._wheel_camera.mode==&"sky","再次打开仍有镜头动作")
	await _tap(KEY_ESCAPE)
	await _frames(2)
	_clean_view(source)
	await _wheel(2)
	check(_world._wheel_camera.mode==&"map" and _world.atlas.map_root.modulate.a<1.0,"开图途中")
	await _tap(KEY_TAB)
	await create_timer(.76).timeout
	_clean_view(source)
	var reduced := Book.Palace.reduced_motion
	Book.Palace.reduced_motion=true
	await _wheel(0)
	check(_book.visible and _book.page=="study" and _book._sky.is_visible_in_tree() and _book._root.modulate.a==1.0 and root.get_camera_3d()==source and _world._wheel_camera.lens==null,"减弱动效时星空立即到位")
	await _tap(KEY_I)
	check(_book.page=="bag" and _book.section=="items" and not _book._sky.visible and _all_slots(),"天赋到行囊不残留星图")
	await _tap(KEY_C)
	check(_book.page=="study" and _book._stars._display=="盾防" and _book._slots.is_empty(),"行囊到天赋重置星环")
	await _tap(KEY_ESCAPE)
	await _wheel(2)
	check(_world.map_open and _world.atlas.map_root.modulate.a==1.0 and not _world.terrain.visible and root.get_camera_3d()==source and _world._wheel_camera.lens==null,"减弱动效时地图立即遮满实景")
	await _tap(KEY_TAB)
	Book.Palace.reduced_motion=reduced
	_clean_view(source)


func _talent_checks() -> void:
	var stars := _book._stars
	if not check(is_instance_valid(stars) and stars.is_visible_in_tree() and _book._sky.is_visible_in_tree() and _book._buttons.is_empty(),"天赋星环独立展示"):
		return
	var personal := Book.Growth.PERSONAL+Book.Growth.MIXED
	check(stars._ring.size()==18 and stars._display=="盾防" and personal.all(func(k):return stars._ring.has(k)),"十六项个人技能和两项兼修在星环")
	for key: String in Book.Growth.PARTY:
		check(not stars._ring.has(key) and not _book._body.has_node("Star_"+key) and not _book._body.has_node("Skill_"+key),"天赋不显示队伍专属 "+key)
	await _click("Star_盾防")
	await create_timer(.47).timeout
	check(_book._skill=="盾防" and stars._zoom>.95 and stars._details.text.contains("格挡"),"点星近看盾防历练")
	await _shot("Skills")
	await _mouse(MOUSE_BUTTON_RIGHT,Vector2(744,330))
	await create_timer(.45).timeout
	check(_book.visible and paused and _book._skill=="" and stars._zoom<.05 and not _hero.is_blocking,"右键退出近看，留在星环")
	await _tap(KEY_RIGHT)
	await create_timer(.42).timeout
	check(stars._display=="武器掌握" and _book._skill=="","方向键转动星环")
	await _click("Guardian_0")
	await create_timer(.41).timeout
	check(stars._display=="盾防","点青龙回到盾防")


func _all_slots() -> bool:
	var keys := Book.Gear.Equip.SLOTS.duplicate()
	if not _hero.riding:
		keys.erase("马甲")
	return _book._slots.size()==keys.size() and _book._slots.has_all(keys)


func _inventory_checks() -> void:
	await create_timer(.25).timeout
	await _click("Outfit_war")
	if not check(_book.page=="bag" and _book._items.is_empty() and _book._gear.carried().size()==3 and _all_slots() and _game.gear.barding().is_empty() and is_instance_valid(_book._preview),"军户战装三件，步行无马甲格"):
		return
	var original := _game.gear.snapshot()
	var middle := _book._preview.get_global_rect().get_center().x
	var edge := _book._list.get_global_rect().end.x
	var slots: Array[Rect2] = []
	for key: String in Book.Gear.Equip.SLOTS:
		if key=="马甲" and not _hero.riding:
			continue
		var tile: Button = _book._slots.get(key)
		if not check(is_instance_valid(tile) and tile.is_visible_in_tree(),"同屏格位 "+key):
			continue
		var rect := tile.get_global_rect()
		var flank := rect.position.x>middle if key.begins_with("武") or key=="马甲" else rect.end.x<middle
		check(flank and rect.position.x>edge and Rect2(Vector2.ZERO,root.size).encloses(rect) and not slots.any(func(other:Rect2):return other.intersects(rect)),"人物两侧格位无重叠 "+key)
		slots.append(rect)
	await _shot("Items")
	await _tap(KEY_RIGHT)
	check(_book._filter=="weapon" and _book._items.is_empty() and _all_slots(),"方向键转入空分类仍能看人物格位")
	await _click("SlotBody")
	check(_book.selected=="qin_body_t2" and not _book._items.has("qin_body_t2") and _book._slots["身"].get_meta("chosen",false),"从空分类直接查看穿戴中的身甲")
	for key: String in Book.FILTERS:
		await _click("Filter"+str(Book.FILTERS.keys().find(key)))
		var ids := _game.gear.bag.stock.keys().filter(func(id):return key=="" or Book.InventoryView.Categories.of(_game.gear,id)==key)
		check(_book._filter==key and _book._items.size()==ids.size() and ids.all(func(id):return _book._items.has(id)),"只列匹配分类的行装 "+key)
	await _click("Carry1")
	check(_book.selected=="w_sword_t1" and _book._detail.has_node("PieceStats"),"第一携行格对应开局短剑")
	check(_game.gear.snapshot()==original and _book.section=="items" and _book._buttons.is_empty(),"分类和格位只查看，不改变装备或进入其他页面")


func _team_checks() -> void:
	var sheet := _world.sheet_panel
	await _click("TeamSkills",sheet)
	await create_timer(.2).timeout
	var party := sheet._party
	check(party.panel.is_visible_in_tree() and not sheet.army.is_visible_in_tree() and party.buttons.size()==12,"名册切到队伍技能")
	check(Book.Growth.PARTY.size()==10,"队伍专属共十项")
	for key: String in Book.Growth.PARTY + Book.Growth.MIXED:
		await _click("PartySkill_"+key,sheet)
		check(party.selected==key and party.labels.title.text==key and party.labels.effective.text=="%d 级" % _game.effective(key),"实际选中并读取队伍等级 "+key)
	await _click("PartySkill_医术",sheet)
	check(party.labels.study.text.contains("养伤") and party.labels.effect.text.contains("%.1f" % _game.recovery_rate()) and party._go.disabled,"满血时队伍页展示医术，不能直接养伤")
	await _click("TeamRoster",sheet)
	check(sheet.army.is_visible_in_tree() and not party.panel.is_visible_in_tree(),"可从队伍技能返回名册")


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
	check(town._tip.text.contains("按 F 交谈"), "城务菜单保留募兵指引")
	check(town._choices.get_global_rect().end.y <= root.size.y and town.position.x == 0, "菜单完整落在屏内")
	check(town.OPTIONS.map(func(row):return row[0])==["official","market","forge","tavern","inn","post"] and not "supplies" in _book.TOWN, "城务允许按需附加驿站，辎重只归车队")
	await _tap(KEY_6)
	check(town.expanded and not _book.visible, "数字键不误开驿站")
	await _shot("TownMilitary")
	await _tap(KEY_DOWN)
	await _tap(KEY_DOWN)
	await _tap(KEY_ENTER)
	check(_book.visible and _book.page=="forge" and not town.expanded,"回车进入铁匠铺")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_TAB)
	for i in range(10):
		await _tap(KEY_0+i)
		check(town.expanded and not _book.visible,"数字键不选城务")
	await _tap(KEY_DOWN)
	await _tap(KEY_ENTER)
	check(_book.visible and _book.page=="market" and not town.expanded, "集市一步打开")
	await _tap(KEY_ESCAPE)
	for key in ["official","tavern","inn"]:
		await _town_option(key)
		await create_timer(.18).timeout
		check(town.expanded and town._choices.visible and is_instance_valid(town.branch) and town.branch.kind==key and not _book.visible and not paused and not _world.wait_menu.visible, "一级城务保留，向右展开 "+key)
		await _tap(KEY_ESCAPE)
		check(town.expanded and town.branch==null and not _hero.is_processing_input(), "只收起二级 "+key)
		await _tap(KEY_ESCAPE)
		check(not town.expanded and _hero.is_processing_input(),"再按一次回街面 "+key)
	await _tap(KEY_TAB)
	check(town.active_count()==5 and not town.find_child("Town_post",true,false).is_visible_in_tree(),"无待交书信时只留五条城务")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_J)
	check(_book.visible and _book.page=="post" and not town.expanded,"无交信任务仍可用快捷键找驿站")
	await _tap(KEY_ESCAPE)
	check(Bindings.bind("wheel",KEY_Y) and Bindings.bind("interact",KEY_H),"城务和交谈使用改键")
	await _tap(KEY_TAB)
	check(not town.expanded and not _world.tab_held,"原 Tab 不会再开城务")
	await _tap(KEY_Y)
	await create_timer(.18).timeout
	check(town.expanded and town._tip.text.contains("按 H 交谈"),"城务引导更新为实际交谈键")
	await _click("Town_tavern",town)
	await _tap(KEY_Y)
	check(not town.expanded and town.branch==null and _hero.is_processing_input(),"新城务键一次关闭两层")
	Bindings.reset()
	await _tap(KEY_TAB)
	await _tap(KEY_TAB)
	check(not town.expanded and _hero.is_processing_input() and not _hero.world_ui_blocked, "第二次 Tab 收起")
	var gear_before := _game.gear.snapshot()
	await _tap(KEY_TAB)
	await _tap(KEY_BACKSLASH)
	await _mouse(MOUSE_BUTTON_WHEEL_UP,Vector2(760,315))
	check(town.expanded and town._cursor == town.active_count()-1 and _game.gear.snapshot() == gear_before, "城务内滚轮回绕且不切换装备")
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
	await _click("Town_inn",town)
	check(is_instance_valid(town.branch) and town.branch.kind=="inn","离城前展开旅店二级")
	_hero.global_position = outside
	await _frames(6)
	check(not town.visible and not town.expanded and town.branch==null and _hero.is_processing_input() and not _hero.world_ui_blocked, "越过实际城界自动收签")
	await _tap(KEY_TAB)
	check(not town.expanded and not _book.visible and not paused, "城外不办理城务")
	_hero.global_position = save_pos
	await _frames(8)
	check(town.visible and not town.expanded and town.town_name=="咸阳", "回城恢复标签")


func _town_layout_checks() -> void:
	# 独立标签只检查全表文字边界，不移动角色，也不影响城务上下文。
	var sample := Controller.TownMenu.new()
	_world.ui_layer.add_child(sample)
	var font := Controller.TownMenu.Palace.font("script")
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
			if actual > sample.NAME_ROOM and missed.size() < 4:
				missed.append(label)
		count += 1
	check(count > 0 and missed.is_empty(), "外域长地名完整显示 " + str(missed))
	print("[导航] 全表 ", _game.region._places.size(), " 个聚落，长地名 ",count," 个，最长行 ",widest," / ",sample.NAME_ROOM)
	sample.queue_free()
	await _frames()
