extends "res://tests/gameplay/town_talk_scene_test.gd"
## 城务、街门、暂停世界中的步行与真实战役收支。仅在隔离的新局运行。
const Interior := preload("res://scripts/ui/town/town_room.gd")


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

	await _click("Origin2",_world.recruit_dialog)
	await _click("Root0",_world.recruit_dialog)
	await _click("ConfirmOrigin",_world.recruit_dialog)
	await _frames(12)
	var shops: Array = _world.recruit_street.place.get("shops",[])
	var inns: Array = shops.filter(func(row):return row.role=="inn")
	var wine: Array = shops.filter(func(row):return row.role=="tavern")
	if not check(_ctl.town().get("id")=="xianyang" and inns.size()==6 and wine.size()==6,"都城六肆六店"):
		quit(1)
		return
	await _tavern(wine)
	if _errors==0:
		await _lodging(inns)
	if _errors==0:
		await _offices()
	if _errors==0:
		await _street_entry(wine[0])
	print("[入室] 核对 ",_checks," 项，失败 ",_errors)
	print("[入室] ","PASS" if _errors==0 else "FAIL")
	quit(0 if _errors==0 else 1)


func _point_icon(icon: Control) -> void:
	var event := InputEventMouseMotion.new()
	event.position = icon.get_global_transform_with_canvas()*(icon.size*.5)
	event.global_position = event.position
	Input.parse_input_event(event)
	await _frames(4)


func _branch_click(code: String) -> bool:
	var menu := _ctl.town_menu
	await create_timer(.18).timeout
	check(menu.expanded and menu.is_visible_in_tree() and menu.branch!=null and not _book.visible,"一级菜单仍可见 "+code)
	if code.begins_with("Venue_"):
		var card := menu.find_child(code,true,false) as Button
		if not check(is_instance_valid(card) and card.visible,"点击店铺空白 "+code):
			return false
		await _mouse(MOUSE_BUTTON_LEFT,card.get_global_transform_with_canvas()*Vector2(58,66))
		return true
	return await _click(code,menu)


func _in_bounds(panel: Control) -> bool:
	var view := root.get_visible_rect().size
	var lower := panel.get_global_transform_with_canvas()*panel.size
	return lower.x<=view.x+.5 and lower.y<=view.y+.5


func _talk_by_icon(cards, ix: int, who: Dictionary, chamber: bool, shot: String) -> bool:
	var shop_ref: String = cards._options[0].get_meta("address")
	var art: Control = cards._figures[ix].icon
	await _mouse(MOUSE_BUTTON_LEFT,art.get_global_transform_with_canvas()*(art.size*.5))
	await _frames(8)
	if not check(is_instance_valid(_book.talk) and _book.talk.subject.id==who.id and _book.talk.subject.name==who.name,"点击人形只找本人 "+who.name):
		return false
	var inside := _book.venues.room
	check(inside.shop.ref==shop_ref and inside.residents.has(who.id) and inside._listening,"跳到正确的门牌和说话人")
	check((inside.hall.has_node("Solid_Bed") and inside.hall.has_node("LampA"))==chamber,"本人在所在房间，前堂与客房分开")
	if chamber:
		check(inside.private_guest.bed==who.bed and inside.residents.size()==1 and inside.hall.has_node("Lodger"),"单独客房只接待该铺位的人")
	await create_timer(.67).timeout
	check(inside.visitor.visible and inside._stage.get_camera_3d()==inside._eye,"交谈沿用室内第三人称")
	if chamber:
		check(inside._eye.position.z<inside.point("Exit").z and inside._eye.position.z>inside.visitor.position.z,"客房取景留在门内、玩家身后")
	if shot!="":
		await _shot(shot)
	await _tap(KEY_ESCAPE)
	await create_timer(.45).timeout
	return check(_book.talk==null and _book.venues==null and not paused and _ctl.town_menu.expanded and is_instance_valid(_ctl.town_menu.branch) and _ctl.town_menu.branch._selection==0,"直接拜访结束回到原店卡片")


