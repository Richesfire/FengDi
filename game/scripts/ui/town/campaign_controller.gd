extends Node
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
var _town_hidden: Array[CanvasLayer] = []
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
var _wear_count := 0
var _last_hit := 0.0
var _warned := false
var _prior_days := 0
var _pending_page := ""
var _reticle := Label.new()
var _was_riding := false


func setup(world: Node, game: Campaign, hero: CharacterBody3D, street: Street) -> void:
	_world = world
	_game = game
	_hero = hero
	_street = street
	_world.ui_layer.add_child(town_menu)
	town_menu.chosen.connect(_town_choice)
	town_menu.dismissed.connect(close_town)
	add_child(book)
	book.dismissed.connect(close)
	book.command.connect(_command)
	book.journey.connect(_journey)
	book.roster_requested.connect(_roster)
	_game.recovery_due.connect(_heal)
	_hero.enable_loadout()
	_kit = _hero.get("loadout")
	_hero.world_hit.connect(_hit)
	_hero.world_practice.connect(_game.practice)
	_hero.loadout_input.connect(_shortcut)
	_kit.finished.connect(_readied)
	_kit.ranged.consume = _consume_shot
	_world.ui_layer.add_child(_reticle)
	_reticle.name = "RangedReticle"
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reticle.add_theme_font_size_override("font_size", 17)
	_reticle.add_theme_color_override("font_color", Color("ffedbd"))
	_reticle.add_theme_color_override("font_outline_color", Color("21180feb"))
	_reticle.add_theme_constant_override("outline_size", 4)
	_reticle.set_anchors_preset(Control.PRESET_CENTER)
	_reticle.offset_left = -66
	_reticle.offset_top = -12
	_reticle.offset_right = 66
	_reticle.offset_bottom = 58
	_reticle.hide()
	_apply(false, true)
	_prior_days = _game._day_count


func _apply(animate: bool, costume := false) -> void:
	var gear := _game.gear
	if _hero.riding and gear.drawn != "empty" and not Gear.Profile.mounted(gear.primary()):
		gear.draw("empty")
	_hero.apply_equipment(gear.incoming(), gear.outgoing(), gear.movement())
	if costume:
		Outfit.apply(_hero.get_node("CharacterRig/character"), gear.bag.equipped_by("player"))
	if not animate or _dirty_kit:
		_kit.equip(gear.rack(), gear.primary() if gear.drawn != "empty" else "", gear.shield_id() if gear.shield_ready() else "",
				gear.arrow_id(), gear.quiver, animate)
		_dirty_kit = false


func apply_origin() -> void:
	_apply(false, true)


func town() -> Dictionary:
	if not is_instance_valid(_street) or not _street.inside():
		return {}
	return _game.region.place(_street.place.get("id", ""))


func _town_tick() -> void:
	var allowed: bool = not (_world._soul or _world.sheet_open or _world.map_open or _world.tab_held
			or _world._traveling or _world.boot_layer != null or _world.wait_menu.visible
			or _world.recruit_dialog.visible or _hero.is_defeated() or book.visible)
	var id: String = _street.place.get("id", "") if _street.inside() else ""
	var due: bool = id != "" and _game.job.get("to", "") == id
	if town_menu.place_id != id or town_menu.delivery != due:
		town_menu.mark(_game.region.place(id), due, roundi(2.0 * float(_street.place.get("half",0.0))) if id != "" else 0)
	if town_menu.expanded:
		if not allowed or _game.active_battle or _hero.is_hit_stunned():
			close_town()
		else:
			town_menu.set_guide(_street.recruit_hint())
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
	for layer in [_hero.get_node_or_null("PlayerHUD"), _world.get_node_or_null("UI")]:
		if layer is CanvasLayer and layer.visible:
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
	var same: bool = town_menu.place_id == town().get("id", "")
	close_town()
	if same:
		show_page(which)


func _heal(amount: float) -> void:
	if amount <= 0.0 or _hero.is_defeated() or _hero.health <= 0:
		return
	_hero.health = minf(_hero.max_health, _hero.health + amount)
	_hero.call("_update_health_bar")


func _hit(amount: float) -> void:
	if amount <= 0.0:
		return
	_game.practice("铁骨")
	_last_hit = 0.0
	_wear_count += 1
	if _wear_count <= 3:
		_game.gear.damage_worn(1)
		_hero.apply_equipment(_game.gear.incoming(), _game.gear.outgoing(), _game.gear.movement())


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
	if _wear_count > 0:
		_last_hit += delta
		if _last_hit > 12.0 and not _game.active_battle:
			_wear_count = 0
	if _prior_days != _game._day_count:
		_prior_days = _game._day_count
		if _game.morale < 40 and not _warned:
			_world.toast("士气低落，可在军务页犒赏或进城补充军粮")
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


