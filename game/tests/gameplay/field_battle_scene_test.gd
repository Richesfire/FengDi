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
	var sheet := _world.sheet_panel
	var wild := _world.wilds
	check(town.get("id") == "v3_ch_003" and street.people.size() == 6 and street.vendors.size() == 8, "戏镇六名应募者和八处城内场所")
	var seen := {}
	for row: Dictionary in street._tickets:
		seen[row.ward] = true
		check(row.tier in [1,2], "县镇只刷一二阶")
	check(seen.size() == 2, "两坊各有一群应募者")
	_world._open_sheet("town")
	await _frames()
	check(sheet.directory._buttons.town.size() == 6, "轮盘应募名册")
	await _click("Filter_town_1",sheet)
	check(sheet.directory._buttons.town.size() == 8, "轮盘场所名册")
	await _click("Track_town",sheet)
	check(not _world.sheet_open and street.tracking.begins_with("s") and street.guide != "", "指引商户并返回街道")
	for shop: Dictionary in town.shops:
		await _stand(shop.at+shop.facing*2.1,shop.at)
		await _tap(KEY_F)
		if shop.door:
			check(_book.visible and is_instance_valid(_book.venues) and _book.venues.room!=null and _book.venues.room.shop.ref==shop.ref,"从街门入内 "+shop.name)
		elif check(is_instance_valid(_book.talk) and _book.talk.subject.ref==shop.ref,"到店 F 先和店主交谈 "+shop.name):
			await _click("Talk_"+("trade" if shop.page=="market" else shop.page))
			check(_book.page==shop.page and _book.city.id==town.id,"打开对应页面 "+shop.name)
			await _tap(KEY_ESCAPE)
		if _book.visible:
			await _tap(KEY_ESCAPE)
		check(not paused and not _book.visible,"恢复街道 "+shop.name)
	var npc: Dictionary = street.people.values()[0]
	var ticket: Dictionary = npc.ticket
	var price := _game.rules.cost(ticket.tier)
	var gold := _game.money.gold
	await _stand(npc.actor.global_position.move_toward(town.center,1.2),npc.actor.global_position)
	await _tap(KEY_F)
	if check(_world.recruit_dialog.visible, "当面询问募价"):
		await _click("HireSpeaker",_world.recruit_dialog)
	await _tap(KEY_ENTER)
	check(_game.money.gold == gold-price and _game.armies.soldier_count() == 1 and street.runners.size() == 1, "付费后跑出坊门")
	street.move_runners(60.0)
	check(street.runners.is_empty() and street._tickets.size() == 5, "离城且空缺不会马上补满")
	await _town_option("official")
	await create_timer(.165).timeout
	await _click("Official0",_ctl.town_menu)
	await _click("Talk_official")
	await _click("Enlist")
	for i in 3: await _tap(KEY_ESCAPE)
	check(_game.war.allegiance == "秦" and _game.war.attitude("楚") == "敌对", "本地军籍改变敌我")
	await _tap(KEY_TAB)
	_world._open_sheet("states")
	await _frames()
	check(sheet.directory._buttons.states.size() == _game.war.states.size(), "轮盘势力与实际名单相同")
	await _click("Filter_states_1",sheet)
	check(sheet.directory._buttons.states.size() == _world.world_time.active_countries().size(), "只看活动战区")
	sheet.select("field")
	await _click("Filter_field_1",sheet)
	check(not sheet.directory._buttons.field.is_empty(), "城外有敌军")
	for key: String in sheet.directory._buttons.field:
		check(_game.parties.status(_game.parties.groups[key]) == "敌对", "正确过滤敌我")
	check(sheet.directory._views.field.body.text.contains("击败本队约得"),"敌我强弱和本队军资可见")
	await _shot("Threat")
	await _click("Track_field",sheet)
	check(not _world.sheet_open and _game.parties.tracking != "", "跟踪野外队伍")
	await _frames(16)
	var target_row: Dictionary = _game.parties.groups[_game.parties.tracking]
	var marked := wild.point(target_row)-Vector2(_hero.global_position.x,_hero.global_position.z)
	check(street.inside() and wild.prompt.visible and _world.hud.compass.visible and _world.hud.tracked_offset().distance_to(marked)<0.1,"城内方位尺指向行军中的追踪对象")
	await _shot("HuntBearing")
	_game.armies.add_troops("player","qin_t2_01",4)
	_game.armies.add_troops("player","qin_t2_03",2)
	wild.scan()
	var id := "road.%s.0.1" % town.id
	if not check(wild.nearby.has(id), "城南贼队"):
		quit(1)
		return
	var foe: Dictionary = wild.nearby[id]
	_pursuit(wild,foe)
	# 战后保护内与敌军贴近也不出现 F 交互。保护结束后静候，完全不发输入。
	_game.battle.grace_until = _world.world_time.minute + 10.0
	var pos := wild.point(foe) + Vector2(0,3.5)
	await _stand(Vector3(pos.x,0,pos.y))
	for i in 50:
		if wild.bodies.has(id): break
		await physics_frame
	check(wild.bodies.has(id) and wild._selected != id and not _game.active_battle,"脱战保护有效，敌军不占 F 交互")
	if wild.bodies.has(id):
		var soldier = wild.bodies[id][0]
		check(soldier.sight_name()==_game.armies.template(soldier.unit).name,"准星识别使用名册里的兵种名")
		check(wild.bodies[id][0].find_children("*","Label3D",true,false).is_empty() and not wild.crests._points.any(func(p): return p.id==wild.bodies[id][0].get_instance_id()),"敌人头顶没有常驻姓名、血条和旗标")
	# 临时碰撞墙只用于测视线。移除前后，玩家和队伍都无需按键。
	var wall := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20,10,0.18)
	collision.shape = box
	wall.add_child(collision)
	_world.add_child(wall)
	wall.global_position = _hero.global_position + Vector3(0,1,-1.25)
	for i in 3: await physics_frame
	var hp := float(_hero.health)
	_game.battle.grace_until = 0.0
	for i in 5: await physics_frame
	check(not _game.active_battle and _hero.health == hp,"近处敌兵看不穿墙")
	var drops := _world.ground_items
	var close_sites := drops.battle_sites(4)
	var here := _hero.global_position
	var near_wall := true
	for spot: Dictionary in close_sites:
		var p := drops._world_point(spot)
		near_wall = near_wall and p.y > wall.global_position.z and p.distance_to(Vector2(here.x,here.z)) < drops.REACH
	check(close_sites.size()==4 and near_wall,"成批遗落物都留在墙的可拾侧")
	var ground_y := drops._height
	drops._height = func(x: float,z: float): return here.y-4.0 if Vector2(x-here.x,z-here.z).length()>.5 else here.y
	var ledge := drops._world_point(drops.battle_sites(1)[0])
	drops._height = ground_y
	check(ledge.distance_to(Vector2(here.x,here.z))<.5,"前方陡坎无法站立，战利品落在脚边")
	wall.queue_free()
	for i in 45:
		if _game.active_battle: break
		await physics_frame
	if not check(_game.active_battle and _game.battle.current.target == id and wild.line.deployed(id), "不按 F，敌军接近直接交战"):
		quit(1)
		return
	for i in 5 * Engine.physics_ticks_per_second:
		if _hero.health < hp or not _game.active_battle: break
		await physics_frame
	check(_hero.health < hp, "没有操作时敌兵实际出招并打伤主角")
	print("[野战实测] 无输入接敌　",id,"　生命 ",hp," → ",_hero.health)
	await _shot("DirectAttack")
	check(not _game.execute(town.id,"leave").ok, "交战时不可临阵改籍")
	await _tap(KEY_0)
	await _tap(KEY_F1)
	await _tap(KEY_F3)
	check(not wild.line.orders.is_empty() and wild.line.orders.values().all(func(v): return v.mode=="charge"), "0 F1 F3 全军冲锋")
	await _tap(KEY_0)
	await _tap(KEY_F4)
	check(not wild.line.orders.is_empty() and wild.line.orders.values().all(func(v): return v.hold_fire), "0 F4 停射")
	await _tap(KEY_0)
	await _tap(KEY_F4)
	await _tap(KEY_0)
	await _tap(KEY_F3)
	await _tap(KEY_F3)
	check(wild.line.actors.any(func(a):return a.company=="player" and a.blunt), "动作指令切到留活口")
	var save: Dictionary = JSON.parse_string(JSON.stringify(_world._save_snapshot(),"",true,true))
	check(save.campaign.battle.current.serial == save.armies.groups.player.battle.serial, "战斗与名册用同一份出阵记录")
	var layout: Dictionary = save.campaign.battle.current.layout
	check(not layout.actors.is_empty() and not layout.orders.is_empty(), "记录在场部队与军令")
	var before := _game.money.gold
	check(_game.restore(save.campaign) and _game.active_battle, "实战存档可续战")
	for i in 4: await physics_frame
	check(wild.line.deployed("player") and wild.line.deployed(id), "还原在场双方")
	check(wild.line.orders.values().any(func(o): return o.get("blunt", false)) and
			wild.line.actors.any(func(a): return a.company == "player" and a.blunt), "交战中保留钝器命令")
	var moved := 0.0
	for a in wild.line.actors:
		if not layout.actors.has(a.key):
			continue
		var previous: Dictionary = layout.actors[a.key]
		moved = maxf(moved, (a.point() - wild._point()).distance_to(Vector2(previous.x, previous.z) / 100))
	check(moved < 0.65, "读档不将已冲上去的士兵拉回阵后")
	for i in 1800:
		await physics_frame
		if not _game.active_battle: break
	check(not _game.active_battle and _game.battle.victories == 1 and _game.money.gold > before, "战士自主击败山贼并支付一次")
	check(_game.armies.pending_battle("player").is_empty() and _game.parties.groups[id].units.is_empty(), "战后解除锁定，贼队进入冷却")
	var end_gold := _game.money.gold
	var seized := ""
	var sale := 0
	check(wild.finish("victory").is_empty() and _game.money.gold==end_gold, "重复通知不发钱")
	check(not _game.ground.pieces.is_empty(), "战场按倒地者的配装遗落实物")
	await _frames(20)
	check(wild.brief.visible and wild.brief.report.money==end_gold-before and wild.brief._pending==_game.ground.pieces.size(),"战后短笺显示实收款和待拾数量")
	await _shot("BattleBrief")
	if not _game.ground.pieces.is_empty():
		var piece: Dictionary = _game.ground.pieces.values()[0]
		seized = piece.id
		sale = _game.gear.resale_piece(piece.id,_game.effective("交易"),piece.left)
		var at := _world.ground_items._world_point(piece)
		check(at.distance_to(Vector2(_hero.global_position.x,_hero.global_position.z))<2.3, "结算遗物在实际拾取范围内")
		for i in 45:
			if _world.ground_items.target() > 0: break
			await physics_frame
		await _tap(KEY_F)
		check(_game.ground.pieces.is_empty() and wild.brief._pending==0, "战后走近按 F 拾取战利品，短笺只读库存")
	_world._open_sheet("reports")
	await _frames()
	await _click("Filter_reports_1",sheet)
	check(sheet.directory._views.reports.heading.text.contains("得胜")
			and sheet.directory._views.reports.body.text.contains("入账") and sheet.directory._views.reports.body.text.contains("靠近按 F"),"轮盘日志能追溯战果及落地实物")
	await _shot("BattleReport")
	_world._close_sheet()
	# 俘虏页面走实际按钮。普通兵栈的生成、战败和交换由 field_battle_test 独立验证。
	_game.battle.captives = {"outlaw_t1_01":3}
	_game.battle.missing = {"qin_t2_01":1}
	_world._open_sheet("troops")
	await _frames(5)
	await _click("TeamCaptives",sheet)
	check(sheet.captives.panel.is_visible_in_tree() and sheet.captives._buttons.ransom.disabled,"野外可看不可交付")
	_world._close_sheet()
	await _stand(town.center)
	if seized != "":
		await _store()
		await _drag_trade(seized,1)
		check(_game.money.gold==end_gold and _book.trade.order.quote().net==sale,"真实战利品拖回市集只作估价")
		await _shot("BattleSale")
		await _click("Complete")
		check(_game.money.gold==end_gold+sale,"售出战利品按物品表实收一次")
	var before_men := _game.armies.soldier_count()
	if check(not street.people.is_empty(),"战后仍有可用兵源"):
		var recruit: Dictionary = street.people.values()[0]
		var fee := _game.rules.cost(recruit.ticket.tier)
		await _stand(recruit.actor.global_position.move_toward(town.center,1.2),recruit.actor.global_position)
		await _tap(KEY_F)
		if check(_world.recruit_dialog.visible,"再次交谈，选择单人"):
			await _click("HireSpeaker",_world.recruit_dialog)
		await _tap(KEY_ENTER)
		check(_game.armies.soldier_count()==before_men+1 and _game.money.gold==end_gold+sale-fee,"卖货后再回坊招人，钱款和名册一致")
		street.move_runners(60.0)
	_world._open_sheet("troops")
	await _frames(5)
	await _click("TeamCaptives",sheet)
	await _click("ExchangeCaptive",sheet)
	await _click("RecruitCaptive",sheet)
	await _click("RansomCaptive",sheet)
	check(_game.battle.captives.is_empty() and _game.battle.missing.is_empty() and _game.armies.available("outlaw_t1_01")==1, "回城交换、招降、收赎")
	await _click("TeamRoster",sheet)
	check(sheet.army.is_visible_in_tree() and not sheet.captives.panel.visible,"返回名册")
	await _shot("AfterRoster")
	_world._close_sheet()
	await _withdraw(town)
	print("[野战实测] %s　核对%d项，失败%d" % ["PASS" if _errors == 0 else "FAIL",_checks,_errors])
	quit(0 if _errors==0 else 1)


