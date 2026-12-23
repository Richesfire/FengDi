extends "res://tests/gameplay/navigation_scene_test.gd"
## --script res://tests/gameplay/field_column_test.gd -- --start --fresh --choose-origin --at=108.71,34.33
## 使用实场景、角色相机及输入。压力场景只向内存中的队伍加兵，不给正式新局发车或物品。
const RecruitScene := preload("res://tests/world/recruit_scene_test.gd")
const Column := preload("res://scripts/army/field_column.gd")
const Car := preload("res://scripts/army/march_wagon.gd")
const COAT := "qin_body_t1"
var _line: Column
var _first: Car
var _second: Car
var _center: Vector3


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not (args.has("--start") and args.has("--fresh") and args.has("--choose-origin")):
		quit(2)
		return
	for arg in args:
		if arg.begins_with("--book-shots="):
			_shots = arg.trim_prefix("--book-shots=")
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280,720)
	_world = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	_world.set_script(RecruitScene.SampleWorld) # 街口固定二阶，盘缠能同时支付两辆马车。
	root.add_child(_world)
	current_scene = _world
	var timeout := Time.get_ticks_msec()+100000
	while Time.get_ticks_msec()<timeout and (_world.boot_layer != null or _world.journey == null or not _world.recruit_dialog.visible):
		await process_frame
	if not check(_world.field_column!=null and _world.recruit_dialog.visible and not _world._save_read_only,"主场景初始化"):
		quit(1)
		return
	_ctl = _world.journey
	_book = _ctl.book
	_game = _world.campaign
	_hero = _world.player
	_line = _world.field_column
	_center = _world.recruit_street.place.center
	await _click("Origin2",_world.recruit_dialog)
	await _click("ConfirmOrigin",_world.recruit_dialog)
	await create_timer(0.8).timeout
	check(_ctl.town().get("id")=="xianyang" and _game.money.gold == RecruitScene.Rules.MERCHANT_START_GOLD and _line.cars.is_empty() and _line.target()==0,"商户开局无马车无辎重")
	await _recruit()
	await _purchase()
	if not check(_line.cars.has(1) and _line.cars.has(2),"两辆车均已出现"):
		quit(1)
		return
	_first = _line.cars[1]
	_second = _line.cars[2]
	await _at_gate()
	await _interact()
	await _march()
	await _travel_check()
	await _town_check()
	print("[随军] 核对 ",_checks," 项，失败 ",_errors)
	print("[随军] ", "PASS" if _errors==0 else "FAIL")
	quit(0 if _errors==0 else 1)


func _stand(p: Vector3, see: Vector3) -> void:
	_hero.global_position = Vector3(p.x,_world._column_ground(p.x,p.z)+0.075,p.z)
	_hero.velocity = Vector3.ZERO
	_face(see)
	_world._refresh_region(true)
	for i in 12:
		await physics_frame
	await _frames(3)


func _face(see: Vector3) -> void:
	var dir := see-_hero.global_position
	var yaw := atan2(-dir.x,-dir.z)
	_hero.cam_yaw = yaw
	_hero.cam_pitch = -0.14
	_hero.camera_pivot.rotation = Vector3(-0.14,yaw,0)
	_hero.rotation.y = yaw
	_hero.idle_face_yaw = yaw
	_hero.head_world_yaw = yaw


func _recruit() -> void:
	var street := _world.recruit_street
	var row: Dictionary = street.people[0]
	var p: Vector3 = row.actor.global_position
	await _stand(p+Vector3(0.,0.,-signf(p.z-_center.z)*2.3),p)
	await _tap(KEY_F)
	if not check(_world.recruit_dialog.visible,"短按优先与城内候选交谈"):
		return
	await _click("HireSpeaker",_world.recruit_dialog)
	await _tap(KEY_ENTER)
	await _frames(3)
	check(_game.armies.soldier_count()==1 and street.runners.size()==1 and _line.ranks.soldiers==0,"跑出城途中不再生成第二个士兵")
	street.move_runners(1000.0)
	await _frames(3)
	check(street.runners.is_empty() and _line.waiting and _line.ranks.soldiers==1 and _line.cars.is_empty(),"新兵在城外归队，无车仍不能打开辎重")


