extends SceneTree

const Keys := preload("res://scripts/input/bindings.gd")
## 标题、全屏设置、暂停、Tab 轮盘与演武预览。使用内存设置，不写入玩家的 user://。
const Title := preload("res://scripts/ui/menus/title_screen.gd")
const Settings := preload("res://scripts/ui/menus/settings_menu.gd")
const Pause := preload("res://scripts/ui/menus/pause_menu.gd")
const Wheel := preload("res://scripts/ui/navigation/direction_wheel.gd")
const Figure := preload("res://scripts/ui/character/practice_model.gd")
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Gallery := preload("res://scripts/ui/character/practice_gallery.gd")
const Book := preload("res://scripts/ui/town/campaign_book.gd")
class LocalOptions extends Settings:
	func load_cfg() -> void:
		pass
	func save_cfg() -> void:
		pass

var errors := 0
var checks := 0
var jumped := 0
var gallery: Gallery
var title: Title
var menu: LocalOptions
var wheel: Wheel
var pause_screen: Pause
var captures := ""


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, desc: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		print("[界面] FAIL ",desc)


func frames(n := 2) -> void:
	for k in n:
		await process_frame


func key(code: Key) -> void:
	for state in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = state
		Input.parse_input_event(e)
		await frames()


func pointer(pos: Vector2, button: MouseButton, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = pos
	event.global_position = pos
	event.button_index = button
	event.pressed = down
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down and button == MOUSE_BUTTON_LEFT else 0
	Input.parse_input_event(event)
	await frames()


func move_to(pos: Vector2, delta: Vector2, held := false) -> void:
	var event := InputEventMouseMotion.new()
	event.relative = delta
	event.position = pos
	event.global_position = pos
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	Input.parse_input_event(event)
	await frames()


func click(target: Control, fraction := Vector2(.5,.5)) -> void:
	var pos := target.get_global_transform_with_canvas() * (target.size*fraction)
	await move_to(pos,Vector2(1,1))
	await pointer(pos,MOUSE_BUTTON_LEFT,true)
	await pointer(pos,MOUSE_BUTTON_LEFT,false)


func snap(file: String) -> void:
	if captures.is_empty() or DisplayServer.get_name() == "headless":
		return
	await create_timer(.27,true).timeout
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(captures.path_join(file+".png")) == OK,"输出 " + file)


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ui-shots="):
			captures = arg.trim_prefix("--ui-shots=")
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280,720)
	title = Title.new()
	root.add_child(title)
	menu = LocalOptions.new()
	root.add_child(menu)
	menu.setup(null)
	wheel = Wheel.new()
	root.add_child(wheel)
	pause_screen = Pause.new()
	root.add_child(pause_screen)
	title.settings_requested.connect(menu.open)
	title.start_requested.connect(func(): jumped += 1)
	title.quit_requested.connect(func(): jumped += 1)
	pause_screen.settings_requested.connect(func(): pause_screen.hide(); menu.open())
	pause_screen.resume_requested.connect(pause_screen.close)
	menu.closed.connect(func():
		if paused:
			pause_screen.show()
		else:
			title.restore_focus())
	await frames(4)
	await create_timer(.48).timeout
	await _vista_checks()
	check(title.nav.items[0].text == "新游戏" and title.nav.items[1].text == "载入游戏", "新游戏和读档分开")
	await key(KEY_DOWN)
	await key(KEY_DOWN)
	await key(KEY_ENTER)
	check(menu.visible and not title.nav.is_visible_in_tree() and not title._views.is_visible_in_tree(),"键盘打开设置并隔离标题焦点")
	if not menu.visible:
		title._settings()
	for n in 4:
		menu._choose_tab(n,true)
		await frames()
		check(menu._tab == n and menu._rows.size() == menu.SPECS[n].size(),"分类 " + str(n))
		for row in menu._rows:
			check(menu.is_ancestor_of(root.gui_get_focus_owner()) and row.get_global_rect().end.x < root.size.x + 1,"焦点和右边界")
	await key(KEY_TAB)
	await key(KEY_UP)
	check(menu._tab == 2,"从操作切至音频")
	await key(KEY_RIGHT)
	await key(KEY_LEFT)
	check(is_equal_approx(menu.master_volume,.75),"键盘左调主音量")
	await key(KEY_DOWN)
	await key(KEY_RIGHT)
	check(is_equal_approx(menu.music_volume,.85),"分开调音乐")
	await create_timer(.25).timeout
	var row: Control = menu._rows[0]
	var track: Vector2 = row._bar()
	var origin := row.get_global_transform_with_canvas()
	var start := origin * Vector2(lerpf(track.x,track.y,.92),row.size.y*.5)
	var end := origin * Vector2(lerpf(track.x,track.y,.3),row.size.y*.5)
	await pointer(start,MOUSE_BUTTON_LEFT,true)
	await move_to(end,end-start,true)
	await pointer(end,MOUSE_BUTTON_LEFT,false)
	check(is_equal_approx(menu.master_volume,.3) and is_equal_approx(menu.music_volume,.85),"实际拖动音量条")
	await click(menu._tabs[3])
	await create_timer(.2).timeout
	check(menu._tab==3,"点选操作")
	if menu._tab==3:
		await click(menu._rows[2],Vector2(.51,.5))
		check(is_equal_approx(Keys.marker_opacity,menu.marker_opacity) and Keys.marker_opacity < .4,"旗标透明度同步")
		await click(menu._rows[3],Vector2(.86,.5))
		check(Ink.reduced_motion and menu.less_motion,"减少动效开关")
		wheel.open("咸阳")
		wheel.point_to(1)
		check(wheel._t == 1.0 and not wheel.is_processing() and wheel.selected==1,"关闭轮盘入场仍可选择")
		wheel.hide()
	await click(menu._default)
	check(not Ink.reduced_motion and is_equal_approx(menu.master_volume,.8) and is_equal_approx(menu.music_volume,.8),"恢复默认")
	await _binding_checks()
	for i in 9:
		menu._choose_tab(i%4,true)
		await frames(1)
	await create_timer(.26).timeout
	check(menu._tab==0 and not menu._body.has_meta(&"_fd_motion") and menu._body.modulate.a==1.0,"快速切换分类后复位")
	if DisplayServer.get_name() != "headless" and OS.get_cmdline_user_args().has("--check-screen"):
		await click(menu._rows[0],Vector2(.95,.5))
		await create_timer(.42).timeout
		check(menu.fullscreen and DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN,DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN],"切换全屏")
		check(menu.size.distance_to(Vector2(root.size))<2,"全屏覆盖")
		await click(menu._rows[0],Vector2(.95,.5))
		await create_timer(.42).timeout
		check(not menu.fullscreen and DisplayServer.window_get_mode()==DisplayServer.WINDOW_MODE_WINDOWED,"恢复窗口")
		menu._reset_defaults()
	await snap("SettingsNow")
	await key(KEY_ESCAPE)
	check(not menu.visible and not paused and title.nav.is_visible_in_tree(),"Esc 回主菜单")
	await key(KEY_DOWN)
	await key(KEY_ENTER)
	await frames(3)
	gallery = title._gallery
	if not is_instance_valid(gallery):
		check(false,"从主菜单进入演武")
		title._preview()
		gallery = title._gallery
	await _gallery_checks()
	await key(KEY_ESCAPE)
	await frames(3)
	check(not is_instance_valid(gallery) and title.nav.is_visible_in_tree(),"演武关闭即卸载")
	check(jumped==0,"设置、演武不触发开局或退出")
	title.hide()
	await frames()
	check(title._land.get_child_count()==0 and title._land._stage==null,"进入战役后释放主页场景")
	pause_screen.open()
	await frames(3)
	check(pause_screen.nav.items[1].text == "保存游戏" and pause_screen.nav.items[2].text == "载入游戏", "暂停菜单存读入口")
	for i in 3:
		await key(KEY_DOWN)
	await key(KEY_ENTER)
	check(paused and menu.visible and not pause_screen.visible,"暂停进设置")
	await key(KEY_ESCAPE)
	check(paused and not menu.visible and pause_screen.visible,"设置退回暂停")
	await key(KEY_ESCAPE)
	check(not paused and not pause_screen.visible,"恢复游戏")
	if paused:
		pause_screen.close()
	print("[界面] 核对 ",checks," 项，失败 ",errors)
	print("[界面] ","PASS" if not errors else "FAIL")
	quit(1 if errors else 0)