func _tavern(wine: Array) -> void:
	var outside: Vector3 = _hero.global_position
	var original := root.get_camera_3d()
	await _town_option("tavern")
	if not check(not _book.visible and _ctl.town_menu.branch!=null and not paused and _ctl.town_menu.branch._options.size()==wine.size(),"酒肆目录"):
		return
	await create_timer(.46).timeout
	var list := _ctl.town_menu.branch
	var town := _ctl.town_menu
	check(town._buttons[3].size.x<town._buttons[1].size.x-40. and town._buttons[1].position.x==0.,"选项贴左，已展开项向左收进")
	check(list._across==(6 if root.size.aspect()>=1.75 else 3),"宽屏一行六家，窄屏均分两行")
	for b in list._options:
		var goal := Vector2.ONE*list.SIDE
		var bottom := b.get_global_transform_with_canvas()*b.size
		check(b.size.is_equal_approx(goal) and _in_bounds(b) and b.position.x>=-.02 and b.position.y>=-.02,"方格等大且整张入屏 "+str(b.size)+" 右下 "+str(bottom))
	check(_in_bounds(list) and list.position.x>=_ctl.town_menu._choices.size.x,"方格紧贴一级菜单，全部在视窗内")
	check(not list._hint.visible and list._figures.size()>=18,"首次只显示来客人形")
	for node: Node in list._options[0].get_children():
		check(not (node is Label and (node.text.contains("伙伴") or node.text.contains("掌柜") or node.text.contains("季蘅") or node.text.contains("雇佣兵"))),"人名身份只在悬停时显示")
	await _shot("TavernDirectory")
	await _point_icon(list._figures[1].icon)
	check(list._lit==1 and list._hint.visible and list._title.text.contains("季蘅") and list._detail.text.contains("医术") and _in_bounds(list._hint),"悬停看本人的身份和费用")
	check(not list._hint.get_global_rect().intersects(list._figures[2].icon.get_global_rect()),"悬停不挡旁边的佣兵")
	for card in list._options:
		check(not card.get_global_rect().intersects(list._hint.get_global_rect()),"酒肆简介不遮店名和人形")
	await _shot("TavernPeek")
	var art: Control = list._figures[1].icon
	check(art.get_global_rect().get_center().distance_to(list._hint.get_global_rect().get_center())<310.*town.scale.x,"提示就在人形旁边")
	var target: Dictionary = _game.visits.list(_game,wine[0])[1]
	if not await _talk_by_icon(list,1,target,false,"DirectGuest"): return
	list = _ctl.town_menu.branch
	await _point_icon(list._figures[0].icon)
	check(list._title.text.contains(wine[0].owner),"悬停掌柜查看固定姓名")
	await _point_icon(_ctl.town_menu._choices)
	check(not list._hint.visible,"移开收起简介")
	var configured: Array = _game.market.config.inn.beds
	_game.market.config.inn.beds = [35]
	await _click("Town_inn",_ctl.town_menu)
	_game.market.config.inn.beds = configured
	await create_timer(.18).timeout
	check(_ctl.town_menu.expanded and _ctl.town_menu.branch.kind=="inn" and not _book.visible,"在一级直接换旅店")
	await _check_bed_pages()
	await _click("Town_tavern",_ctl.town_menu)
	await create_timer(.18).timeout
	list = _ctl.town_menu.branch
	await _tap(KEY_RIGHT)
	await _tap(KEY_DOWN)
	check(list._selection==(1+list._across if list._across<6 else 2),"方向键按实际列数移动")
	await _branch_click("Venue_tavern0")
	await _frames(12)
	if not check(is_instance_valid(_book.venues),"选格开门"): return
	var r := _book.venues.room
	if not check(r!=null and r.shop==wine[0] and r.hall.get_node("Solid_Desk")!=null,"方格进入对应酒肆"):
		return
	var host_id: String = wine[0].ref
	var guest := _game.visitor(_ctl.town().id)
	check(r.residents[host_id].who.name==wine[0].owner and r.residents.has(guest.id),"掌柜和伙伴")
	check(r._stage.get_world_3d()!=root.get_world_3d() and root.get_camera_3d()==original,"室内镜头与街道隔离")
	check(r._blocked(r.point("Solid_Desk")) and not r._blocked(r.point("Start")),"柜台阻挡、入口畅通")
	var street_pos: Vector3 = _hero.global_position
	var begin := r.visitor.position
	await _shot("Tavern")
	await _key_state(KEY_ALT,true)
	await _shot("TavernNames")
	check(r.residents[host_id].label.visible and r.residents[guest.id].label.visible,"Alt 看室内来客")
	await _key_state(KEY_ALT,false)
	await _key_state(KEY_W,true)
	await create_timer(.52).timeout
	await _key_state(KEY_W,false)
	await create_timer(.17).timeout
	print("[入室] 室内步行 ",begin," 到 ",r.visitor.position," 开菜单 ",outside," 进店 ",street_pos," 走动后 ",_hero.global_position)
	check(r.visitor.position.z<begin.z-.6,"室内按实际时间步行")
	check(_hero.global_position.distance_to(street_pos)<.001,"室内走动期间街上角色原地不动")
	check(Vector2(outside.x,outside.z).distance_to(Vector2(street_pos.x,street_pos.z))<.025,"菜单进入室内不改变街面位置")
	await _person(r,guest.id)
	if not check(is_instance_valid(_book.talk) and _book.talk.subject.id==guest.id,"F 只对选中的伙伴说话"):
		return
	await create_timer(.82).timeout
	check(r.visitor.global_basis.z.normalized().dot(r.visitor.global_position.direction_to(_book.talk.actor.global_position))>.98,"室内从侧面开口，双方自然转身相向")
	await _shot("GuestConversation")
	await _click("Talk_meet")
	check(_game.visitor(_ctl.town().id).known,"结识")
	await _click("Talk_hero")
	check(_game.visitor(_ctl.town().id).joined and _book.find_child("Talk_hero",true,false)==null,"邀入一次")
	await _tap(KEY_ESCAPE)
	check(not r.residents.has(guest.id) and _book.talk==null and _book.page=="tavern","回房，伙伴离席")
	await _person(r,host_id+"/merc0")
	var gold := _game.money.gold
	await _click("Talk_employ")
	check(_game.armies.soldier_count()==1 and gold-_game.money.gold==int(_game.market.config.tavern.mercenary_fee),"雇佣一人入队")
	await _tap(KEY_ESCAPE)
	check(not r.residents.has(host_id+"/merc0"),"离店佣兵不会重复")
	await _person(r,host_id+"/worker")
	gold = _game.money.gold
	await _click("Talk_employ")
	check(_game.money.gold==gold and _book.talk._subtitle.text.contains("没有"),"无伤员工人不收费")
	await _tap(KEY_ESCAPE)
	await _person(r,host_id)
	await _click("Talk_visitors")
	check(_book.talk._subtitle.text.contains("工人") and not _book.talk._subtitle.text.contains(guest.name),"掌柜按当下来客答复")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_ESCAPE)
	check(_ctl.town_menu.expanded and _ctl.town_menu.branch!=null and _ctl.town_menu.branch._options.size()==wine.size() and not paused,"回到原城务目录")
	await _tap(KEY_ESCAPE)
	check(_ctl.town_menu.expanded and _ctl.town_menu.branch==null,"只折叠二级菜单")
	await _tap(KEY_ESCAPE)
	check(not paused and _book.venues==null and _hero.visible and _hero.is_processing_input(),"退出后还原")


