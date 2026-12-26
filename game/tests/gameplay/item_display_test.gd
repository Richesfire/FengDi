extends "res://tests/gameplay/campaign_scene_test.gd"
## 独立新局。仅构造菜单和货单，不读取玩家存档。
const Regions := preload("res://scripts/world/world_regions.gd")
const Pointer := preload("res://scripts/ui/common/bronze_cursor.gd")

class Walker extends CharacterBody3D:
	var riding := false


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.has("--fresh"):
		quit(2)
		return
	for arg in args:
		if arg.begins_with("--book-shots="):
			_shots = arg.trim_prefix("--book-shots=")
	var clock := Clock.new()
	var armies := Armies.new(clock)
	var rules := Rules.new(clock,armies)
	var places := Regions.new()
	places.load_world(clock,true)
	clock.set_country("秦")
	_game = Campaign.new(clock,armies,rules,places)
	check(armies.load_catalog() and rules.setup() and _game.setup(),"正式数据")
	check(_game.choose_origin("military","taiwei"),"军户")
	var gear := _game.gear
	var helm := "qin_helm_t2"
	var arrow := "w_arrow_t1"
	for id in ["qin_helm_t1","qin_body_t1","w_sword_t2","w_spear_t1","misc_linen",helm]:
		check(gear.add(id),"行囊 "+id)
	check(gear.put_on("qin_helm_t1") and gear.add(arrow,7) and gear.add(arrow,15),"头盔与开封箭袋")
	var before := gear.snapshot()
	var purse := _game.money.gold
	_hero = Walker.new()
	root.add_child(_hero)
	_book = Book.new()
	root.add_child(_book)
	root.size = Vector2i(1440,810)
	Book.Palace.reduced_motion = true
	var pointer := Pointer.new()
	root.add_child(pointer)
	var hover := Pointer.glyph(Pointer.STEPS)
	var idle_image := Pointer.render(Pointer.glyph(0))
	for cursor in [Pointer.glyph(0),hover,Pointer.TEXT,Pointer.RESIZE]:
		var image := Pointer.render(cursor)
		check(image!=null and image.get_size()==Vector2i(36,36) and image.get_used_rect().has_area(),"指针渲染")
	if DisplayServer.get_name()!="headless":
		for shape in [Input.CURSOR_CAN_DROP,Input.CURSOR_FORBIDDEN]:
			check(pointer._shown.get(shape)==Pointer.STEPS,"拖放仅显示朱印，无额外符号")
	var tip := Rect2i(0,0,15,15)
	for frame in range(Pointer.STEPS*2+1):
		var image := Pointer.render(Pointer.glyph(frame))
		check(image.get_region(tip).get_data()==idle_image.get_region(tip).get_data(),"朱印旋转时箭尖不变，无点击波纹")
	check(Pointer.render(hover).get_data()!=idle_image.get_data(),"悬停时朱印旋转")
	check(pointer._advance(.01,true)==Pointer.STEPS,"减少动效时直接显示悬停状态")
	Book.Palace.reduced_motion = false
	var step := pointer._advance(.075,false)
	check(step>0 and step<Pointer.STEPS,"离开控件时朱印平滑复位")
	check(pointer._advance(.2,false)==0,"静止时不循环播放")
	Book.Palace.reduced_motion = true
	await _frames()
	_book.show_book(_game,_hero,places.place("xianyang"),"market")
	await _frames()
	var shop := _book.trade
	for side in 2:
		check(shop._headings[side].keys()==["type","name","quantity","price"],"双栏四列")
		for key in ["name","quantity","price","type"]:
			await _click("Sort"+str(side)+key)
			check(shop._sort[side]==key and shop._ascending[side],"升序 "+key)
			await _click("Sort"+str(side)+key)
			check(not shop._ascending[side],"降序 "+key)
		await _click("Sort"+str(side)+"type")
	await _click("Item_"+helm)
	check(shop._name.text==gear.display_name(helm) and not shop.order.dirty(),"点击只查看")
	Book.Palace.reduced_motion = false
	var button: Button = shop._row_buttons[0][helm]
	await _frames(5)
	var mouse := InputEventMouseMotion.new()
	mouse.position = button.get_global_rect().get_center()
	mouse.global_position = mouse.position
	Input.parse_input_event(mouse)
	await _frames()
	if DisplayServer.get_name()!="headless":
		await create_timer(.22).timeout
		check(pointer._hover==1.0,"鼠标移至商品行，朱印转至菱形")
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		pointer._input(click)
		check(pointer._advance(.02,true)>Pointer.STEPS,"点击只转动尾印")
		await create_timer(.23).timeout
		check(pointer._press==0.0,"按压反馈结束")
	Book.Palace.reduced_motion = true
	var display := _book.item_display
	check(display.has_node("Hover") and display.get_node("Hover").get_child_count()==2,"悬停对比")
	await _shot("TradeComparison")
	await _click("More")
	check(shop.order.bought(helm)==1 and shop.order.owned(helm)==2,"增购不影响旧件")
	var slider := shop.find_child("Amount",true,false) as HSlider
	if slider:
		slider.value = 3
		check(shop.order.bought(helm)==3 and shop.order.quote().net==-3*gear.price(helm),"批量计价")
		await _shot("TradeAmount")
		slider.value = 0
		check(not shop.order.dirty() and shop.order.owned(helm)==1,"归零不卖旧件")
	await _click("Inspect")
	check(display.has_node("InspectItem") and not shop.order.dirty(),"查看不下单")
	await _shot("TradeInspect")
	await _tap(KEY_ESCAPE)
	check(not display.has_node("InspectItem") and _book.visible,"Esc 只关查看")
	await _click("Bag_"+arrow)
	await _click("More")
	check(shop.order.owned_arrows(arrow)==15,"先卖余量少的袋")
	await _click("Less")
	check(shop.order.owned_arrows(arrow)==22 and not shop.order.dirty(),"撤销恢复余量")
	await _click("Item_w_javelin_t1")
	await _click("Inspect")
	await _shot("TradeWeapon")
	await _tap(KEY_ESCAPE)
	await _click("Item_horse_riding")
	await _click("Inspect")
	check(display.has_node("InspectItem"),"马券预览")
	var notes := display.get_node("InspectItem").find_children("*","Label",true,false)
	check(notes.any(func(l): return "马厩" in l.text and l.size.y>30),"多行马券说明有足够高度")
	await _shot("TradeHorse")
	await _click("CloseInspect")
	await _click("Item_"+helm)
	await _click("TryOn")
	check(shop.order.outfit.worn(helm) and not gear.worn(helm),"试装仅改货单")
	shop.reset()
	await _shop_drag("Item_"+helm,"SlotHead")
	check(shop.order.outfit.worn(helm),"原有拖放试装")
	check(gear.snapshot()==before and _game.money.gold==purse,"未结算不扣钱不换装")
	_book.show_book(_game,_hero,{},"bag")
	await _frames()
	await _click("Sort-1name")
	check(_book._inventory._sort=="name","行囊按名称排序")
	await _click("Item_"+helm)
	await _shot("Inventory")
	var bag_row: Button = _book._items[helm]
	await _mouse(MOUSE_BUTTON_RIGHT,bag_row.get_global_rect().get_center())
	check(_book.item_display.has_node("InspectItem"),"行囊右键查看")
	await _tap(KEY_ESCAPE)
	check(gear.snapshot()==before,"查看不改变实装")
	print("[物品界面] ",_checks," 项，失败 ",_errors)
	print("[物品界面] ", "PASS" if _errors==0 else "FAIL")
	quit(1 if _errors else 0)
