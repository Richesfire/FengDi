extends Node
const Keys := preload("res://scripts/input/bindings.gd")
## 把游戏指令接到真实聚落、角色和 UI。收入开销只落在 Campaign 共用的钱袋。
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Gear := preload("res://scripts/world/world_gear.gd")
const TownMenu := preload("res://scripts/ui/town/town_menu.gd")
const Book := preload("res://scripts/ui/town/campaign_book.gd")
const Outfit := preload("res://scripts/world/world_outfit.gd")
const Street := preload("res://scripts/settlements/recruit_street.gd")
const Loadout := preload("res://action/scripts/loadout_motion.gd")
var book := Book.new()
var town_menu := TownMenu.new()
var _town_input := false
var _town_hidden: Array[Node] = []
var _world: Node
var _game: Campaign
var _hero: CharacterBody3D
var _street: Street
var _kit: Loadout
var _hidden: Array[CanvasLayer] = []
var _input_before := false
var _walked := 0.0
var _rode := 0.0
var _refresh_costume := false
var _dirty_kit := false
var _warned := false
var _prior_days := 0
var _pending_page := ""
var _reticle := preload("res://scripts/ui/common/ranged_reticle.gd").new()
var _was_riding := false


func setup(world: Node, game: Campaign, hero: CharacterBody3D, street: Street) -> void:
	_world = world
	_game = game
	_hero = hero
	_street = street
	_world.ui_layer.add_child(town_menu)
	town_menu.chosen.connect(_town_choice)
	town_menu.entered.connect(_enter_site)
	town_menu.dismissed.connect(close_town)
	add_child(book)
	book.dismissed.connect(_back)
	book.command.connect(_command)
	book.visit_action.connect(_talk_choice)
	book.journey.connect(_journey)
	book.roster_requested.connect(_roster)
	_game.recovery_due.connect(_heal)
	_hero.enable_loadout()
	_kit = _hero.get("loadout")
	_hero.world_hit.connect(_hit)
	_hero.world_practice.connect(_game.practice)
	_hero.weapon_practice.connect(_train_weapon)
	_hero.loadout_input.connect(_shortcut)
	_kit.finished.connect(_readied)
	_kit.ranged.consume = _consume_shot
	_world.ui_layer.add_child(_reticle)
	_apply(false, true)
	_prior_days = _game._day_count


func _train_weapon(style: String) -> void:
	_game.growth.weapon_practice(style)


func _sync_horse_barding() -> void:
	if is_instance_valid(_world.remounts):
		_world.remounts.sync_armor()
		return
	var horse := _world.get_node_or_null("Horse")
	if horse and horse.has_method("apply_barding"):
		horse.apply_barding(str(_game.gear.hero.get("equip", {}).get("马甲", "")))


func _apply(animate: bool, costume := false) -> void:
	_hero.melee.mastery = _game.growth.mastery
	var gear := _game.gear
	if _hero.riding and gear.drawn != "empty" and not Gear.Profile.mounted(gear.primary()):
		gear.draw("empty")
	_hero.apply_equipment(gear.incoming(), gear.outgoing(), gear.movement())
	_sync_horse_barding()
	if costume:
		var actor := _hero.get_node("CharacterRig/character") as Node3D
		actor.set_meta("fd_face",_game.identity.face)
		Outfit.apply(actor, gear.bag.equipped_by("player"))
	if not animate or _dirty_kit:
		_kit.equip(gear.rack(), gear.primary() if gear.drawn != "empty" else "", gear.shield_id() if gear.shield_ready() else "",
				gear.arrow_id(), gear.quiver, animate, gear.throw_bags())
		_dirty_kit = false


func apply_origin() -> void:
	_game.cross_gate(str(town().get("id","")),false)
	_apply(false, true)


