extends "res://tests/gameplay/campaign_scene_test.gd"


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
	if not check(_world.journey != null and not _world._save_read_only and _world.recruit_dialog.visible, "启动并接入主场景"):
		quit(1)
		return
	_ctl = _world.journey
	_book = _ctl.book
	_game = _world.campaign
	_hero = _world.player
	await _click("Origin2", _world.recruit_dialog)
	await _click("Root0", _world.recruit_dialog)
	await _click("ConfirmOrigin", _world.recruit_dialog)
	await _frames(12)

	var street := _world.recruit_street
	var town := street.place
	if not check(town.get("id")=="v3_ch_003" and street.vendors.has(2),"戏镇马厩"):
		quit(1)
		return
	var shop: Dictionary = town.shops[0]
	await _stand(shop.at+shop.facing*2.1,shop.at)
	if not check(street.focus().get("shop",{})==shop,"正对兵甲铺"):
		quit(1)
		return
	check(not street.vendors[0].label.visible and _hero.town_prompt.contains("交谈") and _hero.mount_prompt.visible,"姓名默认隐藏，交谈位于画面下方")
	check(_hero.mount_prompt.text=="交谈" and _hero.focus_hud.subject==street.vendors[0].label.text,"键帽、交谈动作、当前商人分开排版")
	await _shot("Street")
	await _key_state(KEY_ALT,true)
	await _frames(9)
	check(street.vendors[0].label.visible and not street.vendors[0].label.text.contains("交谈"),"Alt 按住只看头顶姓名")
	await _shot("StreetNames")
	await _key_state(KEY_ALT,false)
	check(not street.vendors[0].label.visible and _hero.town_prompt!="","松开后不消失交谈提示")
	await _key_state(KEY_F,true)
	var grain: Dictionary = town.shops[1]
	await _stand(grain.at+grain.facing*2.,grain.at)
	await _key_state(KEY_F,false)
	check(not _book.visible and not _world.recruit_dialog.visible,"松开前换人不会聊错")
	await _stand(shop.at+shop.facing*2.2,shop.at)
	var before: Camera3D = root.get_camera_3d()
	await _tap(KEY_F)
	if not check(is_instance_valid(_book.talk) and _book.page=="talk" and _book.trade==null and paused,"先交谈不直接进商铺"):
		quit(1)
		return
	await create_timer(.68).timeout
	check(_hero.visible and root.get_camera_3d()==before,"交谈保持第三人称，原镜头跟随")
	var focus := before.unproject_position(_book.talk.actor.global_position+Vector3.UP*1.36)
	check(absf(focus.x/root.size.x-.5)<.06,"商贩居中")
	await _shot("Talk")
	await _key_state(KEY_ALT,true)
	await _shot("TalkName")
	await _key_state(KEY_ALT,false)
	await _click("Talk_news")
	check(_book.talk._subtitle.text!="","询问传闻")
	await _tap(KEY_B)
	await _tap(KEY_T)
	check(_book.page=="talk" and not _world.wait_menu.visible,"对话期间屏蔽其他页面")
	await _click("Talk_bargain")
	check(_book.talk.negotiated and _book.talk._subtitle.text.contains("钱"),"当面议价")
	await _click("Talk_trade")
	if not check(_book.trade!=null,"只有选择看货才入铺"):
		quit(1)
		return
	var order := _book.trade.order
	var id := "w_arrow_t1"
	var prior := _game.money.gold
	var left := order.stock(id)
	var price := order.price(id)
	check(order.vendor=="arms" and order.discount>0 and not order.in_store("cart") and order.in_store(id),"本摊货物与议价")
	await _shot("Stall")
	await _drag_trade(id,0)
	await _click("Complete")
	check(_game.money.gold==prior-price and _book.page=="talk" and _book.talk.visible and _book.trade==null,"按议价成交并原地继续对话")
	await _tap(KEY_ESCAPE)
	await _frames()
	check(not paused and _book.talk==null and root.get_camera_3d()==before and _hero.visible and not _world.pause_menu.visible,"离开恢复玩家、镜头和控制")
	await _store()
	check(_book.trade.order.stock(id)==left-1 and _book.trade.order.discount==0 and _book.trade.order.in_store("cart"),"集市保留同笔库存变化，没有议价优惠")
	await _tap(KEY_ESCAPE)
	var stable: Dictionary = town.shops[2]
	await _stand(stable.at+stable.facing*2.,stable.at)
	await _tap(KEY_F)
	await _click("Talk_trade")
	if not check(_book.trade!=null and _book.trade.order.vendor=="stable","马贩独立货架"):
		quit(1)
		return
	await _shot("HorseCounter")
	await _drag_trade("horse_riding",0)
	await _click("Complete")
	check(_game.stables.pending(town.id).size()==1 and _book.page=="talk","未成军留厩")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_I)
	await _click("Item_horse_ticket_m1")
	await _shot("Ticket")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_F)
	await _click("Talk_redeem")
	check(_game.stables.available("m1") and _game.stables.pending().is_empty() and _book.find_child("Talk_redeem",true,false)==null,"原厩凭券领马并核销")
	await _tap(KEY_ESCAPE)
	await _horse_steps(stable)
	print("[街头交谈] 核对 ",_checks," 项，失败 ",_errors)
	print("[街头交谈] ","PASS" if _errors==0 else "FAIL")
	quit(0 if _errors==0 else 1)


