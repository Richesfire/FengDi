extends "res://tests/gameplay/campaign_scene_test.gd"


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not (args.has("--start") and args.has("--fresh") and args.has("--choose-origin")):
		quit(2)
		return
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
	check(town.get("id") == "v3_ch_003" and street.people.size() == 6 and street.vendors.size() == 6, "戏镇六名应募者和六处商户")
	var seen := {}
	for row: Dictionary in street._tickets:
		seen[row.ward] = true
		check(row.tier in [1,2], "县镇只刷一二阶")
	check(seen.size() == 4, "四坊都有应募者")
	_world._open_sheet("town")
	await _frames()
	check(sheet.directory._buttons.town.size() == 6, "轮盘应募名册")
	await _click("Filter_town_1",sheet)
	check(sheet.directory._buttons.town.size() == 6, "轮盘商户名册")
	await _click("Track_town",sheet)
	check(not _world.sheet_open and street.tracking.begins_with("s") and street.guide != "", "指引商户并返回街道")
	for shop: Dictionary in town.shops:
		await _stand(shop.at + shop.facing * 1.8)
		await _tap(KEY_F)
		check(_book.visible and _book.page == shop.page and _book.city.id == town.id, "到店 F 交谈 " + shop.name)
		if _book.visible:
			await _tap(KEY_ESCAPE)
	var npc: Dictionary = street.people.values()[0]
	var ticket: Dictionary = npc.ticket
	var price := _game.rules.cost(ticket.tier)
	var gold := _game.money.gold
	await _stand(npc.actor.global_position.move_toward(town.center,1.2))
	await _tap(KEY_F)
	check(_world.recruit_dialog.visible, "当面询问募价")
	await _tap(KEY_ENTER)
	check(_game.money.gold == gold-price and _game.armies.soldier_count() == 1 and street.runners.size() == 1, "付费后跑出坊门")
	street.move_runners(60.0)
	check(street.runners.is_empty() and street._tickets.size() == 5, "离城且空缺不会马上补满")
	await _town_option("army")
	await _click("Enlist")
	check(_game.war.allegiance == "秦" and _game.war.attitude("楚") == "敌对", "本地军籍改变敌我")
	await _tap(KEY_ESCAPE)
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
	await _click("Track_field",sheet)
	check(not _world.sheet_open and _game.parties.tracking != "", "跟踪野外队伍")
	_game.armies.add_troops("player","qin_t2_01",4)
	_game.armies.add_troops("player","qin_t2_03",2)
	wild.scan()
	var id := "road.%s.0.1" % town.id
	if not check(wild.nearby.has(id), "城南贼队"):
		quit(1)
		return
	var foe: Dictionary = wild.nearby[id]
	var pos := wild.point(foe) + Vector2(0,5.8)
	await _stand(Vector3(pos.x,0,pos.y))
	for i in 45:
		if wild._selected == id: break
		await physics_frame
	check(wild._selected == id and not _game.active_battle, "追近劣势敌人，显示接战")
	await _tap(KEY_F)
	if not check(_game.active_battle and not wild.line.actors.is_empty(), "F 接战并部署双方"):
		quit(1)
		return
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
	var before := _game.money.gold
	check(_game.restore(save.campaign) and _game.active_battle, "实战存档可续战")
	for i in 4: await physics_frame
	check(wild.line.deployed("player") and wild.line.deployed(id), "还原在场双方")
	for i in 1800:
		await physics_frame
		if not _game.active_battle: break
	check(not _game.active_battle and _game.battle.victories == 1 and _game.money.gold > before, "战士自主击败山贼并支付一次")
	check(_game.armies.pending_battle("player").is_empty() and _game.parties.groups[id].units.is_empty(), "战后解除锁定，贼队进入冷却")
	var end_gold := _game.money.gold
	check(wild.finish("victory").is_empty() and _game.money.gold==end_gold, "重复通知不发钱")
	check(not _game.ground.pieces.is_empty(), "战场落下兵器")
	if not _game.ground.pieces.is_empty():
		var at := _world.ground_items._world_point(_game.ground.pieces.values()[0])
		await _stand(Vector3(at.x,0,at.y+0.35))
		for i in 45:
			if _world.ground_items.target() > 0: break
			await physics_frame
		await _tap(KEY_F)
		check(_game.ground.pieces.is_empty(), "战后走近按 F 拾取战利品")
	_world._open_sheet("reports")
	await _frames()
	await _click("Filter_reports_1",sheet)
	check(sheet.directory._views.reports.heading.text.contains("得胜"), "轮盘日志能查到刚才的战斗")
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
	_world._open_sheet("troops")
	await _frames(5)
	await _click("TeamCaptives",sheet)
	await _click("ExchangeCaptive",sheet)
	await _click("RecruitCaptive",sheet)
	await _click("RansomCaptive",sheet)
	check(_game.battle.captives.is_empty() and _game.battle.missing.is_empty() and _game.armies.available("outlaw_t1_01")==1, "回城交换、招降、收赎")
	await _click("TeamRoster",sheet)
	check(sheet.army.is_visible_in_tree() and not sheet.captives.panel.visible,"返回名册")
	_world._close_sheet()
	print("[野战实测] %s　核对%d项，失败%d" % ["PASS" if _errors == 0 else "FAIL",_checks,_errors])
	quit(0 if _errors==0 else 1)


func _stand(p: Vector3) -> void:
	_hero.global_position = Vector3(p.x,_world._column_ground(p.x,p.z)+0.09,p.z)
	_hero.velocity = Vector3.ZERO
	_world._refresh_region(true)
	for i in 9: await physics_frame