func _withdraw(town: Dictionary) -> void:
	# 另一条路上模拟一次主角倒下。用真实败局按钮及行军接口撤回，避免改动玩家的正式存档。
	var wild := _world.wilds
	wild.scan()
	var id: String = "road.%s.0.-1" % town.id
	if not check(wild.nearby.has(id),"北道溃卒可供下一战"):
		return
	var at := wild.point(wild.nearby[id])
	_game.battle.grace_until = _world.clock_min + 5.0
	await _stand(Vector3(at.x,0,at.y+8.0))
	if not check(wild.engage(id),"第二次出城可重新接战"):
		return
	var men := _game.armies.soldier_count()
	var before := _game.money.gold
	var minute := _world.clock_min
	_hero.take_damage(3000.0)
	await _frames(6)
	var screen := _world.defeat_screen
	if not check(screen.visible and paused and not _world._refuge.is_empty(),"战败时可回附近非敌对城镇"):
		return
	var refuge: String = _world._refuge.id
	check(not _game.active_battle and men==_game.armies.soldier_count()+1 and _game.money.gold==before,"战败只结算一次，失陷不重复扣款")
	await _shot("ReturnToTown")
	await _click("WithdrawToTown",screen)
	var until := Time.get_ticks_msec()+60000
	while _world._traveling and Time.get_ticks_msec()<until:
		await process_frame
	await _frames(12)
	check(not paused and not _hero.is_defeated() and not screen.visible and _hero.health>1,"撤回后正常操作，按路程养伤")
	check(_ctl.town().get("id","")==refuge and _world.clock_min>=minute+720.0 and _game.money.gold==before,"撤回指定城镇，耗时至少半日，不重复收钱")
	await _tap(KEY_J)
	check(_book.visible and _book.page=="post","战败后可直接接驿书")
	if _book.visible:
		await _tap(KEY_ESCAPE)