func _person(r: Interior, id: String) -> void:
	if not check(r.residents.has(id),"室内有人 "+id): return
	var p: Vector3 = r.residents[id].actor.position
	var v := Vector3(-signf(p.x),0,.12).normalized() if absf(p.x)>2. else Vector3.BACK
	r.visitor.position = p+v*(1.8 if absf(p.x)>2. else 2.32)
	r._yaw = atan2(v.x,v.z)
	r._pitch = -.098
	r._view()
	await _frames(3)
	if not check(r._focus==id,"对准室内人物 "+id+" 实际 "+r._focus):
		return
	await _tap(KEY_F)
	await _frames(3)


func _check_bed_pages() -> void:
	var cards := _ctl.town_menu.branch
	var first := cards._options[0]
	var page := first.get_node_or_null("BedPage") as Button
	if not check(page!=null and page.text.begins_with("1/3") and first.get_meta("people").size()==17,"三十五铺分页，店主与首批十六铺"):
		return
	await _point_icon(cards._figures[1].icon)
	check(cards._hint.visible,"翻页前查看第一铺")
	for start: int in [16,32,0]:
		await _click("BedPage",first)
		if not check(_ctl.town_menu.branch==cards and _book.venues==null and first.get_meta("offset")==start and not cards._hint.visible,"翻页留在原格、收起旧住客提示"):
			return
		var count := 0
		for i in range(1,17):
			count += int(cards._figures[i].icon.visible)
		check(count==mini(16,35-start),"最后一页只画余下的三枚人形")
		await _point_icon(cards._figures[1].icon)
		var caption: String = cards._title.text+cards._detail.text
		check(cards._hint.visible and caption.contains("第 %d 铺"%(start+1)),"翻页后看本页正确铺位")
		if start==32:
			await _point_icon(cards._figures[10].icon)
			check(not cards._hint.visible,"末页空处不显示上一页的客人")
	await _point_icon(page)
	for step in 18:
		await _tap(KEY_SPACE)
	check(first.get_meta("offset")==16 and cards._lit==1 and (cards._title.text+cards._detail.text).contains("第 17 铺"),"用键盘连看时顺次查看下一页第一铺")