func _purchase() -> void:
	await _store()
	await _click("TradeFilter"+str(Book.FILTERS.keys().find("mount")),_book.trade)
	await _click("Add_cart")
	await _click("Add_cart")
	await _click("Complete")
	await _store()
	await _click("TradeFilter"+str(Book.FILTERS.keys().find("food")),_book.trade)
	await _click("Add_"+_game.money.food_ids()[0])
	await _click("Complete")
	check(_game.carts==2 and _line.waiting,"市集买车直接在城外候命")
	await _tap(KEY_P)
	await _frames()
	var sheet := _world.sheet_panel
	check(sheet._wagon_state.text=="城外候命" and sheet._wagon_where.text.contains("门外") and sheet._wagon is Panel,"部队页只有队伍位置")
	await _tap(KEY_ENTER)
	check(not sheet.cargo.visible and not sheet.display_cart(_world,1),"不得在城里打开任意车")
	await _shot("PartyWaiting")
	await _tap(KEY_ESCAPE)
	check(_game.execute("","take_off",COAT).ok and _game.gear.add(COAT),"准备两件同款布衣")
	_ctl._apply(false,true)


func _at_gate() -> void:
	var p := _first.global_position
	check(p.z>_center.z+1500.0 and _second.global_position.z>_center.z+1500.0,"两车均在咸阳南门外")
	check(not _first._horse.is_in_group("horse") and _first.collision_layer==1,"牵引马不会被当作骑乘马，车厢有实体")
	await _stand(_center+Vector3(0,0,1490),_center+Vector3(0,0,1560))
	check(_world.recruit_street.inside() and _line.waiting and is_equal_approx(_first.global_position.x,p.x),"进城时车队留在原地")
	await _tap(KEY_F)
	check(not _world.sheet_open,"离得远不能开车")
	var main_camera := root.get_camera_3d()
	_world._open_sheet("forces")
	await _frames(6)
	var id: String = _game.armies.roster().units[0].id
	await _click("Talk_"+id,_world.sheet_panel)
	await _frames(6)
	var atlas := _world.sheet_panel.atlas
	check(atlas._lens.visible and atlas._camera.current and root.get_camera_3d()==main_camera,"门外列队实景使用独立视口")
	await _shot("TalkLive")
	await _tap(KEY_TAB)
	var start := _hero.global_position
	var stop := _center+Vector3(0,0,1540.0)
	await _key(KEY_W,true)
	var budget := ceili((start.distance_to(stop)/_hero.run_speed+3.0)*Engine.physics_ticks_per_second)
	for i in budget:
		if _hero.global_position.z>=stop.z:
			break
		await physics_frame
	await _key(KEY_W,false)
	check(_hero.global_position.z>=stop.z-0.2 and _hero.global_position.distance_to(start)>=49.0,"按实键穿过咸阳南门")
	check(not _world.recruit_street.inside() and not _ctl.town_menu.visible and _line.target()==0 and _line.waiting,"走出城门离车远，无交互")
	_face(p)
	await _frames(10)
	await _shot("WagonsAtGate")
	await _key(KEY_W,true)
	for i in 6*Engine.physics_ticks_per_second:
		if _hero.global_position.distance_to(p)<2.64:
			break
		await physics_frame
	await _key(KEY_W,false)
	await _frames(6)
	check(_hero.global_position.distance_to(p)<3.2 and _first.global_position.distance_to(p)<0.2,"步行接近时车保持停驻")
	print("[随军] 实跑出城 ",_hero.global_position.distance_to(start)," 米，人车距离 ",_hero.global_position.distance_to(p))
	check(_line.target()==1 and _hero.mount_prompt.visible and _hero.mount_prompt.text.contains("辎重"),"靠近车身显示 F")
	print("[随军] 城门外 ",_first.global_position-_center," 角色 ",_hero.global_position-_center," 提示 ",_hero.mount_prompt.text)
	await _shot("WagonPrompt")
	_face(_hero.global_position+(_hero.global_position-p))
	await _frames()
	check(_line.target()==0 and not _hero.world_interact_hint,"背向车身不显示提示")
	await _tap(KEY_F)
	check(not _world.sheet_open,"背对车身短按不会开车")
	_face(p)
	await _frames()
	var wall := StaticBody3D.new()
	var solid := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3.0,3.0,0.14)
	solid.shape = box
	wall.add_child(solid)
	_world.add_child(wall)
	wall.global_position = (_hero.global_position+p)*0.5+Vector3.UP
	wall.look_at(Vector3(p.x,wall.global_position.y,p.z))
	for i in 3:
		await physics_frame
	check(_line.target()==0,"隔着实体墙不能开车")
	await _tap(KEY_F)
	check(not _world.sheet_open,"遮挡时交互无效")
	wall.queue_free()
	await _frames(6)
	check(_line.target()==1,"撤去遮挡后恢复")
	await _wheel(-1)
	check(not _world.sheet_open and not _world.tab_held and not _hero.riding,"长按只开轮盘")
	check(absf(_first.global_position.y-_world._column_ground(p.x,p.z))<0.16,"车轴地面点贴合地形")