func _pursuit(wild, foe: Dictionary) -> void:
	var neighbors: Dictionary = wild.nearby
	var saved := foe.duplicate(true)
	var danger: float = wild._danger
	var here: Vector2 = wild._here
	wild.nearby = {foe.id:foe}
	wild._danger = 0.1
	wild.modes.erase(foe.id)
	for sample in [[70,"追击"],[80,"追击"],[110,"巡行"],[80,"巡行"]]:
		wild._here = wild.point(foe) + Vector2(sample[0],0)
		wild._advance_row(foe,0.32,false)
		check(wild.modes[foe.id] == sample[1], "追逃距离 %d 米，预期%s" % sample)
	foe.dx = 450.0
	wild._here = wild.point(foe) + Vector2(50,0)
	wild._advance_row(foe,0.32,false)
	check(wild.modes[foe.id]=="回防","不能把野外小队无限引离驻点")
	foe.dx = 310.0
	wild._here = wild.point(foe) + Vector2(50,0)
	wild._advance_row(foe,0.32,false)
	check(wild.modes[foe.id]=="回防","越界后先回到巡行范围内")
	foe.resume = _game.parties.local_time(foe.local) + 60
	var position: Vector2 = wild.point(foe)
	wild._advance_row(foe,0.32,false)
	check(wild.modes[foe.id]=="整队" and wild.point(foe)==position,"整队不再追击或回防")
	foe.merge(saved,true)
	wild.nearby = neighbors
	wild._danger = danger
	wild._here = here
	wild.modes.erase(foe.id)
	wild._directions.erase(foe.id)


func _stand(p: Vector3, see := Vector3.INF) -> void:
	_hero.global_position = Vector3(p.x,_world._column_ground(p.x,p.z)+0.09,p.z)
	_hero.velocity = Vector3.ZERO
	if see!=Vector3.INF:
		var toward := see-p
		var yaw := atan2(-toward.x,-toward.z)
		_hero.cam_yaw = yaw
		_hero.cam_pitch = -.14
		_hero.camera_pivot.rotation = Vector3(-.14,yaw,0)
		_hero.rotation.y = yaw
		_hero.idle_face_yaw = yaw
		_hero.head_world_yaw = yaw
	_world._refresh_region(true)
	for i in 12: await physics_frame