func _wardrobe(post: String) -> void:
	if _game.wardrobe_city==post or _game.rules.origin=="" or _world.boot_layer != null or _world._traveling or _world._soul or _hero.is_defeated():
		return
	if book.visible or _hero.lmb_held or _hero.is_mounting or _hero.is_dismounting or not _hero.kit_ready():
		return
	var chased: bool = _game.active_battle or (_world.wilds!=null and _world.wilds.chased_into(post))
	if _game.cross_gate(post,chased):
		_apply(false,true)
		_world.toast("已换上平民装" if _game.gear.active_set==Gear.CIVIL else "出城，已换回战装")
	elif chased and post!="":
		_world.toast("有追兵，保留战装")


func town() -> Dictionary:
	if not is_instance_valid(_street) or not _street.inside():
		return {}
	return _game.region.place(_street.place.get("id", ""))


func _town_tick() -> void:
	var allowed: bool = not (_world._soul or _world.sheet_open or _world.map_open or _world.tab_held
			or _world._traveling or _world.boot_layer != null or _world.wait_menu.visible
			or _world.recruit_dialog.visible or _hero.is_defeated() or book.visible)
	var id: String = _street.place.get("id", "") if _street.inside() else ""
	_wardrobe(id)
	var due: bool = id != "" and _game.job.get("to", "") == id
	if town_menu.place_id != id or town_menu.delivery != due:
		town_menu.mark(_game.region.place(id), due, roundi(2.0 * float(_street.place.get("half",0.0))) if id != "" else 0)
	if town_menu.expanded:
		if not allowed or _game.active_battle or _hero.is_hit_stunned():
			close_town()
		else:
			town_menu.set_guide(_street.recruit_hint())
			if is_instance_valid(town_menu.branch) and town_menu.branch.day!=_game.market.day():
				_branches(town_menu.branch.kind,town_menu.branch._selection)
	town_menu.visible = allowed and town_menu.place_id != ""