func _interact() -> void:
	var sheet := _world.sheet_panel
	await _tap(KEY_F)
	if not check(sheet.cargo.visible and sheet.cargo.number==1 and sheet.page=="cargo" and not _hero.is_processing_input(),"短按对准第 1 辆车"):
		quit(1)
		return
	check(not sheet._tabs.forces.is_visible_in_tree() and not sheet.cargo.has_node("WagonNext"),"没有远程换车或部队页跳转")
	await _tap(KEY_RIGHT)
	await _tap(KEY_LEFT)
	check(sheet.cargo.number==1 and sheet.cargo.visible,"方向键不换车")
	await _settle_sides()
	check(sheet.cargo.wings[0].position.x==0. and sheet.cargo.wings[1].position.x==sheet.cargo.SIDE and sheet.modulate.a==1.,"辎重两栏滑至最终位置")
	var before := _game.total_load()
	await _shop_drag("Pack_"+COAT,"Cargo",sheet.cargo)
	check(_game.train.quantity(1,COAT)==1 and _game.gear.bag.count(COAT)==1 and _game.train.quantity(2,COAT)==1 and is_equal_approx(_game.total_load(),before),"两车同一份货，数量与重量守恒")
	check(not sheet.cargo.motion.moving(),"拖放同一份辎重不重播进场")
	await _shot("WagonCargo")
	await _tap(KEY_F)
	check(not _world.sheet_open and _hero.is_processing_input() and not _hero.riding,"F 关闭后不误触上马")
	var p := _second.global_position
	await _stand(p+Vector3(2.3,0,-1.2),p)
	check(_line.target()==2,"面对第二辆车")
	await _tap(KEY_F)
	check(sheet.cargo.visible and sheet.cargo.number==2 and sheet.find_child("Unload_"+COAT,true,false)!=null,"第二辆车能取出第一辆车存的货")
	await _click("Load_"+COAT,sheet)
	check(_game.train.quantity(2,COAT)==2 and _game.train.quantity(1,COAT)==2 and _game.gear.bag.count(COAT)==0,"实点第二车装货")
	await _tap(KEY_ESCAPE)
	check(not _world.sheet_open and not _world.pause_menu.visible,"Esc 返回场景")
	await _tap(KEY_F)
	await _shop_drag("Cargo_"+COAT,"Bag",sheet.cargo)
	check(_game.train.quantity(2,COAT)==1 and _game.gear.bag.count(COAT)==1,"共用货单取回一件")
	_game.active_battle = true
	await create_timer(0.33).timeout
	check(not _world.sheet_open and _line.target()==0,"进入交战后关货单")
	_game.active_battle = false
	await _frames()
	await _tap(KEY_F)
	check(sheet.cargo.visible,"解除交战后可再开车")
	_hero.global_position += Vector3(4.0,0,0)
	sheet._move_cargo(2,COAT,true)
	check(not _world.sheet_open and _game.train.quantity(2,COAT)==1 and _game.gear.bag.count(COAT)==1,"离开车身旧点击不能转移货物")
	check(_game.gear.active_set=="war" and _game.gear.worn(COAT) and _game.gear.bag.count(COAT)==1,"出城已穿独立战装，取出的同款平民装仍是散件")
	_ctl._apply(false,true)
	print("[随军] 第 1 车货量 ",_game.train.quantity(1,COAT)," 第 2 车货量 ",_game.train.quantity(2,COAT))


