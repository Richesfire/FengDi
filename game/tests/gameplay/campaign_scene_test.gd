extends SceneTree
## 真实默认世界，用独立新局检查菜单输入、外观、旅程及存读。禁止操作玩家存档。
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Controller := preload("res://scripts/ui/town/campaign_controller.gd")
const Book := preload("res://scripts/ui/town/campaign_book.gd")
const Rules := preload("res://scripts/settlements/recruitment.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
const Location := preload("res://scripts/world/world_location.gd")
const Outfit := preload("res://scripts/world/world_outfit.gd")
const Main := preload("res://scripts/core/main.gd")
var _world: Main
var _ctl: Controller
var _book: Book
var _game: Campaign
var _hero: CharacterBody3D
var _checks := 0
var _errors := 0
var _shots := ""


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, msg: String) -> bool:
	_checks += 1
	if not ok:
		print("[城镇实测] FAIL ", msg)
		_errors += 1
	return ok


func _frames(n := 3) -> void:
	for i in n:
		await process_frame


# 等候真实开合结束，才按控件的最终屏幕坐标点击或拖动。卡住时仍然报错。
func _settle_sides(closing_only := false) -> void:
	for frame in 90:
		var motion = _book.trade.motion if is_instance_valid(_book) and is_instance_valid(_book.trade) else null
		if motion==null and _world!=null and _world.sheet_open and _world.sheet_panel.cargo.visible:
			motion = _world.sheet_panel.cargo.motion
		if motion==null or (closing_only and not motion.closing) or (not motion.moving() and not motion.closing):
			return
		await process_frame
	check(false,"两侧货架按时开合")