func _lodging(inns: Array) -> void:
	var shop: Dictionary = inns[0]
	var rate := _game.visits.lodging(_game,shop)
	_hero.health = 26.
	await _town_option("inn")
	if not check(_ctl.town_menu.branch!=null and _ctl.town_menu.branch._options.size()==6 and not _world.wait_menu.visible,"旅店在城务上展开"):
		return
	await create_timer(.25).timeout
	await _shot("InnDirectory")
	var cards := _ctl.town_menu.branch
	check(_in_bounds(cards) and cards._options[0].get_meta("people").size()==rate.beds+1,"每张床一枚指示，另有店主")
	await _point_icon(cards._figures[0].icon)
	check(cards._hint.visible and cards._title.text.contains(shop.owner),"旅店悬停看店主")
	await _shot("InnPeek")
	var lodger := _game.visits.lodger(shop,rate,0)
	await _point_icon(cards._figures[1].icon)
	check(cards._hint.visible and cards._title.text.contains(lodger.name) and cards._title.text.contains(lodger.title) and cards._detail.text.contains(lodger.errand) and cards._detail.text.contains("前堂"),"住客人形按本人显示姓名、行当和来意")
	check(_in_bounds(cards._hint) and not cards._hint.get_global_rect().intersects(cards._figures[2].icon.get_global_rect()),"逐人悬停不遮相邻图标")
	await _shot("InnLodger")
	if not await _talk_by_icon(cards,1,lodger,false,"DirectLobby"): return
	cards = _ctl.town_menu.branch
	await _point_icon(cards._figures[rate.occupied].icon)
	check(cards._detail.text.contains("回房") and not cards._title.text.contains("空铺"),"已回房的住客")
	var sleeping := _game.visits.lodger(shop,rate,rate.occupied-1)
	for ix: int in cards._options[0].get_meta("people"):
		check(not cards._hint.get_global_rect().intersects(cards._figures[ix].icon.get_global_rect()),"回房住客的详情不盖住同店人形 "+str(ix))
	for card in cards._options:
		check(not card.get_global_rect().intersects(cards._hint.get_global_rect()),"旅店悬停不挡任一张店牌")
	await _shot("InnPrivatePeek")
	if not await _talk_by_icon(cards,rate.occupied,sleeping,true,"Chamber"): return
	cards = _ctl.town_menu.branch
	await _point_icon(cards._figures[rate.occupied+1].icon)
	check(cards._title.text.contains("空铺") and cards._detail.text.contains("恢复"),"空铺展示住宿条件")
	await _branch_click("Venue_inn0")
	var r := _book.venues.room
	if not check(r!=null and r.shop==shop and _book.talk==null and r.private_guest.is_empty(),"点卡片空白进入客舍前堂，未自动交谈"):
		return
	await _frames(12)
	await _shot("Inn")
	check(r.residents.size()==1+_game.visits.lobby_count(rate.occupied) and r.residents[lodger.id].who==lodger,"人形与进门后见到的是同一位住客")
	for person: Dictionary in r.residents.values():
		check(not person.label.visible,"住客姓名需按住查看键")
		if person.who.role=="lodger":
			var at: Vector3 = person.actor.position
			check(absf(at.x)<2.31 and absf(at.x)>1.6 and at.z> -1.7 and at.z<3.24,"不堵塞走道且未穿进床帐")
	await _key_state(KEY_ALT,true)
	await _shot("InnNames")
	await _key_state(KEY_ALT,false)
	await _person(r,lodger.id)
	check(_book.talk.subject.name==lodger.name and _book.talk._subtitle.text==lodger.greeting and _book.find_child("Talk_stay",true,false)==null,"前堂来客有独立对话，只有掌柜办住宿")
	await _tap(KEY_ESCAPE)
	await _person(r,shop.ref)
	check(_book.talk._subtitle.text.contains(rate.quality),"入住人数影响休息")
	var old := _game.money.gold
	var begin := _game._clock.minute
	var hp: float = _hero.health
	await _shot("InnOffer")
	await _click("Talk_stay")
	check(_game.money.gold==old-rate.fee and is_equal_approx(_game._clock.minute-begin,rate.hours*60.),"按店价住宿，时钟只走一次")
	check(is_equal_approx(_hero.health-hp,rate.heal) and not _book.find_child("Talk_stay",true,false),"生命恢复且不连扣房费")
	await _tap(KEY_ESCAPE)
	r.visitor.position = r.point("Exit")+Vector3.FORWARD*1.12
	r._yaw = PI
	r._view()
	check(r._focus=="door","转向门口出现离开")
	await _tap(KEY_F)
	check(not paused and _book.venues==null and not _world.wait_menu.visible,"从正门回街道")