func _march() -> void:
	var army := _game.armies
	for row in [["qin_t1_01",90],["qin_t2_01",62],["qin_t3_03",52],["qin_t4_01",30],["qin_t6_01",21]]:
		check(army.add_troops("player",row[0],row[1]),"加入样本 "+row[0])
	for entry in [["ga","杜衡","general"],["gb","卫岚","hero"],["gc","陆昭","hero"]]:
		check(army.register(entry[0],entry[1],entry[2],28,"player"),"独立人物 "+entry[0])
	await _frames(5)
	var ranks := _line.ranks
	check(ranks.soldiers==256 and ranks.companions.size()==3 and ranks._ranks.size()<=9,"256 兵和 3 名独立人物按外观批绘")
	var ticket := army.begin_battle("player",{"qin_t1_01":60},["ga"])
	await _frames(4)
	check(ranks.soldiers==196 and ranks.companions.size()==2 and "ga" not in ranks.companions,"已出场不重复绘制")
	check(army.settle("player",ticket.serial,{}),"结算归队")
	await _frames()
	check(ranks.soldiers==256 and ranks.companions.size()==3,"归队恢复队形")
	var p := _first.global_position
	await _overview(p+Vector3(22,0,0),Vector3(-36,18,30),"GateColumn")
	await _stand(p+Vector3(-7.0,0,10),p+Vector3(-7,0,60))
	var before := _first.revolutions
	await _key(KEY_W,true)
	await create_timer(2.1).timeout
	var count_cam := Camera3D.new()
	_world.add_child(count_cam)
	count_cam.global_position = p+Vector3(-22,20,35)
	count_cam.look_at(p+Vector3(17,0,4),Vector3.UP)
	count_cam.fov = 73.0
	count_cam.current = true
	await _frames(6)
	var t0 := Time.get_ticks_usec()
	var frames := 0
	while Time.get_ticks_usec()-t0<850000:
		await process_frame
		frames += 1
	var elapsed := (Time.get_ticks_usec()-t0)*0.000001
	_hero.camera_3d.current = true
	count_cam.queue_free()
	_face(_hero.global_position+Vector3(28,0,25))
	await create_timer(1.4).timeout
	await _key(KEY_W,false)
	await create_timer(0.9).timeout
	check(not _line.waiting and _first.global_position.distance_to(p)>4.0 and _first.revolutions>before,"实走和转弯后车轮滚动随队离开")
	check(_first.global_position.distance_to(_hero.global_position)<14.0 and _first.global_position.distance_to(_hero.global_position)>4.0,"停在身后留出走近空间")
	var cart := _first.global_position
	if DisplayServer.get_name()!="headless":
		var nearest := _spacing()
		check(nearest>0.68,"转弯后没有成排重叠")
		print("[随军] 转弯后最近间距 ",nearest," 米，俯视行军短采样 ",roundi(frames/elapsed)," 帧/秒")
	print("[随军] ",ranks.soldiers," 兵 ",ranks.companions.size()," 人物 ",_line.cars.size()," 车 ",ranks._ranks.size()," 批；移动采样 ",frames," 帧 / 0.85 秒；车轮 ",_first.revolutions-before," 圈；车距 ",_first.global_position.distance_to(_hero.global_position))
	await _overview(cart+Vector3(12,0,-9),Vector3(-28,16,31),"FieldMarch")
	await _stand(cart+_first.global_basis.x*2.36,cart)
	await create_timer(0.4).timeout
	check(_line.target()==1 and _first.global_position.distance_to(cart)<0.3,"野外回身走向车厢，马车不后退")
	await _shot("WagonInField")
	await _commands()
	await _tap(KEY_F)
	check(_world.sheet_open and _world.sheet_panel.cargo.number==1,"野外也能打开同一辆车")
	await _tap(KEY_ESCAPE)
	await _stand(_center+Vector3(0,0,1496),p)
	check(_line.waiting and _second.global_position.z>_center.z+1500.0 and _line.target()==0 and _line.escort.car_number==1 and _line.escort.members.size()==2,"重新进城，伙伴带一车，余车留在城外")
	await _tap(KEY_TAB)
	check(_ctl.town_menu.expanded and not _world.sheet_open,"回城 Tab 仍然只开城务")
	await _tap(KEY_ESCAPE)