func _tap(code: Key) -> void:
	for down in [true,false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = down
		Input.parse_input_event(e)
		await _frames(2)
	await _settle_sides(true)


func _mouse(mode: MouseButton, pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	Input.parse_input_event(mm)
	await _frames(2)
	for down in [true,false]:
		var click := InputEventMouseButton.new()
		click.button_index = mode
		click.position = pos
		click.global_position = pos
		click.pressed = down
		Input.parse_input_event(click)
		await _frames(2)


func _click(id: String, panel: Node = null) -> bool:
	if panel == null:
		panel = _book
	await _settle_sides()
	var button := panel.find_child(id, true, false) as Button
	if not check(button != null and button.is_visible_in_tree() and not button.disabled, "可点 " + id):
		return false
	var parent := button.get_parent()
	while parent != null and not parent is ScrollContainer:
		parent = parent.get_parent()
	var scroll := parent as ScrollContainer
	if scroll != null:
		scroll.ensure_control_visible(button.get_parent() if button.get_parent() is Button else button)
		await _frames()
	var mouse := button.get_global_transform_with_canvas() * (button.size * 0.5)
	await _mouse(MOUSE_BUTTON_LEFT, mouse)
	await _settle_sides(true)
	return true


func _town_option(key:String) -> void:
	await _tap(KEY_TAB)
	await create_timer(0.22).timeout
	await _click("Town_"+key,_ctl.town_menu)


func _store() -> void:
	await _town_option("market")


func _interrupt_store() -> void:
	var previous := Book.Palace.reduced_motion
	var budget := _game.money.gold
	Book.Palace.reduced_motion = false
	_ctl.show_page("market")
	if not check(is_instance_valid(_book.trade),"打开下一次交易"):
		Book.Palace.reduced_motion = previous
		return
	var motion := _book.trade.motion
	check(motion.amount==0. and _book._root.self_modulate.a==0.,"首帧压暗尚未开始")
	await _frames(2)
	check(motion.amount>0. and motion.amount<1.,"左右货架正在滑入")
	_book._dismiss()
	var before := motion.amount
	await process_frame
	check(motion.closing and motion.amount<=before+.001,"直接从当前进度退场")
	_book._dismiss()
	_book._send("checkout")
	await _settle_sides()
	check(not paused and not _book.visible and _book._root.self_modulate.a==1. and _game.money.gold==budget,"中止不成交，遮罩透明度复位")
	Book.Palace.reduced_motion = true
	_ctl.show_page("market")
	check(_book.trade.motion.amount==1. and not _book.trade.motion.moving(),"减少动效，直接打开")
	_book._dismiss()
	check(not paused and not _book.visible and _book.trade==null,"减少动效，直接退出")
	Book.Palace.reduced_motion = previous


func _check_store_motion() -> void:
	var shop := _book.trade
	var left := shop.get_node("StoreBand") as Control
	var right := shop.get_node("SecondaryBand") as Control
	var side := shop.get_node("PrimaryBand") as Control
	var x := left.position.x
	var y := right.position.x
	var fixed := shop._model.position
	var moved := false
	var expected := not Book.Palace.reduced_motion and shop.motion.moving()
	for frame in 90:
		if not shop.motion.moving(): break
		await process_frame
		check(left.position.x>=x-.02 and right.position.x<=y+.02,"市集从两侧相向滑入，不越位")
		check(_book._root.self_modulate.a>=.999 or shop._model.modulate.a==0.,"试装人像只在街景衬底到位后出现")
		check(absf(right.position.x+right.size.x-side.position.x)<.02 and shop._model.position==fixed,"行囊和分类贴合，人物保持原位")
		moved = moved or (left.position.x>x and right.position.x<y)
		x = left.position.x
		y = right.position.x
	check(not expected or moved,"实际开场出现中间帧")
	check(not shop.motion.moving() and is_zero_approx(x) and is_equal_approx(y,float(shop._rail_x-shop._wing)) and is_equal_approx(_book._root.modulate.a,1.),"集市停在可操作位置")


func _drag_trade(id:String, source:int) -> void:
	await _shop_drag(("Item_" if source==0 else "Bag_")+id,"Bag" if source==0 else "Store")


func _shop_drag(from: String, to: String, panel: Control = null) -> void:
	if panel==null:
		panel = _book.trade
	await _settle_sides()
	var row := panel.find_child(from,true,false) as Control
	var dst := panel.find_child(to,true,false) as Control
	if not check(row != null and dst != null,"拖动 "+from+" → "+to):
		return
	for scroll: ScrollContainer in panel._lists:
		if scroll.is_ancestor_of(row):
			scroll.ensure_control_visible(row)
	await _frames(4)
	var start := row.get_global_transform_with_canvas()*(row.size*0.5)
	var end := dst.get_global_transform_with_canvas()*(dst.size*0.5)
	for i in 7:
		var mm := InputEventMouseMotion.new()
		mm.position = start.lerp(end,i/6.0)
		mm.global_position = mm.position
		if i>0:
			mm.relative=(end-start)/6.0
			mm.button_mask=MOUSE_BUTTON_MASK_LEFT
		Input.parse_input_event(mm)
		await _frames(2)
		if i==0 or i==6:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = i==0
			click.position = mm.position
			click.global_position = mm.position
			click.button_mask = MOUSE_BUTTON_MASK_LEFT if i==0 else 0
			Input.parse_input_event(click)
			await _frames(4)


func _shot(title: String) -> void:
	if _shots == "" or DisplayServer.get_name() == "headless":
		return
	await _frames(4)
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(_shots.path_join("FengDi-" + title + ".png")) == OK, "保存画面 " + title)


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
	await _shot("Origin")
	await _click("Origin2", _world.recruit_dialog)
	await _click("Root0", _world.recruit_dialog)
	await _click("ConfirmOrigin", _world.recruit_dialog)
	await _frames(6)
	if not check(_game.growth.root == "ziwei" and _game.money.gold == Rules.MERCHANT_START_GOLD and not paused, "点选商户与紫微垣"):
		quit(1)
		return
	check(_ctl.town().get("id") == "xianyang", "咸阳城务")
	check(_game.gear.active_set=="civil" and _game.gear.worn("qin_body_t1") and _hero.loadout.current_id=="","和平城内新局穿便服")
	await _tap(KEY_I)
	await _click("Outfit_war")
	await _click("Carry1")
	await _click("Wear")
	check(_game.gear.bag.count("w_sword_t1")==1 and _game.gear.active_set=="civil" and _hero.loadout.current_id=="","编辑战装不会切实装")
	await _click("Outfit_civil")
	await _click("Item_w_sword_t1")
	await _click("Wear")
	await _tap(KEY_ESCAPE)
	await _wait_kit()
	check(_game.gear.worn("qin_body_t1") and _game.gear.worn("w_sword_t1") and _hero.loadout.current_id == "w_sword_t1"
			and _hero.loadout.rig.parts.size() == 1 and not _hero.loadout.shield, "从战装卸下的同一把剑可以配入平民装")
	var initial := _game.gear.snapshot()
	check(_ctl.town_menu.is_visible_in_tree() and not _ctl.town_menu.expanded and _ctl.town_menu.town_name == "咸阳", "城内左上角出现城镇签")
	if DisplayServer.get_name() != "headless":
		await create_timer(0.9).timeout
	await _shot("TownTag")
	await _tap(KEY_TAB)
	if not check(_ctl.town_menu.expanded and not _book.visible and _hero.world_ui_blocked, "Tab 先展开城镇选项"):
		quit(1)
		return
	await create_timer(0.21).timeout
	await _shot("TownMenu")
	await _click("Town_market", _ctl.town_menu)
	check(_book.trade != null and _book.trade._keys == Book.FILTERS.keys() and Book.FILTERS.values() == ["全部","兵器","甲胄","车马鞍具","粮食","材料","行囊与书籍"], "集市与行囊共用七类")
	if not check(_book.visible and _book.page == "market" and paused and not _ctl.town_menu.expanded, "选中市集后打开"):
		quit(1)
		return
	await _check_store_motion()
	var before := _world.clock_min
	await _tap(KEY_RIGHT)
	for code: Key in [KEY_B,KEY_C,KEY_I,KEY_J,KEY_P]:
		await _tap(code)
		check(_book.visible and _book.section=="town" and _book.page=="market" and is_instance_valid(_book.trade) and not _world.sheet_open,"交易中不跨页 "+OS.get_keycode_string(code))
	check(_book.visible and _book.page=="market" and not _book.find_child("Tab_forge",true,false),"商家独立")
	await _drag_trade("qin_body_t3",0)
	check(_book.trade.order.lines.get("qin_body_t3")==1 and _book.trade._net.text.begins_with("-"),"拖入行囊，支出为负")
	check(not _book.trade.motion.moving() and _book.trade.motion.amount==1.,"增减货单不重新入场")
	await _shot("Market")
	await _drag_trade("qin_body_t3",1)
	check(_book.trade.order.lines.is_empty(),"拖回撤销")
	await _click("Add_w_shield_t1")
	await _tap(KEY_ESCAPE)
	check(_game.gear.snapshot()==initial and _game.money.gold==Rules.MERCHANT_START_GOLD,"离开未成交")
	check(not _book.visible and not paused and _book._root.modulate.a==1.,"收回后归还世界和遮罩")
	await _interrupt_store()
	await _store()
	var goods := ["qin_body_t3","qin_helm_t3","w_greatsword_t1","w_shield_t1"]
	for id in goods:
		await _click("Add_" + id)
	print("[货单] ",_book.trade.order.lines," ",_book.trade.order.quote())
	check(_game.gear.snapshot() == initial and _game.money.gold==Rules.MERCHANT_START_GOLD,"确认前不入库")
	if not await _click("Complete"):
		quit(1)
		return
	check(_game.money.gold == Rules.MERCHANT_START_GOLD - 1180 and not _hero.lmb_held and not _hero.is_attacking and _world.clock_min-before<2,"整单扣款")
	await _tap(KEY_I)
	for id in goods:
		await _click("Item_" + id)
		await _click("Wear")
		check(_game.gear.worn(id), "买入穿戴 " + id)
	await _click("Carry1")
	await _click("Wear")
	check(not _game.gear.worn("w_sword_t1") and _game.gear.bag.count("w_sword_t1") == 1, "卸下初始佩剑归库")
	await _click("Wear")
	await _click("SlotBody")
	check(_book._preview.rig.socket_for("w_sword_t1") == "RightHand" and _book._preview.rig.socket_for("w_shield_t1") == "LeftUpperArm", "试装与实景挂点一致")
	var pole_set := {"武1":"w_spear_t2", "武2":"w_shield_t1"}
	_book.fit_model(_book._preview, pole_set, "w_spear_t2")
	check(_book._preview._anim.assigned_animation == "fitting/pole" and _book._preview.rig.socket_for("w_spear_t2") == "RightHand"
			and _book._preview.rig.socket_for("w_shield_t1") == "LeftUpperArm", "行囊试装显示矛盾与长杆待机")
	_book.fit_model(_book._preview, pole_set, "w_shield_t1")
	check(_book._preview.rig.socket_for("w_spear_t2") == "RightHand" and _book._preview.rig.socket_for("w_shield_t1") == "LeftUpperArm", "试盾可配单手长杆")
	_book.fit_model(_book._preview, _game.gear.hero.equip, "qin_body_t3")
	for icon: TextureRect in _book._body.find_children("*","TextureRect",true,false):
		if icon.get_parent() is Button:
			check(icon.get_parent().size.y >= icon.size.y and icon.position.x + icon.size.x <= icon.get_parent().size.x, "图标不越界")
	await _shot("Bag")
	await _tap(KEY_ESCAPE)
	await _wait_kit()
	check(_hero.loadout.single() and _hero.loadout.shield and not _hero.loadout.busy() and not paused, "退出行囊自动换剑盾")
	check(_hero.skeleton.has_node("Wear_身") and _hero.skeleton.get_node("Wear_身").visible, "角色外形")
	await _shot("Equipped")
	await _mouse(MOUSE_BUTTON_WHEEL_DOWN, Vector2(640, 360))
	await _mouse(MOUSE_BUTTON_WHEEL_DOWN, Vector2(640, 360))
	check(not _game.gear.use_shield and _hero.loadout.busy(), "连滚只发起一次收盾动作")
	await _wait_kit()
	check(not _hero.loadout.shield and not _game.gear.use_shield, "连滚两格只收盾一次")
	# 滚轮防连拨使用真实毫秒。加速测试里的场景秒数可能先于鼠标的静止间隔到期。
	while Time.get_ticks_msec() - _hero._wheel_last < _hero.WHEEL_REST_MS:
		await process_frame
	await _mouse(MOUSE_BUTTON_WHEEL_DOWN, Vector2(640, 360))
	await _wait_kit()
	check(_hero.loadout.shield and _game.gear.use_shield, "再滚出盾")
	await _mouse(MOUSE_BUTTON_WHEEL_UP, Vector2(640, 360))
	await _wait_kit()
	check(_hero.loadout.held == "back" and not _hero.loadout.shield, "上滚换主手")
	await _tap(KEY_BACKSLASH)
	await create_timer(0.92).timeout
	check(not _hero.has_weapon and _game.gear.drawn == "empty", "收起主手")
	await _tap(KEY_BACKSLASH)
	await create_timer(0.93).timeout
	check(_hero.loadout.held == "back" and _hero.loadout.rig.socket_for("w_sword_t1") == "Hips", "顿号重新拔出原来那一件")
	await _tap(KEY_1)
	check(_game.gear.drawn=="back","数字键不选携行格")
	await _mouse(MOUSE_BUTTON_WHEEL_DOWN, Vector2(640,360))
	await _wait_kit()
	check(_hero.loadout.shield and _hero.loadout.current_id == "" and _hero.loadout.rig.socket_for("w_greatsword_t1") == "UpperChest"
			and _hero.loadout.rig.socket_for("w_shield_t1") == "LeftUpperArm", "下滚收双手，左臂有盾，右手空")
	await _mouse(MOUSE_BUTTON_WHEEL_UP, Vector2(640,360))
	await _wait_kit()
	check(_hero.loadout.shield and _hero.loadout.single(), "直接换回剑盾")
	var maxhp := float(_hero.max_health)
	var dressed := _game.gear.snapshot()
	_hero.take_damage(30)
	check(maxhp - _hero.health < 30 and _game.gear.snapshot() == dressed, "伤害减免且装备状态不变")
	await create_timer(0.55).timeout
	await _wait()
	await _business()
	_save_check()
	await _route()
	await _four_slots()
	await _store_dressing()
	print("[城镇实测] 核对 ", _checks, " 项，失败 ", _errors)
	print("[城镇实测] ", "PASS" if _errors == 0 else "FAIL")
	quit(0 if _errors == 0 else 1)


func _wait_kit() -> void:
	for i in 4 * Engine.physics_ticks_per_second:
		await physics_frame
		if not _hero.loadout.busy():
			return
	check(false, "主世界换装没有按时结束")


func _wait() -> void:
	await _tap(KEY_T)
	var menu = _world.wait_menu
	check(menu.visible and paused and menu._activity.is_item_disabled(2) and menu._activity.is_item_disabled(4), "无兵无粮禁用对应活动")
	var before := _world.clock_min
	var hp := float(_hero.health)
	menu._activity.select(1)
	menu._days_slider.value = 1
	menu._hours_slider.value = 0
	await _shot("Wait")
	await _mouse(MOUSE_BUTTON_LEFT, menu._ok.get_global_transform_with_canvas() * (menu._ok.size * 0.5))
	check(absf(_world.clock_min - before - Clock.DAY) < 2 and absf(_hero.health - hp - 75.0 / 7.0) < 0.001, "养伤一天只过一天且实际恢复")
	check(not menu.visible and not paused and _game.growth.xp.has("医术"), "养伤提供医术经验")
	await _tap(KEY_T)
	before = _world.clock_min
	await _tap(KEY_ESCAPE)
	check(not paused and not menu.visible and _world.clock_min - before < 1, "取消等待不多算")


func _business() -> void:
	await _town_option("tavern")
	check(_ctl.town_menu.expanded and _ctl.town_menu.branch!=null and not _book.visible, "从一级城务展开酒肆")
	await create_timer(.17).timeout
	await _click("Venue_tavern0",_ctl.town_menu)
	var room := _book.venues.room
	if not check(room!=null and room.residents.has("guest.xianyang"),"咸阳来客入席"):
		return
	room.converse("guest.xianyang")
	await _frames(4)
	await _click("Talk_meet")
	await _shot("Guest")
	await _click("Talk_hero")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_ESCAPE)
	check(_game.effective("医术") == 2 and _game.armies.roster().members.size() == 1, "酒肆结识后邀约")
	check(not _book._buttons.has("supplies") and not _book._buttons.has("cargo"), "镇中没有辎重页")
	await _tap(KEY_TAB)
	await _store()
	check(_book.page=="market" and _game.carts==0, "集市")
	var loose := ""
	for key: String in _game.gear.ids:
		if _game.gear.bag.count(key) > 0:
			loose = key
			break
	check(loose != "" and _book.find_child("Item_"+loose,true,false) != null,"同一集市可出售行装与买车")
	if loose != "":
		await _drag_trade(loose,1)
		check(_book.trade.order.lines.get(loose)==-1 and _book.trade.order.quote().net>0,"集市处行囊散件可卖")
		await _drag_trade(loose,0)
		check(_book.trade.order.lines.is_empty(),"集市拖回原物不扣钱")
	await _click("TradeFilter"+str(Book.FILTERS.keys().find("mount")),_book.trade)
	await _click("Add_cart")
	await _click("Add_pack")
	await _shot("MarketWagons")
	await _click("Complete")
	await _store()
	await _click("TradeFilter"+str(Book.FILTERS.keys().find("food")),_book.trade)
	var sample := _game.money.food_ids().slice(0, 5)
	for id in sample:
		await _click("Add_" + id)
	await _shot("FoodMarket")
	await _click("Complete")
	check(_game.food.size() == 5 and _game.capacity() == 190 and _game.speed() == 22, "辎重、军粮、速度")
	await _tap(KEY_I)
	await _click("Filter"+str(Book.FILTERS.keys().find("mount")))
	check(_book.find_child("Train_cart",true,false) != null and _book.find_child("Train_pack",true,false) != null and _book._items.is_empty(),"车与驮具不作为散件")
	await _click("Filter"+str(Book.FILTERS.keys().find("food")))
	check(_book.find_child("Train_"+sample[0],true,false) is Label and _book._items.is_empty() and not _world.sheet_panel.cargo.visible,"军粮只读，不能远程装卸")
	await _shot("TrainFood")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_P)
	await _frames(4)
	var sheet := _world.sheet_panel
	check(sheet.page == "troops" and sheet._wagon.is_visible_in_tree(), "部队里出现新马车")
	await _shot("PartyWagon")
	check(sheet._wagon is Panel and not sheet.find_child("ArmyWagon",true,false), "部队页只有马车状态")
	await _tap(KEY_ENTER)
	check(not sheet.cargo.visible and sheet.page == "troops" and not sheet.display_cart(_world,1), "进城不能靠按键或失效车号打开辎重")
	await _tap(KEY_F)
	check(not _world.sheet_open and _hero.is_processing_input(), "退出部队正常")
	_game.armies.add_troops("player", "qin_t1_01", 3)
	_world._open_sheet("forces")
	await _frames(4)
	await _click("Info_affairs",sheet)
	var gold := _game.money.gold
	await _click("Gift",sheet)
	check(_game.morale == 61 and _game.money.gold == gold - 80, "犒赏含英雄")
	check(sheet.page=="affairs" and not sheet.find_child("Promote_qin_t1_01_qin_t2_01",true,false),"信息军务不能直接升阶")
	await _tap(KEY_ESCAPE)
	await _town_option("forge")
	await _click("Tab_smith")
	await _click("Craft_qin_t1_01_qin_t2_01")
	check(_game.uniforms.get("qin_t2_01")==1 and _game.armies.available("qin_t2_01")==0,"打造后配发前")
	check(_book.find_child("Promote_qin_t1_01_qin_t2_01",true,false).disabled,"无历练时允许预制军装，不能立即配发")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_T)
	var training = _world.wait_menu
	training._choose(2)
	training._days_slider.value = 0
	training._hours_slider.value = 4
	await _mouse(MOUSE_BUTTON_LEFT, training._ok.get_global_transform_with_canvas() * (training._ok.size * 0.5))
	check(_game.armies.qualified("qin_t1_01")==1, "三名新兵操练四小时，可晋升一人")
	await _town_option("forge")
	await _click("Tab_smith")
	await _shot("Promotion")
	await _click("Promote_qin_t1_01_qin_t2_01")
	check(_game.armies.available("qin_t2_01") == 1 and _game.money.gold == gold - 480, "铁匠铺配发升阶")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_C)
	await create_timer(.73).timeout
	if not check(_book.visible and _book.page=="study" and _book.section=="skills" and is_instance_valid(_book._stars),"C 从街道进入天赋星环"):
		return
	check(not _book._stars._ring.has("医术") and not _book._body.has_node("Skill_医术"),"天赋只显示个人等级，不混入同行医术")
	await _shot("Study")
	await _tap(KEY_P)
	await create_timer(.26).timeout
	check(_world.sheet_open and not _book.visible and sheet.page=="troops" and not paused,"从天赋按 P 进入真实名册")
	await _click("TeamSkills",sheet)
	await _click("PartySkill_医术",sheet)
	await create_timer(.25).timeout
	var party := sheet._party
	check(party.panel.is_visible_in_tree() and party.selected=="医术" and _game.effective("医术")==2 and party.labels.effective.text=="2 级" and party.labels.source.text.contains("季蘅"),"信息队伍显示酒肆招募的医者")
	check(party.labels.study.text.contains("养伤") and party.labels.effect.text.contains("%.1f" % _game.recovery_rate()) and party.labels.practice.text.contains("%.1f" % _game.growth.xp.get("医术",0.0)),"队伍医术跟随实际养伤历练与恢复量")
	for desc:Label in [party.labels.source,party.labels.effect,party.labels.study]:
		check(desc.get_visible_line_count()==desc.get_line_count() and desc.get_global_rect().end.x<=sheet._panel.get_node("SecondaryBand").get_global_rect().position.x,"技能说明在左侧完整显示 "+str(desc.name))
	await _shot("PartyMedicine")
	await _tap(KEY_P)
	await _tap(KEY_C)
	await create_timer(.74).timeout
	await _tap(KEY_J)
	check(_book.visible and paused and _book.page=="post" and _book.section=="town" and not _book._sky.visible and _book._stars==null and not _book._expanded,"C 切 J 进入驿站并恢复城务布局")
	await _shot("Post")
	var choices := _game.routes("xianyang")
	await _click("Accept_" + choices[0].id)
	check(not _game.job.is_empty() and _game.job.to == choices[0].id and _game.job.pay == choices[0].pay, "驿站接信")
	print("[城镇实测] 接信 ", _game.order_text(), " 余钱 ", _game.money.gold)