func _bow_preview() -> void:
	var model := gallery.figure
	var initial := model.arrows_id
	for place in ["rear", "waist"]:
		model.quiver = place
		for arrows in Figure.Profile.using_style("arrows"):
			model.arrows_id = arrows
			model.choose(6)
			model.plan_action("demo")
			var rig := model.carry
			var reach := model._fetch
			var label := "%s %s" % [arrows, place]
			check(rig.socket_for(arrows) == "Hips" and reach.clip == "switch_down", "箭袋挂腰、右手探腰 " + label)
			model.seek_seconds(reach.contact - .001)
			check(not rig.fetched.visible and not model._projectile.visible, "触箭前不露箭 " + label)
			model.seek_seconds(reach.contact)
			var hand := model._joint("RightHand")
			var arrow := hand * rig.fetched.transform
			var tail := rig.seat_for(arrows) * (Vector3.RIGHT * rig.mesh_for(arrows).get_aabb().end.x)
			check(rig.fetched.visible and hand.origin.distance_to(rig.arrow_grip(arrows)) < .002
					and arrow.origin.distance_to(tail) < .002, "右手摸到这一袋、箭尾对准袋中原位 " + label)
			var clear := true
			for i in 31:
				model.seek_seconds(lerpf(reach.contact, reach.duration, i / 30.0))
				var shaft := model._joint("RightHand") * rig.fetched.transform
				var tip := shaft * (Vector3.RIGHT * rig.ARROW.get_aabb().end.x)
				var points := Geometry3D.get_closest_points_between_segments(model._joint("Hips").origin,
						model._joint("UpperChest").origin, shaft.origin, tip)
				clear = clear and rig.fetched.visible and points[0].distance_to(points[1]) > .125
			check(clear, "抽箭时不扫过躯干、搭箭时不断帧 " + label)
			model.seek_seconds(model._launch_time - .001)
			check(rig.fetched.visible and not model._projectile.visible, "离弦前仍握箭 " + label)
			model.seek_seconds(model._launch_time + .001)
			check(not rig.fetched.visible and model._projectile.visible, "离弦时只有一支箭 " + label)
			model.seek_seconds(reach.contact)
			var again := model._joint("RightHand") * rig.fetched.transform
			check(again.origin.distance_to(arrow.origin) < .0001 and again.basis.x.angle_to(arrow.basis.x) < .001
					and not model._projectile.visible, "反拖回接触帧还原手中箭 " + label)
	model.arrows_id = initial
	model.quiver = "rear"