func _commands() -> void:
	var armies := _game.armies
	var menu := _world.commands
	var ranks := _line.ranks
	await _tap(KEY_P)
	var panel := _world.sheet_panel
	await _click("ManageGroups",panel)
	await _click("Group5",panel)
	panel._division_name.text = "前队"
	await _click("SaveName",panel)
	await _click("Assign_qin_t1_01",panel)
	check(armies.division("qin_t1_01")==5 and armies.division_name(5)=="前队","实点名册改名与编组")
	await _shot("Groups")
	await _tap(KEY_ESCAPE)
	var kit := _game.gear.snapshot()
	await _tap(KEY_KP_5)
	check(not menu.visible,"小键盘不指挥")
	await _tap(KEY_9)
	check(menu.visible and menu.selected==0 and not menu.counts.has(9),"空组视为全军")
	await _tap(KEY_5)
	check(menu.visible and menu.selected==5 and menu.counts.get(5)==90,"选中自定编组")
	await _tap(KEY_F2)
	await _shot("Formation")
	await _tap(KEY_F6)
	check(not menu.visible and ranks.orders.get(5,{}).get("shape")==5 and ranks.orders.size()==1,"仅前队变楔阵")
	await _tap(KEY_5)
	await _tap(KEY_F1)
	var before:float = _hero.cam_yaw
	await _move(Vector2(75,125))
	await _frames(3)
	check(menu.visible and menu.page==1 and is_finite(menu.aim.x) and absf(before-_hero.cam_yaw)>0.02,"F1 后镜头自由瞄准")
	await _shot("Orders")
	var aim := menu.aim
	await _tap(KEY_F1)
	var dest:Vector2 = ranks.orders.get(5,{}).get("target",Vector2.INF)
	check(not menu.visible and dest.distance_to(Vector2(aim.x,aim.z))<1.0,"第二次 F1 确认地面")
	var old := ranks._centroid(5)
	await create_timer(0.6).timeout
	check(ranks._centroid(5).distance_to(dest)<old.distance_to(dest),"前队实际向指定位置移动")
	await _tap(KEY_0)
	await _tap(KEY_F1)
	await _tap(KEY_F2)
	check(not menu.visible and ranks.orders[5].follow and _game.gear.snapshot()==kit,"全军跟随，装备不变")
	await _tap(KEY_1)
	await _tap(KEY_ESCAPE)
	check(not menu.visible and not _world.pause_menu.visible,"取消指挥不暂停")
	ranks.regroup()
	_face(_first.global_position)
	await _frames(5)


func _spacing() -> float:
	# 渲染实例关闭时不从空的虚拟渲染器回读变换。
	if DisplayServer.get_name()=="headless":
		return INF
	var points := PackedVector3Array()
	var best := INF
	for group: MultiMeshInstance3D in _line.ranks._ranks.values():
		for i in group.multimesh.instance_count:
			var p := group.multimesh.get_instance_transform(i).origin
			for q in points:
				best = minf(best,p.distance_squared_to(q))
			points.append(p)
	return sqrt(best)


func _overview(target_: Vector3, offset: Vector3, title: String) -> void:
	if DisplayServer.get_name()=="headless" or _shots=="":
		return
	var cam := Camera3D.new()
	_world.add_child(cam)
	cam.global_position = target_+offset
	cam.look_at(target_,Vector3.UP)
	cam.fov = 56
	cam.current = true
	var hidden := []
	for layer in [_world.ui_layer,_hero.get_node("PlayerHUD"),_world.get_node("UI")]:
		if layer.visible:
			hidden.append(layer)
			layer.hide()
	await create_timer(0.42).timeout
	await _shot(title)
	for layer in hidden:
		layer.show()
	_hero.camera_3d.current = true
	cam.queue_free()