func _save_check() -> void:
	var snap: Dictionary = JSON.parse_string(JSON.stringify(_world._save_snapshot(), "", true, true))
	# 分钟余量、各国时钟和战线计时在 JSON 十进制往返时可能有末位差。回读必须精确等于磁盘值。
	var expected := _game.snapshot()
	for key in ["field", "heal"]:
		check(snap.campaign.has(key) and absf(expected[key] - snap.campaign[key]) < 1e-11, "计时余量精度 " + key)
		expected[key] = snap.campaign[key]
	# states 的第 3 项是地方日进度，fronts 的第 3 项是两国交战轮次内的进度。
	for group in ["states", "fronts"]:
		for id: String in expected.war[group]:
			var row: Array = expected.war[group][id]
			var saved: Array = snap.campaign.war[group].get(id, [])
			if check(saved.size() == row.size() and absf(row[2] - saved[2]) < 1e-11,
					"战局时钟精度 %s %s" % [group, id]):
				row[2] = saved[2]
	var clock := Clock.new()
	clock.restore(snap.t, snap.world_time)
	var army := Armies.new(clock)
	var hire := Rules.new(clock, army)
	var game := Campaign.new(clock, army, hire, _game.region)
	check(snap.v == 5 and army.load_catalog() and army.restore(snap.armies) and hire.setup() and hire.restore(snap.recruitment)
			and game.setup() and game.restore(snap.campaign) and game.snapshot() == expected, "主档跨实例还原")
	check(game.gear.shield_ready() and game.money.gold == _game.money.gold and game.gear.worn("qin_body_t3")
			and game.effective("医术") == 2 and game.growth.root == "ziwei", "装备状态、英雄与根骨保留")
	var old := snap.duplicate(true)
	old.erase("campaign")
	old.v = 4
	var migrated := _world._migrate_save(old, 4)
	check(game.restore(migrated.campaign) and game.growth.root == "taiwei" and game.rules.origin == "merchant"
			and game.money.gold == _game.money.gold and army.soldier_count() == 3, "旧档保留盘缠部队，补默认根骨")
	for key in ["food", "gear", "growth", "days"]:
		var wrong: Dictionary = snap.campaign.duplicate(true)
		wrong.erase(key)
		check(not game.restore(wrong), "缺损记录拒绝 " + key)


