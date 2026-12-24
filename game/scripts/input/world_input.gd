extends RefCounted
const Keys := preload("res://scripts/input/bindings.gd")
## 在主场景原来的 _input 阶段按顺序分发，防止 UI 与角色重复消费同一按键。
## world 为当前主场景。独立动作场保留自己的输入处理。


static func route(world, e: InputEvent) -> void:
	if world.horse_wheel!=null and world.horse_wheel.visible:
		return
	if (world.journey!=null and world.journey.book.visible) or (world.recruit_dialog!=null and world.recruit_dialog.visible):
		world._short_interact = false
		return
	if world.settings_menu != null and world.settings_menu.visible:
		return
	if world.sheet_open and world.sheet_panel.cargo.motion.closing:
		world.get_viewport().set_input_as_handled()
		return
	if world.sheet_open and world.sheet_panel.editing_name() and e is InputEventKey:
		if Keys.code(e) == KEY_ESCAPE and e.pressed:
			world.sheet_panel._division_name.release_focus()
			world.get_viewport().set_input_as_handled()
		return
	if world.map_open and e is InputEventKey and world.atlas.toolbar.editing(e): return
	if (world.tab.pending or world.tab.active) and world.tab.handle(e, Time.get_ticks_msec()):
		world.get_viewport().set_input_as_handled()
		return
	if world.journey != null and world.journey.town_menu.expanded:
		return
	if world.state == world.St.GAME and e is InputEventKey and e.pressed and not e.echo:
		if not world.map_open and not world._soul and not world.tab_held and world.boot_layer == null and not world._traveling \
				and not world.wait_menu.visible and not world.pause_menu.visible and not world.settings_menu.visible and not world.player.is_defeated():
			if world.commands != null and not world.sheet_open and not world.journey.book.visible and not world.recruit_dialog.visible and world.commands.handle(Keys.code(e)):
				world.get_viewport().set_input_as_handled()
				return
			if Keys.code(e) == KEY_TAB and world._can_wheel():
				world._short_interact = false
				world.tab.press(Time.get_ticks_msec())
				world.get_viewport().set_input_as_handled()
				return
			if Keys.code(e) in [KEY_I, KEY_J, KEY_C, KEY_B, KEY_V] and world.journey != null:
				world.journey.show_page({KEY_I:"bag", KEY_J:"post", KEY_C:"study", KEY_B:"flag", KEY_V:"face"}[Keys.code(e)])
				world.get_viewport().set_input_as_handled()
				return
			if Keys.code(e) == KEY_M and not world.sheet_open:
				world._open_map()
				world.get_viewport().set_input_as_handled()
				return
		if world.map_open and Keys.code(e) in [KEY_M, KEY_TAB]:
			world._close_map()
			world.get_viewport().set_input_as_handled()
			return
		if world.sheet_open and world.sheet_panel.cargo.visible:
			if Keys.code(e) in [KEY_ESCAPE, KEY_P, KEY_F, KEY_TAB]:
				world.sheet_panel.request_back()
			world.get_viewport().set_input_as_handled()
			return
		if world.sheet_open and (Keys.code(e) in [KEY_ESCAPE, KEY_F, KEY_TAB] or (Keys.code(e) == KEY_P and world.army_sheet.visible)):
			world._close_sheet()
			world.get_viewport().set_input_as_handled()
			return
		if Keys.code(e) == KEY_P and not world.sheet_open and not world.map_open and not world._soul and not world.tab_held \
				and world.boot_layer == null and not world.wait_menu.visible and not world.pause_menu.visible and not world.settings_menu.visible:
			world._open_sheet("troops")
			world.get_viewport().set_input_as_handled()
			return
	if world.sheet_open:
		if e is InputEventKey and e.pressed and not e.echo:
			if Keys.code(e) in [KEY_LEFT, KEY_RIGHT]:
				world.sheet_panel.cycle(-1 if Keys.code(e) == KEY_LEFT else 1)
				world.get_viewport().set_input_as_handled()
			elif Keys.code(e) == KEY_P:
				world.sheet_panel.select("troops")
				world.get_viewport().set_input_as_handled()
		return
	# T：原地等待（上古卷轴式）
	if world.state == world.St.GAME and e is InputEventKey:
		var tk := e as InputEventKey
		if tk.pressed and not tk.echo and Keys.code(tk) == KEY_T \
				and not world.pause_menu.visible and not world.settings_menu.visible \
				and not world.wait_menu.visible and not world.sheet_open and not world.map_open and not world._soul:
			world._open_wait()
			world.get_viewport().set_input_as_handled()
			return

	# ESC：游戏内打开暂停菜单（暂停后由 pause_menu 自己处理 ESC 恢复）
	if world.state == world.St.GAME and e is InputEventKey:
		var pk := e as InputEventKey
		if pk.pressed and not pk.echo and pk.keycode == KEY_ESCAPE \
				and not world.pause_menu.visible and not world.settings_menu.visible \
				and not world.sheet_open and not world.map_open and not world._soul:
			world._open_pause()
			world.get_viewport().set_input_as_handled()
			return

	if world.state != world.St.GAME:
		return

	if world._soul and e is InputEventMouseMotion:
		world._soul_yaw -= e.relative.x * 0.002
		world._soul_pitch = clampf(world._soul_pitch - e.relative.y * 0.002, -1.4, 1.4)
		return

	# 左键：鼠标可见且没有界面/地图/灵魂观察时，收回捕获（否则转不了视角）
	if e is InputEventMouseButton and (e as InputEventMouseButton).pressed \
			and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
			and not world.sheet_open and not world.map_open and not world._soul \
			and (world.wait_menu == null or not world.wait_menu.visible) \
			and (world.pause_menu == null or not world.pause_menu.visible) \
			and (world.settings_menu == null or not world.settings_menu.visible) \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return

	if e is InputEventKey:
		var k := e as InputEventKey
		if Keys.code(k) == KEY_F:
			if k.echo:
				return
			if k.pressed:
				world._short_interact = false
				if world.wait_menu.visible or world._soul or world.boot_layer != null:
					return
				if world.map_open:
					world._close_map()
					return
				# F 只交互；松开时确认仍对准有效对象。
				world._short_interact = true
				world._interact_target = _target(world)
				if world._interact_target.begins_with("mount/") and world.horse_wheel!=null:
					world.horse_wheel.arm()
				return
			var tap: bool = world._short_interact
			world._short_interact = false
			if tap and world.player != null and world.player.is_processing_input() and not world._soul and not world.wait_menu.visible:
				if world._interact_target!=_target(world):
					return
				if world.campaign.active_battle:
					world.player.call("interact_mount")
					return
				var contact: Dictionary = world.recruit_street.focus() if world.recruit_street!=null and world.journey!=null else {}
				if not contact.is_empty():
					if not world.player.lmb_held and not world.player.is_holding_cam and world.player.kit_ready() and not world._traveling:
						if contact.has("ticket"):
							world._begin_recruit(contact.ticket)
						else:
							world.journey.talk_to(contact)
				else:
					var number: int = world.field_column.target() if world.field_column != null and not world._traveling else 0
					var piece: int = world.ground_items.target() if world.ground_items != null and not world._traveling else 0
					if number > 0:
						world._open_sheet("cargo",number)
					elif piece > 0:
						var pickup: Variant = world.ground_items.collect(piece)
						if pickup.ok:
							world._save_game()
							world._update_hud()
						world.toast(pickup.message)
					elif not world._traveling and (world.wilds == null or not world.wilds.interact()):
						world.player.call("interact_mount")
			return
		elif Keys.code(k) == KEY_BACKSPACE and k.pressed and not k.echo:
			# 退格：进/出灵魂观察
			if world._soul:
				world._exit_soul()
			elif world.player != null:
				world._enter_soul()
		elif Keys.code(k) == KEY_ESCAPE and k.pressed:
			# 鼠标捕获的开关由 IAS 的 player.gd 负责（它自己处理 ESC）；
			# 这里只关界面/地图，避免两边各切一次导致"鼠标像坏了一样"
			if world.map_open:
				world._close_map()

	if world.map_open:
		world.atlas.handle_input(e)


## 短按期间目标被挡、换人、物品消失，都只取消该次交互，不能落到背后另一目标。
static func _target(world) -> String:
	if world._traveling or world.player==null:
		return ""
	if not world.campaign.active_battle:
		if world.recruit_street!=null and world.journey!=null:
			var key: String = world.recruit_street.target_key(world.recruit_street.focus())
			if key!="":
				return key
		var cart: int = world.field_column.target() if world.field_column!=null else 0
		if cart>0:
			return "cart/"+str(cart)
		var piece: int = world.ground_items.target() if world.ground_items!=null else 0
		if piece>0:
			return "drop/"+str(piece)
	if world.player.riding:
		return "dismount" if world.player._can_dismount() else "riding"
	var target: Dictionary = world.player._find_mount_target()
	return "mount/"+str(target.horse.get_instance_id()) if not target.is_empty() else ""