func _horse_steps(stable: Dictionary) -> void:
	var yard := _world.remounts
	if not check(yard.offered.has("m1") and yard.horses.has("m1") and not yard.departing.has("m1"),"领出到城内的马从城外队列移除"):
		return
	var h = yard.horses.m1
	var gear := _game.gear
	var armor := "ma_bard_t2"
	var other := "ma_bard_t4"
	var cargo := other
	_game.train.count += 1
	check(gear.add(armor) and gear.add(cargo) and _game.transfer_cargo(1,cargo,true).ok,"行囊轻甲，辎重重甲")
	await _stand(h.global_position+Vector3.LEFT*1.65,h.global_position)
	var wheel := _world.horse_wheel
	if not check(_hero._find_mount_target().get("horse")==h and _hero.town_prompt=="","对准厩前马匹"):
		return
	check(_hero.mount_prompt.text=="上马" and _hero.focus_hud.subject==_game.market.animals.horse_riding.name and _hero.focus_hud._marked==h,"上马提示对应实际马种，轮廓只标记该马")
	await _shot("Mount")
	await _key_state(KEY_F,true)
	await create_timer(.42).timeout
	if not check(wheel.visible and wheel.entries.size()==2 and wheel.entries[0]=="" and armor in wheel.entries and cargo not in wheel.entries,"长按 F 仅列本马和行囊"):
		await _key_state(KEY_F,false)
		return
	await _shot("HorseWheel")
	await _wheel_to(wheel.entries.find(armor))
	await _shot("HorseWear")
	await _key_state(KEY_F,false)
	check(not _hero.riding and not paused and not wheel.visible and h._barding_id==armor and _game.stables.barding("m1",gear)==armor,"松 F 只换目标马甲，不能误上马")
	check(not gear.worn(armor) and gear.bag.count(armor)==0 and _game.train.quantity(1,cargo)==1,"原马未穿甲，辎重不动")
	await _key_state(KEY_F,true)
	await create_timer(.42).timeout
	check(wheel.visible and wheel.entries[0]==armor,"已穿马甲在正上方")
	if wheel.visible:
		await _wheel_to(0)
		await _shot("HorseRemove")
		await _tap(KEY_ESCAPE)
	await _key_state(KEY_F,false)
	check(h._barding_id==armor and not _hero.riding and not paused,"取消不卸甲")
	await _key_state(KEY_F,true)
	await create_timer(.42).timeout
	if wheel.visible:
		await _wheel_to(0)
	await _key_state(KEY_F,false)
	check(h._barding_id=="" and gear.bag.count(armor)==1,"上划卸回行囊")
	check(_game.execute(_ctl.town().id,"pack").ok and gear.add(other),"有驮具后可随身携带两副马甲")
	await _key_state(KEY_F,true)
	await create_timer(.42).timeout
	check(wheel.visible and wheel.entries.size()==3 and wheel.entries.has(other),"行囊两种马甲各列一次，辎重同款不重复")
	if wheel.visible:
		await _wheel_to(wheel.entries.find(other))
		await _shot("WheelChoice")
	await _key_state(KEY_F,false)
	check(h._barding_id==other and _game.train.quantity(1,other)==1,"换上行囊重甲，车上同款未被使用")
	await _tap(KEY_F)
	for i in 6*Engine.physics_ticks_per_second:
		if _hero.riding and not _hero.is_mounting:
			break
		await physics_frame
	if not check(_hero.riding and not _hero.is_mounting and _hero.mount_horse==h and _game.stables.selected=="m1" and not yard.offered.has("m1"),"短按骑上提领的马"):
		return
	_face(stable.at)
	_hero.cam_pitch = -.32
	_hero.camera_pivot.rotation.x = -.32
	await _frames(16)
	var street := _world.recruit_street
	if street.service()!="market":
		var space := _hero.get_world_3d().direct_space_state
		for dy: float in [1.35,1.5,1.63]:
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(h.global_position+Vector3.UP*2.12,street.vendors[2].actor.global_position+Vector3.UP*dy,1,[_hero.get_rid(),h.get_rid()]))
			if not hit.is_empty():
				print("[遮挡] ",dy," ",hit.collider.get_path()," ",hit.position," ",hit.shape," 角色 ",street.vendors[2].actor.global_position)
		print("[厩前] 马 ",h.global_position," 骑手 ",_hero.global_position," 商人 ",stable.at," 朝向 ",-_hero.camera_3d.global_basis.z," 对准分数 ",street._score(_hero.camera_3d,stable.at)," 范围 ",street._can_talk(street.vendors[2])," 速度 ",h.speed," 上马 ",_hero.is_mounting," 下马 ",_hero.is_dismounting," 遮挡 ",not street._clear_path(h.global_position+Vector3.UP*2.,street.vendors[2].actor.global_position+Vector3.UP*1.35))
	await _shot("RideTalk")
	check(_world.recruit_street.service()=="market","骑乘停稳可对准马贩")
	await _tap(KEY_F)
	if check(_book.talk!=null and _book.talk.subject.role=="stable" and _hero.riding,"骑马交谈不下马"):
		await _click("Talk_trade")
		check(_book.trade.order.mounted and _book.trade._slots.has("马甲"),"马厩能给当前马试甲")
		await _tap(KEY_ESCAPE)
		await _tap(KEY_ESCAPE)
	check(_game.armies.add_troops("player","qin_t1_01",1),"一人组成部队")
	await _store()
	if not check(_book.trade!=null,"带队从集市买马"):
		return
	await _drag_trade("horse_riding",0)
	await _click("Complete")
	await _frames(5)
	check(yard.departing.has("m2") and _game.stables.pending().is_empty(),"不领新马也自动去营地")
	if yard.departing.has("m2"):
		var where: Vector3 = yard.horses.m2.global_position
		await _frames(22)
		check(where.distance_to(yard.horses.m2.global_position)>.1,"马匹确实沿街行走")
		yard.tick(100.)
		yard.tick(1.)
		check(not yard.departing.has("m2") and yard.horses.m2.global_position.z>_world.recruit_street.place.center.z+52.,"出城随队")
	var n := 0
	for horse in get_nodes_in_group("horse"):
		n += int(horse.horse_id=="m1")
	check(n==1 and yard.horses.m1==_hero.mount_horse and not yard.departing.has("m1"),"所骑马不在队伍重复实例化")
	await _store()
	if not check(_book.trade!=null and _book.trade.order.stock("horse_riding")==1,"随队马与试骑马都占用实际售出库存"):
		return
	await _drag_trade("horse_riding",0)
	await _click("Complete")
	await _frames(4)
	var second = yard.horses.m2
	var third = yard.horses.m3
	await _tap(KEY_F)
	if not check(is_instance_valid(_book.talk) and _book.talk.subject.role=="stable","仍在马背上与原厩交谈"): return
	await _click("Talk_redeem")
	check(not _book.find_child("Talk_lead_m1",true,false) and _book.find_child("Talk_lead_m2",true,false)!=null and _book.find_child("Talk_lead_m3",true,false)!=null,"马籍选择不列正在骑的马")
	await _shot("MountList")
	await _tap(KEY_ESCAPE)
	check(is_instance_valid(_book.talk) and not yard.offered.has("m3") and yard.departing.has("m3"),"暂不牵马仍和马贩交谈，马继续出城")
	await _click("Talk_redeem")
	await _click("Talk_lead_m3")
	check(yard.offered.has("m3") and not yard.offered.has("m2") and not yard.departing.has("m3"),"按选择单独牵回第三匹")
	check(yard.horses.m3==third and yard.horses.m2==second and _hero.mount_horse==h and _game.stables.selected=="m1","沿用原有马匹，保持正在骑乘的一匹")
	var seen := {}
	for horse in get_nodes_in_group("horse"):
		seen[horse.horse_id] = int(seen.get(horse.horse_id,0))+1
	check(seen.get("m1",0)==1 and seen.get("m2",0)==1 and seen.get("m3",0)==1 and not yard.claimable(_world.recruit_street.place.id).has("m3"),"同一马籍只出现一次，牵出的马不再列为可领")
	await _tap(KEY_ESCAPE)
	# 普通商人也能在马上对话，骑手看向对方时不能抢成下马。
	var arms: Dictionary = street.place.shops[0]
	var target: Vector3 = arms.at + arms.facing * 2.6
	h.global_position = Vector3(target.x, _world._column_ground(target.x,target.z)+.06,target.z)
	h.speed = 0.0
	h.velocity = Vector3.ZERO
	await _frames(20)
	_face(arms.at)
	_hero.cam_pitch = -.39
	_hero.camera_pivot.rotation.x = -.39
	await _frames(14)
	check(street.focus().get("shop",{})==arms and _hero.town_prompt.contains("交谈"),"骑马对准普通商人")
	await _key_state(KEY_F,true)
	_hero.cam_pitch = -1.25
	_hero.camera_pivot.rotation.x = -1.25
	await _frames(9)
	check(street.focus().is_empty() and _hero._can_dismount(), "商人身边低头看马才切换为下马")
	check(_hero.mount_prompt.text=="下马" and _hero.focus_hud.subject==_game.market.animals.horse_riding.name,"下马沿用坐骑名和底部键帽")
	await _shot("Dismount")
	await _key_state(KEY_F,false)
	check(_hero.riding and not _hero.is_dismounting and not is_instance_valid(_book.talk), "按住 F 改看坐骑不误下马")
	_hero.cam_pitch = -.39
	_hero.camera_pivot.rotation.x = -.39
	await _frames(10)
	await _tap(KEY_F)
	check(is_instance_valid(_book.talk) and _hero.riding and not _hero.is_dismounting,"马上按 F 交谈且不下马")
	if is_instance_valid(_book.talk):
		await _tap(KEY_ESCAPE)


func _wheel_to(index: int) -> void:
	var wheel := _world.horse_wheel
	var mm := InputEventMouseMotion.new()
	mm.relative = Vector2.UP.rotated(TAU*index/wheel.entries.size())*168.
	Input.parse_input_event(mm)
	await _frames(4)
	check(wheel.selected==index,"马甲轮盘方向 "+str(index))


func _key_state(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	event.alt_pressed = down and code==KEY_ALT
	Input.parse_input_event(event)
	await _frames(3)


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