func _route() -> void:
	if _game.job.is_empty():
		check(false, "没有待交驿信")
		return
	var dest := _game.region.place(_game.job.to)
	var amount := int(_game.job.pay)
	var days := Location.distance_km(_world._player_lonlat(), Vector2(dest.lon, dest.lat)) / _game.speed()
	var before := _world.clock_min
	var gold := _game.money.gold
	await _click("Journey")
	var limit := Time.get_ticks_msec() + 60000
	while (_world._traveling or _world.boot_layer != null) and Time.get_ticks_msec() < limit:
		await process_frame
	await _frames(8)
	var elapsed := (_world.clock_min - before) / Clock.DAY
	print("[城镇实测] 抵达 ", _ctl.town().get("name"), " 预计 ", days, " 日，实际 ", elapsed, " 日")
	check(_ctl.town().get("id") == dest.id and absf(elapsed - days) < 0.002, "实际抵达，可在城内交付")
	check(_ctl.town_menu.delivery and _ctl.town_menu.visible and _ctl.town_menu.kind == "城池" and _ctl.town_menu.width_m == 840, "旅行后换城并显示可交信")
	await _tap(KEY_TAB)
	await create_timer(0.25).timeout
	check(_ctl.town_menu.active_count()==6 and _ctl.town_menu.find_child("Town_post",true,false).is_visible_in_tree(),"抵达投递地后才出现驿站条签")
	await _shot("TownDelivery")
	await _click("Town_post",_ctl.town_menu)
	check(_book.visible and _book.page == "post", "城务进入驿站交付")
	await _shot("Mail")
	await _click("Deliver")
	check(_game.job.is_empty() and _game.deliveries == 1 and _game.money.gold == gold + amount and not _game.execute(dest.id, "deliver").ok, "交付只付一次")
	await _tap(KEY_ESCAPE)
	check(not _book.visible and _hero.is_processing_input() and not paused, "关闭后可继续")
	check(_ctl.town_menu.visible and not _ctl.town_menu.delivery, "交信后红点消失")
	check(_game.carts==1 and _game.train.manifest().is_empty() and _game.gear.bag.count("qin_body_t1")==1, "跨城不自动把行囊物品装车")