func show_page(which: String) -> void:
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
	if book.trade != null:
		if action != "checkout":
			return
		var purchase := book.trade.order.complete(place.get("id",""))
		if purchase.ok:
			if _world.field_column != null:
				_world.field_column.tick(0.0,false,false)
			_world._save_game()
			close()
			_world.toast(purchase.message)
		else:
			book.trade.error(purchase.message)
		return
	var result: Dictionary
	if action == "drop":
		if book.section != "items" or _world.ground_items == null or arg not in ["loose", "worn"]:
			return
		result = _world.ground_items.release(id, arg == "worn")
	else:
		result = _game.execute(place.get("id", ""), action, id, arg, count)
	if result.ok:
		if action in ["cart","hero","food"] and _world.field_column != null:
			_world.field_column.tick(0.0,false,false)
		if action in ["wear","take_off"] or (action == "drop" and arg == "worn"):
			if _game.gear.slot(id) in ["武1","武2"]:
				_dirty_kit = true
			else:
				_refresh_costume = true
		if action in ["draw","shield","quiver","select_extra"]:
			_dirty_kit = true
		_hero.apply_equipment(_game.gear.incoming(), _game.gear.outgoing(), _game.gear.movement())
		_world._save_game()
	book.feedback(result)


func _journey(dest: String) -> void:
	if not book.visible or _game.job.get("to", "") != dest or _game.active_battle:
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
		_world.toast("抵达%s　按 Tab 选择驿站交信" % place.name)
		_world._save_game()


func _aim_display() -> void:
	_reticle.visible = _kit.ranged.phase in ["reload", "fetch", "ready", "hold", "release"] and not _kit.ranged.committed \
			and not _hero.world_ui_blocked and not _world._soul and not _world._traveling and not _hero.is_defeated()
	if not _reticle.visible:
		return
	var count := _game.gear.arrow_count(_game.gear.arrow_id()) if _kit.held in ["bow", "crossbow"] else 1
	var mark := "·" if _kit.ranged.phase in ["hold", "release"] else "﹝  ﹞"
	if _kit.ranged.phase == "reload":
		mark = "装填 %d%%" % roundi(_kit.ranged.progress() * 100.0)
	_reticle.text = "%s\n%d" % [mark, count]


func _consume_shot(main: String, arrows: String) -> Dictionary:
	var gear := _game.gear
	if _hero.world_ui_blocked or _hero.is_defeated() or _world._traveling or _world._soul or not gear.consume_ranged(main, arrows):
		return {}
	_game.revision += 1
	_world._save_game()
	return {"rack": gear.rack(), "arrows": gear.arrow_id()}


func _readied(kind: String) -> void:
	if kind == "loaded":
		_world.toast("弩已上弦　按住左键瞄准，松开发射")
		return
	if kind == "spent":
		var gear := _game.gear
		_hero.apply_equipment(gear.incoming(), gear.outgoing(), gear.movement())
		if gear.drawn in ["bow", "crossbow"] and not gear.has_arrows():
			_world.toast("箭已用尽，可在行囊中携带另一袋箭")
		return
	if kind == "arrow":
		_world.toast("已从%s取箭" % ("背后" if _game.gear.quiver == "back" else "腰间"))
	elif kind in ["side", "pole"]:
		var title: String = _game.gear.table.get_item(_kit.current_id).name
		if _kit.shield:
			title += "　·　" + str(_game.gear.table.get_item(_kit.current_off).name)
		_world.toast(title)


func _shortcut(kind: String) -> void:
	var switching := kind in ["next", "stow", "shield"]
	if _world.map_open or _world.sheet_open or _world._soul or _world.tab_held or town_menu.expanded or _world._traveling \
			or _world.boot_layer != null or not _hero.kit_ready(switching) or _hero.lmb_held:
		return
	var gear := _game.gear
	var result := {}
	match kind:
		"drop_hand":
			# 和行囊拖出共用落点、权属、余量、磨损及存档处理。空手绝不丢背上的东西。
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
				_world.toast("暂无主手，按 I 配置随身行装")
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
		_world._save_game()
	_world.toast(result.message)