func _gallery_checks() -> void:
	var g := gallery
	var model := g.figure
	check(model.skeleton.get_bone_count()==50 and model._hands.get_animation_list().size()==245 and model._hands.has_animation("switch_shield") and model._hands.has_animation("fd_crossbow_reload"),"完整动作与指骨")
	var touched := {}
	for category in Figure.SETS.size():
		g.select(category)
		var id := model.item
		if category in [1,2,3]:
			check(Figure.Profile.pole_style(id)==["pole","polearm","lance"][category-1],"三种长杆")
			check(model.shield==(category==1),"长杆和盾")
			check(model.actions().has("left")== (category==2),"长杆方向")
		for verb: String in model.actions():
			g.run(verb)
			var expected := model.sequence(verb)
			check(model.plan.size()==expected.size() and model.duration>0.0,"动作齐全 "+str(category)+" "+verb)
			check(g._cam_height < 5.2 and g._cam_height > 1.9,"取景 "+verb)
			for segment: Array in model.plan:
				var name_: String = segment[0]
				touched[name_] = true
				var motion := model.resolve(name_)
				check(motion != null and motion.get_track_count() >= 50,"角色与指骨轨道 "+name_)
				model.seek_seconds(segment[1]+segment[2]*.53)
				check(model.clip==name_ and model._joint("Head").is_finite(),"动作采样 "+name_)
			if verb=="block":
				check(is_equal_approx(model.plan[0][2],Figure.Melee.GUARD_RAISE)
						and is_equal_approx(model.plan[1][2],Figure.Melee.GUARD_RETURN),"举起、放下与实战节奏一致 "+id)
			if verb=="demo":
				model.seek_seconds(model._launch_time-.001)
				check(not model._projectile.visible,"未离手")
				model.seek_seconds(model._launch_time+.01)
				check(model._projectile.visible and model._projectile.position.is_finite(),"按放箭或投掷帧出手")
				var first := model._projectile.transform
				var size := model._projectile.get_aabb().size.x * first.basis.x.length()
				var length := 0.515 if model.style == "crossbow" else model._projectile.get_aabb().size.x
				check(is_equal_approx(size, length),model.style + " 离手后保持实物长度")
				model.seek_seconds(model._launch_time+.16)
				check(model._projectile.basis.x.normalized().y < first.basis.x.normalized().y, model.style + " 飞行中尖端随重力下垂")
				model.seek_seconds(model._launch_time+.01)
				check(first.is_equal_approx(model._projectile.transform),model.style + " 倒拖时间轴还原同一轨迹")
			if verb=="cancel":
				check(model._launch_time<0 and not model._projectile.visible,"取消无投射物")
		if category in [1,4]:
			g._toggle_accessory()
			check(not model.shield,"可卸盾")
			g.run("block")
			check(model.plan[0][0].begins_with(model.prefix),"无盾格挡用当前动作 "+id)
			g._toggle_accessory()
			check(model.shield and model.plan[0][0]=="dun_block_up","可重新配盾")
	_bow_preview()
	print("[界面] 演武实际片段 ",touched.size())
	g.select(1)
	await frames(4)
	await key(KEY_DOWN)
	check(model.index==2,"上下切换武器")
	await key(KEY_RIGHT)
	check(g.current=="up","左右切换动作")
	await key(KEY_SPACE)
	var t := g.elapsed
	await frames(3)
	check(g.stopped and is_equal_approx(g.elapsed,t),"暂停时间轴")
	await key(KEY_PERIOD)
	check(g.elapsed > t and g.elapsed - t < .064,"向前一帧")
	await click(g._slow)
	check(g._speed==1,"半速")
	await click(g._scrub,Vector2(.48,.5))
	check(absf(g.elapsed/model.duration-.48)<.015,"点选时间")
	var p := g._image.get_global_rect().get_center()
	var before := g._turn
	await pointer(p,MOUSE_BUTTON_LEFT,true)
	await move_to(p+Vector2(80,4),Vector2(80,4),true)
	await pointer(p+Vector2(80,4),MOUSE_BUTTON_LEFT,false)
	check(not is_equal_approx(before,g._turn) and not g.turning,"转身和松手")
	await pointer(p,MOUSE_BUTTON_WHEEL_UP,true)
	await pointer(p,MOUSE_BUTTON_WHEEL_UP,false)
	check(g._scale>1.0,"放大")
	await click(g._reset)
	check(is_equal_approx(g._scale,1.0) and g._shift.is_zero_approx(),"复位视角")
	await click(g._tabs[3])
	check(g.figure.index==3 and not g._accessory.visible,"鼠标切枪")
	await click(g._moves[0])
	check(g.current=="up","上刺")
	if DisplayServer.get_name() != "headless":
		var start := root.size
		for dims in [Vector2i(800,480),Vector2i(900,720),Vector2i(1440,620),Vector2i(1600,900)]:
			root.size = dims
			await create_timer(.16).timeout
			g.select(2)
			g.run("up")
			g._pause(true)
			g.elapsed=.4
			g._display()
			check(g.size.distance_to(Vector2(root.size))<2 and g._tabs[-1].get_global_rect().end.y < g._foot+2,"演武不溢出 "+str(dims))
			check(g._play.get_global_rect().end.y < root.size.y and g._moves[-1].get_global_rect().end.x < root.size.x,"按钮不溢出 "+str(dims))
			await snap("Art%d"%dims.x)
		root.size=start
		await frames(4)