func _four_slots() -> void:
	await _store()
	check(_book.visible and _book.page=="market","栎阳集市")
	var search := _book.trade._search
	if check(search != null, "集市搜索框"):
		search.grab_focus()
		for letter in "限步战":
			var event := InputEventKey.new()
			event.unicode = letter.unicode_at(0)
			event.pressed = true
			Input.parse_input_event(event)
			await _frames(2)
		check(search.text == "限步战", "集市中文输入")
		await _frames(4)
		check(_book.find_child("Add_w_crossbow_t1",true,false) != null and _book.find_child("Add_w_bow_t1",true,false) == null, "按配置标签筛选弩")
		await _click("Add_w_crossbow_t1")
		check(_book.trade.order.lines.get("w_crossbow_t1") == 1 and not _book.trade._model.rig.parts.has("w_crossbow_t1"), "购物入囊不自动试持木弩")
		await _shot("WeaponSearch")
		await _click("UndoAll")
		search.grab_focus()
		await _tap(KEY_ESCAPE)
		check(_book.visible and not search.has_focus(), "搜索框 Esc 不关闭商店")
		search.clear()
		_book.trade._search_changed("")
		await _frames(3)
	await _drag_trade("qin_body_t1",1)
	check(_book.trade._net.text.begins_with("+"),"卖出为正")
	await _shot("Sell")
	await _drag_trade("qin_body_t1",0)
	await _click("Add_w_bow_t1")
	await _click("Add_w_arrow_t1")
	await _click("Complete")
	await _tap(KEY_I)
	for id in ["w_bow_t1","w_arrow_t1"]:
		await _click("Item_" + id)
		if id == "w_arrow_t1":
			var button := _book.find_child("Wear", true, false) as Button
			check(button.disabled and _game.gear.rack().size() == 4, "四格满时必须先选一格")
			await _click("Carry2")
			await _shot("ReplaceSlot")
		await _click("Wear")
	check(_game.gear.rack() == ["w_sword_t1", "w_arrow_t1", "w_shield_t1", "w_bow_t1"]
			and _game.gear.drawn == "bow" and _game.gear.bag.count("w_greatsword_t1") == 1, "替换双手剑，剑盾弓箭共存")
	await _click("Filter"+str(Book.FILTERS.keys().find("material")))
	check(_book._items.is_empty() and _game.gear.worn("w_arrow_t1") and _game.gear.worn("w_shield_t1"),"已携行的箭袋与盾只在格位显示")
	await _click("Carry4")
	check(_book._filter=="" and _book.selected=="w_bow_t1" and _book._slots.size()==10 and _book._slots["武4"].get_meta("chosen",false),"第四携行位跨分类定位弓并保留步行十格")
	await _shot("FourSlots")
	var in_bag := _game.gear.snapshot()
	await _mouse(MOUSE_BUTTON_WHEEL_UP, Vector2(670,320))
	await _tap(KEY_BACKSLASH)
	check(_game.gear.snapshot() == in_bag, "行囊内滚轮和 X 不干扰角色")
	await _tap(KEY_ESCAPE)
	await _wait_kit()
	check(_hero.loadout.held == "bow" and not _hero.has_weapon and not _hero.loadout.shield, "换弓自动收盾")
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	Input.parse_input_event(press)
	await create_timer(1.82).timeout
	check(_ctl._reticle.visible and _hero.loadout.ranged.phase == "hold", "主世界按住出现准星")
	check(_ctl._reticle.get_global_rect().get_center().distance_to(root.get_visible_rect().get_center()) < 0.51,
			"准星不受弹药文本、字体和窗口大小影响")
	check(_hero.camera_3d.position.is_equal_approx(_hero.cam_default_marker.position), "主世界持弓瞄准保持普通步行机位")
	await _shot("WorldBowAim")
	await _tap(KEY_I)
	press = press.duplicate()
	press.pressed = false
	Input.parse_input_event(press)
	await _frames()
	check(_book.visible, "持弓保持时打开行囊")
	check(not _hero.loadout.busy() and not _ctl._reticle.visible, "打开时立即收回并隐藏准星")
	check(_game.gear.arrow_count("w_arrow_t1") == 30, "开行囊无损取消")
	await _tap(KEY_ESCAPE)
	for source in ["waist","rear"]:
		if source == "rear":
			await _tap(KEY_R)
		var left := _game.gear.arrow_count("w_arrow_t1")
		await _mouse(MOUSE_BUTTON_LEFT, Vector2(640,360))
		check(_game.gear.quiver == source and _hero.loadout.action == "arrow" and _hero.loadout.active_clip == "switch_down" and _hero.loadout.rig.socket_for("w_arrow_t1") == "Hips", "主世界取箭 " + source)
		await create_timer(0.82).timeout
		check(_hero.loadout.rig.fetched.visible and not _hero.is_attacking and _hero.weapon_hitbox.disabled, "取箭后没有近战判定")
		check(_game.gear.arrow_count("w_arrow_t1") == left, "取箭不扣库存")
		await create_timer(2.0).timeout
		check(_game.gear.arrow_count("w_arrow_t1") == left - 1 and not _hero.loadout.busy()
				and not _hero.loadout.rig.fetched.visible, "短按完成一发并复位 " + source)
	await _mouse(MOUSE_BUTTON_WHEEL_UP, Vector2(640,360))
	await _wait_kit()
	check(_hero.loadout.shield and _hero.loadout.held == "side" and not _hero.loadout.rig.fetched.visible, "滚轮换回剑盾，箭自动归位")
	await create_timer(0.92).timeout
	check(_hero.camera_3d.position.is_equal_approx(_hero.cam_default_marker.position), "换剑后恢复战役机位")
	await _shot("WorldKit")