func open_town() -> void:
	_town_tick()
	if town_menu.expanded:
		close_town()
		return
	if not town_menu.visible:
		_world.toast("进城或入镇后可办理城务")
		return
	if not _game.active_battle:
		_kit.interrupt_ranged(true)
		_reticle.hide()
	if _game.active_battle or not _hero.kit_ready() or _hero.lmb_held or _hero.is_holding_cam:
		_world.toast("当前动作结束后再打开城务")
		return
	_world._short_interact = false
	_town_input = _hero.is_processing_input()
	_hero.set_process_input(false)
	_hero.world_ui_blocked = true
	for layer in [_hero.get_node_or_null("PlayerHUD"), _world.get_node_or_null("UI"), _world.hud.hud_minimap]:
		if layer!=null and layer.visible:
			_town_hidden.append(layer)
			layer.visible = false
	_street.show_labels(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	town_menu.open(_street.recruit_hint())


func close_town() -> void:
	if not town_menu.expanded:
		return
	town_menu.close()
	_world._short_interact = false
	for layer in _town_hidden:
		if is_instance_valid(layer):
			layer.visible = true
	_town_hidden.clear()
	_street.show_labels(true)
	_hero.world_ui_blocked = false
	if _town_input and not _hero.is_defeated():
		_hero.set_process_input(true)
	_town_input = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _town_choice(which: String) -> void:
	if town_menu.place_id!=town().get("id",""):
		close_town()
	elif which in Book.Directory.TYPES:
		_branches(which)
	else:
		show_page(which)


func _branches(which: String, index := 0) -> void:
	if town_menu.expanded and not _game.active_battle and town_menu.place_id==town().get("id",""):
		town_menu.unfold(book,_game,_street.place.get("shops",[]),which,maxi(0,index))


func _enter_site(kind: String, reference: String, speaker: String, index: int) -> void:
	var menu := town_menu.branch
	if not is_instance_valid(menu) or menu.kind!=kind or town_menu.place_id!=town().get("id",""):
		return
	if menu.day!=_game.market.day():
		_branches(kind,index)
		return
	show_page(kind,reference,speaker,index)


func _heal(amount: float) -> void:
	if amount <= 0.0 or _hero.is_defeated() or _hero.health <= 0:
		return
	_hero.health = minf(_hero.max_health, _hero.health + amount)
	_hero.call("_update_health_bar")


func _hit(amount: float) -> void:
	if amount <= 0.0:
		return
	_game.practice("铁骨")


func _process(delta: float) -> void:
	if _hero != null:
		_town_tick()
		_aim_display()
		if _was_riding != _hero.riding:
			_was_riding = _hero.riding
			if _hero.riding and _game.gear.drawn != "empty" and not Gear.Profile.mounted(_game.gear.primary()):
				_game.gear.draw("empty")
				_apply(false)
				_world.toast("已收起限步战武器")
	if _hero == null or _world.boot_layer != null or _world._traveling or _hero.is_defeated():
		return
	if _prior_days != _game._day_count:
		_prior_days = _game._day_count
		if _game.morale < 40 and not _warned:
			_world.toast("士气低落，可在「信息 · 队伍」犒赏或进城补充军粮")
		_warned = _game.morale < 40
	if _world._soul or _world.sheet_open or _world.map_open or _world.wait_menu.visible or town_menu.expanded or _game.growth.root == "":
		return
	# 只累计实际步行和骑乘，传送、读档、掉落、加载与自由镜头都不计。
	var speed := Vector2(_hero.velocity.x, _hero.velocity.z).length()
	if _hero.riding and is_instance_valid(_hero.mount_horse):
		_rode += minf(40.0, absf(float(_hero.mount_horse.get("speed")))) * delta
		if _rode >= 1000.0:
			_rode -= 1000.0
			_game.practice("骑术")
	elif _hero.is_on_floor() and _hero.is_moving:
		_walked += minf(speed, _hero.run_speed) * delta
		if _walked >= 500.0:
			_walked -= 500.0
			_game.practice("跑动")


func talk_to(row: Dictionary) -> void:
	if row.is_empty() or not row.has("shop") or not is_instance_valid(row.actor) or town().is_empty() or _game.active_battle:
		return
	if not _street._can_talk(row):
		return
	if row.shop.door:
		show_page(row.shop.page,row.shop.ref)
		return
	show_page("talk")
	if book.visible and book.page=="talk" and not is_instance_valid(book.talk):
		var details: Dictionary = row.shop.duplicate()
		if details.role=="stable" and _world.remounts:
			details["available"] = _world.remounts.claimable(town().id)
		book.speak(row.actor,details,row.label,_talk_choice)


func _rumor(role: String) -> String:
	var city: String = book.city.id
	var news := _game.war.dispatches()
	if role=="stable":
		var available := 0
		for item: String in _game.market.animals:
			available += _game.market.available(city,item)
		if available==0:
			return "今天的马都出了栏。明天一早，再来看看新到的马。"
		return "今日马厩里还有 %d 匹可售。立券后可在此牵马，没牵走的随队到城外。" % available
	if not news.is_empty():
		var latest: Dictionary = news.front()
		if latest.get("title","")!="":
			return "驿站刚传来的消息。"+str(latest.title)+"。"+str(latest.body).left(44)
	var guest := _game.visitor(city)
	if not guest.is_empty() and guest.alive and not guest.joined:
		return "听说%s还在城里，懂些%s。去酒肆打听打听吧。"%[guest.name,guest.skill]
	var count := _street._tickets.size()
	if count>0:
		var ward: String = _street._tickets[0].ward
		return "城里有 %d 人愿意投军。去%s转一圈，或许能遇到合适的人。"%[count,ward]
	return "这阵子没听说谁要投军。等过一两日，再去坊里问问。"


func _talk_choice(action: String) -> void:
	if not book.visible or not is_instance_valid(book.talk):
		return
	var speech := book.talk
	var contact := speech.subject
	var here := town()
	if _game.active_battle or here.get("id","")!=book.city.get("id","") or here.is_empty() or _hero.is_defeated():
		close()
		return
	if is_instance_valid(book.venues):
		_visit_choice(action,here)
		return
	if action=="leave":
		close()
		return
	if action=="redeem" or action.begins_with("lead_"):
		_offer_mount(action,here.id,speech)
		return
	match action:
		"news":
			speech.present(_rumor(contact.role))
		"bargain","price":
			speech.negotiated = true
			var n := _game.market.offer(_game.effective("交易"))
			speech.present("这趟从我这儿买的货，百钱让你 %d 钱。收货的价不变。"%n)
		"trade":
			speech.hide()
			book.show_book(_game,_hero,here,"market",contact.counter,speech.negotiated)
		"forge","smith","post":
			speech.hide()
			book.show_book(_game,_hero,here,action)
			if action=="smith":
				book.open_page("smith")
		_:
			speech.present("还有什么要问的？")


func _offer_mount(action: String, city: String, speech) -> void:
	var contact: Dictionary = speech.subject
	var yard = _world.remounts
	if contact.role!="stable" or not is_instance_valid(yard):
		return
	var available: Array = yard.claimable(city)
	contact.available = available
	if available.is_empty():
		speech.present("您在本厩的马都已牵出。")
		return
	if action=="redeem" and available.size()>1:
		var rows := []
		for id: String in available:
			var record: Dictionary = _game.stables.records[id]
			var name_: String = _game.market.animals[record.item].name
			var armor_id := _game.stables.barding(id,_game.gear)
			var state := "在厩" if record.ticket else "出城途中" if yard.departing.has(id) else "随队"
			var fit := _game.gear.display_name(armor_id) if armor_id!="" else "未披甲"
			rows.append({"ref":id,"title":"马籍 %s　%s　·　%s　·　%s"%[id.substr(1),name_,fit,state]})
		speech.choose_mount(rows)
		return
	var ref: String = available[0] if action=="redeem" else action.trim_prefix("lead_")
	if ref not in available:
		speech.present("这匹马已不在册中，请再挑一匹。")
		return
	var received: Dictionary = yard.lead_out(city,ref,contact)
	contact.available = yard.claimable(city)
	if received.ok:
		_world._save_game()
	speech.present(received.message)


func _visit_choice(action: String, here: Dictionary) -> void:
	var visit := book.venues
	var speech := book.talk
	var contact := speech.subject
	if action=="leave":
		visit.end_conversation()
		return
	if not is_instance_valid(visit.room) or not speech.visible or contact.get("shop_ref","")!=visit.room.shop.ref:
		close()
		return
	var shop := visit.room.shop
	if not _street.place.get("shops",[]).has(shop):
		close()
		return
	if action=="news":
		speech.present(_rumor(contact.role))
		return
	var current := _game.visits.find(_game,shop,contact.id)
	if current.is_empty() or visit.day!=_game.market.day() or current.seed!=contact.seed:
		speech.present("情形有变，改日再谈吧。")
		return
	if action=="visitors" and current.role=="tavern":
		speech.present(visit.roster_text())
		return
	if action in ["official","orders","envoy"] and current.get("post","")==action:
		speech.hide()
		book.show_book(_game,_hero,here,action)
		return
	if not contact.choices.any(func(pair): return pair[0]==action):
		speech.present("这件事已经办过了。")
		return
	var hp: float = _hero.health
	var minute: float = _game._clock.minute
	var result := _game.visits.interact(_game,here.id,shop,contact.id,action,visit.day)
	if result.ok:
		if action=="stay":
			_street.move_runners((_game._clock.minute-minute)/Campaign.Clock.RATE)
			_street.sync()
			_world._update_sun()
			_world.hud.refresh_minimap(true)
			result.message += "　生命恢复 %d 点。"%roundi(_hero.health-hp)
		if _world.field_column!=null:
			_world.field_column.tick(0.,false,false)
		_hero.apply_equipment(_game.gear.incoming(),_game.gear.outgoing(),_game.gear.movement())
		_world._save_game()
	visit.present_result(result.message,result.ok)


func _back() -> void:
	if is_instance_valid(book.venues) and book.venues.return_to_menu:
		var kind: String = book.venues.room.shop.role
		var index := book.venues.selected
		close()
		open_town()
		_branches(kind,index)
		return
	if is_instance_valid(book.talk) and not book.talk.visible:
		book.resume_talk("还想看看什么？")
		return
	close()


func show_page(which: String, door := "", speaker := "", index := -1) -> void:
	var location := {}
	if which in Book.Directory.TYPES:
		if door=="":
			if not town_menu.expanded: open_town()
			_branches(which,index)
			return
		for shop: Dictionary in _street.place.get("shops",[]):
			if shop.ref==door and shop.role==which:
				location = shop
				break
		if location.is_empty() or (speaker!="" and _game.visits.find(_game,location,speaker).is_empty()):
			_world.toast("此处的来客已经换过")
			return
	close_town()
	if book.visible or _world._traveling or _world.boot_layer != null or _world._soul or _world.map_open \
			or _world.wait_menu.visible or _world.recruit_dialog.visible or _hero.is_defeated():
		return
	if not _game.active_battle:
		_kit.interrupt_ranged(true)
		_reticle.hide()
	if _game.active_battle or not _hero.kit_ready() or _hero.lmb_held or _hero.is_holding_cam:
		_world.toast("当前动作结束后再打开")
		return
	if _world.sheet_open:
		_world._close_sheet()
	var place := town()
	if which in Book.TOWN and place.is_empty():
		_world.toast("请先进入城内或镇中")
		return
	if _game.rules.origin == "":
		_pending_page = which
		_world._begin_recruit({})
		return
	_world._short_interact = false
	_input_before = _hero.is_processing_input()
	_hero.set_process_input(false)
	_hero.world_ui_blocked = true
	_world.get_tree().paused = true
	for layer in [_world.ui_layer, _hero.get_node_or_null("PlayerHUD"), _world.get_node_or_null("UI")]:
		if layer is CanvasLayer and layer.visible:
			layer.visible = false
			_hidden.append(layer)
	_street.show_labels(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	book.location = location
	book.officer = speaker
	book.entry_index = index
	book.show_book(_game, _hero, place, which)


func after_origin(confirmed: bool) -> void:
	var target := _pending_page
	_pending_page = ""
	if confirmed and target != "":
		show_page.call_deferred(target)


func close() -> void:
	if not book.visible:
		return
	book.cancel_trade()
	book.end_talk()
	book.end_visit()
	book.visible = false
	for layer in _hidden:
		if is_instance_valid(layer):
			layer.visible = true
	_hidden.clear()
	_street.show_labels(true)
	_hero.world_ui_blocked = false
	if _input_before and not _hero.is_defeated():
		_hero.set_process_input(true)
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if _dirty_kit or _refresh_costume:
		_apply(true, _refresh_costume)
		_refresh_costume = false
	_world._update_hud()


func _leave_shop(receipt: String) -> void:
	close()
	_world.toast(receipt)


func _roster() -> void:
	close()
	_world._open_sheet("troops")


func _command(action: String, id: String, arg: String, count: int) -> void:
	if not book.visible or _hero.is_defeated():
		return
	var place := town()
	if book.city.get("id", "") != place.get("id", ""):
		close()
		_world.toast("已离开原聚落，请重新打开")
		return
	if is_instance_valid(book.editor):
		if action!="save_identity" or id!=book.editor.mode or id not in ["face","flag"] or _game.active_battle:
			return
		var profile := _game.identity.duplicate(true)
		profile[id] = book.editor.draft.duplicate()
		profile = Campaign.Identity.checked(profile)
		if profile.is_empty():
			return
		_game.identity = profile
		_game.revision += 1
		_refresh_costume = id=="face"
		_world._save_game()
		close()
		_world.toast("已更改人物容貌" if id=="face" else "直属部队已换旗")
		return
	if book.trade != null:
		if action != "checkout" or book.trade.motion.closing:
			return
		var purchase := book.trade.order.complete(place.get("id",""))
		if purchase.ok:
			if purchase.equipment_changed:
				_dirty_kit = true
				_refresh_costume = true
			if _world.field_column != null:
				_world.field_column.tick(0.0,false,false)
			if _world.remounts!=null:
				_world.remounts.send(purchase.animals)
			_world._save_game()
			if is_instance_valid(book.talk):
				if book.talk.subject.role=="stable":
					book.talk.subject.available = _world.remounts.claimable(place.id)
				book.trade.motion.dismiss(book.resume_talk.bind(purchase.message))
			else:
				book.trade.motion.dismiss(_leave_shop.bind(purchase.message))
		else:
			book.trade.error(purchase.message)
		return
	if action=="siege_guide":
		if book.page!="orders" or _world.wilds==null or _game.active_battle: return
		_world.wilds.scan()
		for entry: Dictionary in _world.wilds.directory():
			if entry.row.get("post","")!=place.id or _game.war.council.objective(_game.war,entry.row)=="": continue
			_game.parties.tracking = entry.id
			close()
			_world._save_game()
			_world.toast("追踪%s　·　%s %d 米，出城接敌" % [entry.name,entry.direction,roundi(entry.distance)])
			return
		book.feedback({"ok":false,"message":"附近暂未发现目标，可继续办理军令。"})
		return
	if action=="war_order" and id in ["storm","sortie","invest"] and not _street.departing().is_empty():
		book.feedback({"ok":false,"message":"新兵尚未出城归队，请稍候再发兵"})
		return
	var result: Dictionary
	var worn := _game.gear.active_set
	var editing := action in ["drop","wear","take_off"] and book.page=="bag"
	if editing and not _hero.riding and _game.gear.slot(id)==Gear.Equip.MOUNT_SLOT and (action!="drop" or arg!="loose"):
		book.feedback({"ok":false,"message":"骑上坐骑后才能更换马甲"})
		return
	if action == "drop":
		if book.section != "items" or _world.ground_items == null or (arg not in ["loose", "worn"] and arg not in Gear.Equip.SLOTS):
			return
		if editing:
			_game.gear.change_outfit(book.edit_set)
		result = _world.ground_items.release(id, arg != "loose",arg if arg in Gear.Equip.SLOTS else "")
	else:
		if editing:
			_game.gear.change_outfit(book.edit_set)
		result = _game.execute(place.get("id", ""), action, id, arg, count)
	if editing:
		_game.gear.change_outfit(worn)
	if result.ok:
		if action=="war_order":
			book.city = town()
			if book.city.get("country","")!=place.get("country",""):
				_game._clock.set_country(book.city.country)
		if action in ["cart","hero","food","war_order"] and _world.field_column != null:
			_world.field_column.tick(0.0,false,false)
		if action in ["wear","take_off"] or (action == "drop" and arg != "loose"):
			if _game.gear.slot(id) in ["武1","武2"]:
				_dirty_kit = true
			else:
				_refresh_costume = true
		if action in ["draw","shield","quiver","select_extra"]:
			_dirty_kit = true
		_hero.apply_equipment(_game.gear.incoming(), _game.gear.outgoing(), _game.gear.movement())
		_sync_horse_barding()
		_world._save_game()
	book.feedback(result)


func _journey(dest: String) -> void:
	if not book.visible or _game.active_battle:
		return
	var marching := book.page=="orders"
	if marching:
		var city: String = town().get("id","")
		if city=="" or city!=book.city.get("id","") or not _game.war.council.destinations(_game,city).any(func(row): return row.id==dest):
			book.feedback({"ok":false,"message":"战局有变，请重新选择目的地"})
			return
	elif _game.job.get("to", "") != dest:
		return
	var place := _game.region.place(dest)
	if place.is_empty() or town().get("id", "") == dest:
		return
	if _world._enemies_near() or _game.speed(_hero.riding) <= 0.0:
		book.feedback({"ok":false, "message":"附近有敌人或负重过高，无法快速旅行"})
		return
	close()
	await _world._travel_ll(Vector2(place.lon, place.lat), true)
	if town().get("id") == dest:
		_world.toast(("抵达%s　按 %s 会见当地长官查看军令" if marching else "抵达%s　按 %s 选择驿站交信") % [place.name,Keys.caption("wheel")])
		_world._save_game()


func _aim_display() -> void:
	var shot := _kit.ranged
	if shot.phase not in ["reload", "fetch", "ready", "hold", "release"] or shot.committed \
			or _hero.is_holding_cam or _hero.world_ui_blocked or _world._soul or _world._traveling or _hero.is_defeated():
		_reticle.hide()
		return
	var count := _game.gear.ready_count()
	_reticle.show_aim(shot.phase, shot.progress(), count)


func _consume_shot(main: String, arrows: String) -> Dictionary:
	var gear := _game.gear
	if _hero.world_ui_blocked or _hero.is_defeated() or _world._traveling or _world._soul or not gear.consume_ranged(main, arrows):
		return {}
	_game.revision += 1
	_world._save_game()
	return gear.shot_receipt()


func _readied(kind: String) -> void:
	if kind == "loaded":
		_world.toast("弩已上弦　按住左键瞄准，松开发射")
		return
	if kind == "spent":
		var gear := _game.gear
		_hero.apply_equipment(gear.incoming(), gear.outgoing(), gear.movement())
		_sync_horse_barding()
		if gear.drawn in ["bow", "crossbow"] and not gear.has_arrows():
			_world.toast("箭已用尽，可在行囊中携带另一袋箭")
		return
	if kind == "arrow":
		_world.toast("已从%s取箭" % ("后腰" if _game.gear.quiver == "rear" else "腰侧"))
	elif kind in ["side", "pole"]:
		var title: String = _game.gear.table.get_item(_kit.current_id).name
		if _kit.shield:
			title += "　·　" + str(_game.gear.table.get_item(_kit.current_off).name)
		_world.toast(title)


func _shortcut(kind: String) -> void:
	var switching := kind in ["next", "stow", "shield"]
	var loadout_view: Dictionary = _hero.capture_loadout_view() if switching else {}
	if _world.map_open or _world.sheet_open or _world._soul or _world.tab_held or town_menu.expanded or _world._traveling \
			or _world.boot_layer != null or not _hero.kit_ready(switching) or _hero.lmb_held:
		return
	var gear := _game.gear
	var result := {}
	match kind:
		"drop_hand":
			# 和行囊拖出共用落点、权属、余量及存档处理。空手绝不丢背上的东西。
			var item := _kit.current_id if _kit.current_id != "" else _kit.current_off
			if item == "" or _world.ground_items == null or not gear.worn(item):
				return
			result = _world.ground_items.release(item, true)
			if result.ok:
				_apply(false)
				_world._save_game()
			_world.toast(result.message)
			return
		"stow", "next":
			if gear.primary() == "":
				_world.toast("暂无主手，按 %s 配置随身行装"%Keys.caption("bag"))
				return
			var choice := gear.next_main(_hero.riding) if kind == "next" else (gear.primary() if gear.drawn == "empty" else "empty")
			if _hero.riding and (choice.is_empty() or (choice != "empty" and not Gear.Profile.mounted(choice))):
				_world.toast("限步战武器，请下马后再用")
				return
			result = _game.execute("", "draw", choice)
		"shield":
			result = _game.execute("", "shield")
		"quiver":
			if not gear.has_arrows():
				return
			result = _game.execute("", "quiver")
		"ranged":
			if gear.drawn in ["bow", "crossbow"] and not gear.has_arrows():
				_world.toast("先在行囊中配上箭")
			elif gear.drawn in ["bow", "crossbow", "throw"] and gear.primary() == _kit.current_id:
				_kit.start_ranged()
			return
	if result.is_empty():
		return
	if result.ok:
		_dirty_kit = true
		_apply(true)
		_hero.restore_loadout_view(loadout_view)
		_world._save_game()
	_world.toast(result.message)