func _offices() -> void:
	await _town_option("official")
	var list := _ctl.town_menu.branch
	if not check(list!=null and list._options.size()==3,"三位长官"):
		return
	await create_timer(.22).timeout
	await _shot("Appointments")
	for i in 3:
		var code: String = ["official","orders","envoy"][i]
		await _branch_click("Official"+str(i))
		if not check(_book.talk!=null and _book.talk.subject.post==code,"点名拜会 "+code):
			return
		check(not _book.venues.room._hud.visible and _book.talk.visible and _book.venues.room._stage.get_camera_3d()==_book.talk._camera,"对话保留堂景")
		if i==0: await _shot("Reception")
		await _click("Talk_"+code)
		check(_book.page==code and _book._paper.visible and not _book.venues.visible and not _book.talk.visible,"分职办理 "+code)
		check(not _book.find_child("Tab_post",true,false) and not _book.find_child("Gift",true,false),"没有驿站、犒赏旁路")
		await _tap(KEY_ESCAPE)
		check(_book.talk.visible and _book.venues.visible and _book.page=="talk","办毕回对话")
		await _tap(KEY_ESCAPE)
		if i==0: await _shot("Court")
		await _tap(KEY_ESCAPE)
		await create_timer(.21).timeout
		check(_book.venues==null and _book.talk==null and _ctl.town_menu.branch!=null and _ctl.town_menu.branch._selection==i,"返回原长官方格")
	await _tap(KEY_TAB)


func _street_entry(tavern: Dictionary) -> void:
	await _stand(tavern.at+tavern.facing*2.2,tavern.at)
	var street := _world.recruit_street
	if not check(street.focus().get("shop",{}).get("ref","")==tavern.ref,"瞄准同一间酒肆的实体门"):
		print("[入室] 门前 ",street.focus().get("shop",{})," 期望 ",tavern)
		return
	await _tap(KEY_F)
	if not check(_book.venues!=null and _book.venues.room!=null and not _ctl.town_menu.expanded,"过门直接入内"):
		return
	var r := _book.venues.room
	check(r.shop==tavern and r.residents[tavern.ref].who.name==tavern.owner,"同门牌同掌柜")
	check(not r.residents.has(tavern.ref+"/merc0") and not r.residents.has("guest.xianyang"),"交谈结果从两条路线共用")
	await _tap(KEY_ESCAPE)
	check(not paused and _book.venues==null and not _book.visible and not _world.pause_menu.visible,"街门原路退出")