func _store_dressing() -> void:
	var g := _game.gear
	var before := g.snapshot()
	var money := _game.money.gold
	await _store()
	var p := _book.trade
	check(not _hero.riding and not p._slots.has("马甲") and p.find_child("TurnMount",true,false)==null,"步行没有马甲位")
	await _click("Item_ma_bard_t2",p)
	check(not p._model.shows_mount() and not p.order.dirty(),"步行单击只显示说明")
	await _drag_trade("ma_bard_t2",0)
	check(p.order.bought("ma_bard_t2")==1 and not p.order.outfit.worn("ma_bard_t2"),"步行仍能把马甲购入行囊")
	await _tap(KEY_ESCAPE)
	var horse := _world.get_node("Horse") as Node3D
	horse.global_position = _hero.global_position+Vector3(1.,.1,1.)
	await _hero._mount(horse)
	await _frames(4)
	await _store()
	p = _book.trade
	check(p._slots.size()==11 and p._slots.has("马甲") and p.find_children("PrimaryBand","",true,false).size()==1, "两份清单共用一列分类和独立马甲位")
	await _click("SlotBarding",p)
	var bard := "ma_bard_t2"
	var path := "ma/Skeleton3D/HorseBarding"
	check(p._keys[p._filter]=="mount" and p.find_child("Item_"+bard,true,false)!=null,"马甲位直达车马分类")
	await _click("TurnMount",p)
	check(p._model.shows_mount() and not p.order.dirty(),"切换到当前坐骑")
	await _click("TurnMount",p)
	check(not p._model.shows_mount() and not p.order.dirty(),"切换回人物")
	await _shop_drag("Item_"+bard,"SlotHead")
	check(not p.order.dirty(),"马甲不能穿到人物身上")
	await _shop_drag("Item_"+bard,"SlotBarding")
	check(p.order.outfit.worn(bard) and p._model.shows_mount() and p.order.quote().net==-g.price(bard)
			and not g.worn(bard),"马甲试穿与真实货款分开")
	await _shot("TradeBarding")
	await _click("Pose",p)
	check(p._model.shows_mount() and not p._model._horse.has_node(path) and p.order.outfit.worn(bard),"裸马对照不动订单")
	await _click("Pose",p)
	check(p._model._horse.has_node(path),"恢复马甲对照")
	await _shop_drag("SlotBarding","Store")
	check(not p.order.dirty() and not p._model.shows_mount() and p._model._actor.visible,"拖回撤单，预览重新显示人物")
	await _click("TradeFilter"+str(p._keys.find("armor")),p)
	check(p.find_child("Item_qin_helm_t2",true,false)!=null and p.find_child("Bag_qin_body_t1",true,false)!=null
			and p.find_child("Item_w_bow_t1",true,false)==null and p.find_child("Bag_w_greatsword_t1",true,false)==null,
			"右栏衣甲分类同时筛选商铺和行囊")
	await _click("Item_qin_helm_t2",p)
	check(p._model._equipped.get("头")=="qin_helm_t3" and not p.order.dirty() and p._name.text==g.display_name("qin_helm_t2"),"选中货物只显示说明，不会试戴")
	await _shop_drag("Item_qin_helm_t2","SlotBody")
	check(not p.order.dirty(), "商铺拖入错误格位不下单")
	await _shop_drag("Item_qin_helm_t2","SlotHead")
	check(p.order.outfit.worn("qin_helm_t2") and p.order.owned("qin_helm_t3")==1 and p.order.owned("qin_helm_t2")==0
			and p.find_child("Bag_qin_helm_t2",true,false)==null and p.order.quote().net==-70, "新头盔直穿，原头盔归右栏")
	await _shop_drag("SlotHead","Store")
	check(p.order.lines.is_empty() and not p.order.outfit.worn("qin_helm_t2") and not p._model._equipped.has("头"),"直穿商品拖回撤销并更新外观")
	await _shop_drag("Bag_qin_body_t1","SlotBody")
	check(p.order.outfit.worn("qin_body_t1") and p.order.owned("qin_body_t3")==1, "行囊散件拖到指定身甲格")
	await _shop_drag("SlotBody","Bag")
	check(not p.order.outfit.worn("qin_body_t1") and p.order.owned("qin_body_t1")==1, "衣甲拖回右栏卸下")
	await _click("TradeFilter0",p)
	await _shop_drag("Carry2","Store")
	check(p.order.sold("w_arrow_t1")==1 and p._net.text.begins_with("+"), "携行箭袋可直接卖出")
	await _shop_drag("Item_w_arrow_t1","Carry2")
	check(p.order.outfit.arrow_count("w_arrow_t1")==28 and p.order.lines.is_empty(), "拖回已射两支的原箭袋")
	await _click("UndoAll",p)
	check(not p.order.dirty() and g.snapshot()==before and _game.money.gold==money, "撤销不动真实行装")
	await _shop_drag("Carry1","Carry4")
	check(p.order.outfit.equipped_slot("w_sword_t1")=="武4" and p.order.outfit.equipped_slot("w_bow_t1")=="武1", "携行格之间可直接交换")
	await _tap(KEY_ESCAPE)
	check(g.snapshot()==before and _game.money.gold==money,"关闭商店还原换装与买卖")
	await _store()
	await _shop_drag("Bag_qin_body_t1","SlotBody")
	await _shop_drag("Carry2","Bag")
	check(not _book.trade._confirm.disabled and _book.trade.order.quote().net==0,"只换装也能完成")
	check(_book.trade.order.outfit.worn("qin_body_t1") and _book.trade.order.loose.arrow_count("w_arrow_t1",false)==28, "整理货单后衣甲和箭袋位置正确")
	await _click("Complete",_book.trade)
	await _wait_kit()
	if not check(_book.trade == null, "只换装确认后已结束交易"):
		print("[换装] ",_book.trade._status.text," ",_book.trade.order.quote())
		return
	check(g.worn("qin_body_t1") and g.bag.count("qin_body_t3")==1 and g.arrow_count("w_arrow_t1",false)==28
			and not _hero.loadout.rig.parts.has("w_arrow_t1") and _game.money.gold==money,"完成后实景和库存同步，换装免费")
	await _store()
	await _shop_drag("Item_w_javelin_t1","Carry2")
	await _shop_drag("Item_w_javelin_t1","Carry3")
	var basket := _book.trade.order
	check(basket.bought("w_javelin_t1")==2 and basket.outfit.ready_count()==10 and _book.trade._model.rig.cases.size()==2,"商铺两袋同款合并十支")
	await _shop_drag("Carry3","Store")
	check(basket.bought("w_javelin_t1")==1 and basket.outfit.ready_count()==5,"只撤销第二袋")
	await _click("TradeFilter"+str(_book.trade._keys.find("material")),_book.trade)
	await _shop_drag("Item_misc_linen","Bag")
	check(basket.bought("misc_linen")==1 and _book.trade._use.disabled,"麻布归入材料，不能试穿")
	await _shop_drag("Bag_misc_linen","Store")
	await _click("TradeFilter0",_book.trade)
	await _shop_drag("Item_qin_helm_t1","SlotHead")
	await _shot("TradeOutfit")
	await _click("Complete",_book.trade)
	await _wait_kit()
	check(g.worn("w_javelin_t1") and g.worn("qin_helm_t1") and _game.money.gold==money-g.price("w_javelin_t1")-g.price("qin_helm_t1")
			and _hero.loadout.rig.parts.has("w_javelin_t1") and g.bag.count("qin_helm_t3")==1, "商铺直接购入并装备，实景同步")