func _binding_checks() -> void:
	await click(menu._tabs[4])
	await create_timer(.22).timeout
	var panel := menu._binding
	check(menu._tab==4 and panel.visible and panel.entries.has("interact"),"分类包含按键操作")
	if menu._tab!=4:
		return
	await snap("KeySettings")
	var total := 0
	for i in Keys.GROUPS.size():
		await click(panel.tabs[i])
		check(i==panel.group,"切换快捷键分类 %d" % i)
		total += panel.entries.size()
		for b: Button in panel.entries.values():
			check(panel.get_global_rect().encloses(b.get_global_rect()) and b.get_global_rect().end.y <= panel.note.get_global_rect().position.y+1,"键位未越界 "+b.name)
	check(total==Keys.ACTIONS.size(),"每项按键显示一次")
	panel.show_group(1)
	var e := InputEventKey.new()
	e.unicode = 0x3001
	check(Keys.code(e)==KEY_BACKSLASH and Keys.caption("stow")=="、","中文顿号可收拔")
	await click(panel.entries.stow)
	await key(KEY_3)
	check(panel.pending=="stow" and Keys.owner(KEY_3)=="","数字留给军令")
	await key(KEY_F1)
	check(panel.pending=="stow" and Keys.owner(KEY_F1)=="","指令键不可覆盖")
	await key(KEY_X)
	check(panel.pending=="stow" and Keys.owner(KEY_X)=="technique","冲突等待确认")
	await key(KEY_ESCAPE)
	check(panel.pending=="" and menu.visible,"取消改键不退出设置")
	await click(panel.entries.stow)
	await key(KEY_X)
	await key(KEY_X)
	check(Keys.owner(KEY_X)=="stow" and Keys.owner(KEY_BACKSLASH)=="technique","两次确认交换键位")
	await click(panel.tabs[0])
	await click(panel.entries.interact)
	await key(KEY_H)
	var cfg := ConfigFile.new()
	Keys.save_to(cfg)
	Keys.reset()
	Keys.load_from(cfg)
	e.unicode = 0
	e.keycode = KEY_H
	check(Keys.code(e)==KEY_F and e.is_action("interact") and Keys.caption("interact")=="H","重读自定义互动键")
	e.keycode = KEY_F
	check(Keys.code(e)==KEY_NONE and not e.is_action("interact"),"旧键释放")
	check(Keys.bind("wheel",KEY_Y),"城务键可重设")
	check(Keys.caption("wheel")=="Y" and Keys.caption("interact")=="H","改键不依赖主菜单提示")
	Keys.load_from(cfg)
	cfg.set_value("keys","move_left",KEY_H)
	Keys.load_from(cfg)
	check(Keys.owner(KEY_F)=="interact" and Keys.owner(KEY_A)=="move_left","重复的配置自动恢复")
	check(Keys.bind("look",KEY_U) and Keys.bind("walk",KEY_N),"自由观察和走跑均可重新指定")
	e.keycode = KEY_U
	check(Keys.code(e)==KEY_QUOTELEFT,"自由观察改键")
	e.keycode = KEY_QUOTELEFT
	check(Keys.code(e)==KEY_NONE,"原观察键已释放")
	Keys.bind("technique",KEY_O)
	await click(menu._default)
	check(Keys.owner(KEY_X)=="technique" and Keys.owner(KEY_Z)=="crouch","仅恢复按键")
	check(Keys.caption("wheel")=="Tab" and Keys.caption("interact")=="F","恢复默认操作键")