func _travel_check() -> void:
	var dest := _game.region.place("qm22")
	if dest.is_empty() or dest.name!="栎阳":
		for option: Dictionary in _game.routes("xianyang"):
			if _game.region.place(option.id).name=="栎阳":
				dest = _game.region.place(option.id)
				break
	if not check(dest.get("name")=="栎阳","获取栎阳真实坐标"):
		return
	await _world._travel_ll(Vector2(dest.lon,dest.lat),true)
	await _frames(12)
	var place := _world.recruit_street.place
	var delta: Vector3 = _second.global_position-place.center
	var party := _line.escort
	check(_line.waiting and _line.cars.size()==2 and _ctl.town().name=="栎阳" and delta.z>place.half and delta.x>20.0,"去栎阳后另一辆仍候在瓮城侧门外")
	check(_game.train.quantity(1,COAT)==1 and party.car_number==1 and party.members.size()==2 and not party.members.has("ga"),"只有两位伙伴随行，牵原车入城")
	check(_line.ranks.companions==["ga"] and _line.ranks.soldiers==256,"城外只留将领和士兵，不重复绘制伙伴")
	check(_first.global_position.distance_to(_hero.global_position)<13. and _line.target()==0,"伙伴车在附近但不贴身，不能远程打开")
	var p := _first.global_position
	var side := _first.global_basis.x
	if DisplayServer.get_name()!="headless" and _shots!="":
		_world.world_time.advance(fposmod(680.-_world.clock_min,1440.))
		_world._update_sun()
	await _overview(p+Vector3.UP,Vector3(-7,3.2,8),"CompanionCart")
	await _stand(p+side*2.2,p)
	await _tap(KEY_F)
	if check(_world.sheet_open and _world.sheet_panel.cargo.number==1 and _world.recruit_street.inside(),"城内对准牵来的车打开辎重"):
		check(_game.train.quantity(1,COAT)==1 and _world.sheet_panel.find_child("Unload_"+COAT,true,false)!=null,"城内可见原车队货物")
		await _tap(KEY_ESCAPE)
	p = _second.global_position
	await _stand(p-_second.global_basis.x*2.2,p)
	await _tap(KEY_F)
	check(_world.sheet_open and _world.sheet_panel.cargo.number==2,"出门从另一辆车打开同一份货单")
	await _click("Unload_"+COAT,_world.sheet_panel)
	check(_game.gear.bag.count(COAT)>=1 and _game.train.quantity(1,COAT)==0,"从城外另一辆实际取回同件衣物")
	await _tap(KEY_F)
	print("[随军] 栎阳车位相对城心 ",delta," 货物取回数量 ",_game.gear.bag.count(COAT))


func _town_check() -> void:
	await _world._travel_ll(Vector2(109.2,34.4),true)
	await _frames(10)
	var place := _world.recruit_street.place
	if not check(place.get("id")=="v3_ch_003" and _line.waiting,"抵达戏镇"):
		return
	var home: Vector3 = place.center
	var half := float(place.half)
	await _stand(home+Vector3(0,0,-half+3),home+Vector3(0,0,-60))
	var p := _second.global_position
	check(p.z<home.z-half-4.0 and _line.escort.car_number==1 and _line.target()==0,"从另一侧出镇，余车停在北街口外")
	await _stand(p-_second.global_basis.x*2.15,p)
	await _tap(KEY_F)
	check(_world.sheet_open and _world.sheet_panel.cargo.number==2 and _line.escort.members.is_empty(),"离城后伙伴归队，镇外可以照常交互")
	await _tap(KEY_ESCAPE)
	await _stand(home+Vector3(0,0,-half-36.0),home+Vector3(0,0,-130))
	await create_timer(1.5).timeout
	check(not _line.waiting and _second.global_position.distance_to(p)>2.0,"往北离镇也能带走队伍")
	print("[随军] 戏镇北街口 ",p-home," 离镇后车队跟进 ",_first.global_position.distance_to(p)," 米")