func _wait_vista(which: int) -> bool:
	var land := title._land
	var limit := Time.get_ticks_msec()+30000
	while land._revealing or land.shown != which or land._queued:
		if Time.get_ticks_msec()>limit:
			check(false,"等待风景 "+str(which))
			return false
		await process_frame
	await frames()
	return true


func _vista_checks() -> void:
	var land := title._land
	if not await _wait_vista(0):
		return
	land._aim(land.size*Vector2(.54,.99))
	land._process(2.)
	check(land._pointer==0. and not land.is_processing() and title._drawer==0., "左侧静区无漂移，选景在屏外")
	check(land._stage.scene_file_path.ends_with("central_plains.tscn") and land._stage.has_node("Cast/Guard"),"默认启动逐鹿中原和守卫")
	check(land._stage.get_viewport().world_3d!=root.world_3d,"主页不向战役添加摄像机和角色")
	var lens := land._stage.get_node("Lens") as Camera3D
	var near_point := land._stage.get_node("Cast/Guard") as Node3D
	var distant := land._stage.get_node("Focus") as Node3D
	var start := lens.unproject_position(near_point.global_position)
	var far_start := lens.unproject_position(distant.global_position)
	check(title.nav.get_global_rect().end.y>title.size.y*.88 and title.nav.get_global_rect().end.y<title.size.y,"主页按钮靠下且完整可见")
	for label in title.get_children():
		if label is Label:
			check(not label.text.contains("互动") and not label.text.contains("城务"),"主页不显示按键提示")
	await snap("TitleNow")
	land._aim(land.size*Vector2(1.,.1))
	land._process(.04)
	check(land._pointer>0. and land._pointer<1. and title._drawer>0. and title._drawer<1.,"右移时选景与镜头同步缓入")
	land._process(2.)
	var near_shift := lens.unproject_position(near_point.global_position).x-start.x
	var far_shift := lens.unproject_position(distant.global_position).x-far_start.x
	check(near_shift<far_shift and far_shift<0.,"近景向左移更多")
	check(title._drawer==1. and title._views.get_global_rect().end.x<=title.size.x,"右侧选景完整展开")
	await snap("TitleRight")
	for i in [1,2,3,4,5,0]:
		var old: WeakRef = weakref(land._stage)
		await click(title._modes[i])
		check(land.scene_index==i and jumped==0 and title._modes[i].text.begins_with("◆"),"点击切换风物 "+str(i))
		check(land._previous!=null and land._revealing and land._viewport(land._previous).render_target_update_mode==SubViewport.UPDATE_DISABLED,"上景冻结留帧 "+str(i))
		if not await _wait_vista(i):
			return
		check(not old.get_ref() and land.get_child_count()==1 and not land._previous,"转场结束释放上一景 "+str(i))
		check(land._stage.get_viewport().get_camera_3d()==land._stage.get_node("Lens"),"每景有自己的三维镜头 "+str(i))
		if i==3:
			var rider := land._stage.get_node("Cast/Rider")
			var start_pos: Vector3 = rider._pair.position
			var count: int = rider.shots
			await create_timer(1.73).timeout
			var moved := start_pos.distance_to(rider._pair.position)>4.
			if rider.shots == count:
				await create_timer(1.78).timeout
			check(rider.shots>count and moved,"骑手沿跑道换位并放箭")
		if i>0:
			await snap("TitleScene%d"%i)
	await move_to(title.size*Vector2(.45,.36),Vector2(-60,3))
	land._process(2.)
	check(title._drawer==0. and title.nav.items[title.nav.current].has_focus(),"离开选景退回主菜单")
	await key(KEY_RIGHT)
	check(title._drawer==1. and title._modes[0].has_focus(),"键盘独立唤出选景")
	await key(KEY_DOWN)
	await key(KEY_ENTER)
	await key(KEY_LEFT)
	check(land.scene_index==1 and title.nav.items[0].has_focus(),"键盘切景后可回菜单")
	title._set_scene(2)
	title._set_scene(1)
	title._set_scene(3)
	await _wait_vista(3)
	check(land.shown==3 and land.get_child_count()==1,"快速切景遵从最后一次选择")
	Ink.reduced_motion = true
	land._wake()
	land._aim(land.size*Vector2(.997,.54))
	title._set_scene(0)
	await _wait_vista(0)
	check(land._pointer==0. and not land._previous and title._drawer==1. and not land.is_processing(),"减少动效仍可选景，不平移或淡入")
	title.show_saves()
	check(not title._views.visible and land._viewport(land._screen).render_target_update_mode==SubViewport.UPDATE_DISABLED,"存档列表冻结背景")
	title.leave_saves(false)
	Ink.reduced_motion = false
	land._wake()
	title.nav.restore_focus()
	land._aim(land.size*Vector2(.29,.8))
	land._process(2.)
	check(land._pointer==0. and not land.is_processing(),"回到静区停止移动镜头")
