extends RefCounted
## 在主场景原来的 _input 阶段按顺序分发，防止 UI 与角色重复消费同一按键。
## world 为当前主场景。独立动作场保留自己的输入处理。


static func route(world, e: InputEvent) -> void:
	if world.settings_menu != null and world.settings_menu.visible:
		return
	if world.sheet_open and world.sheet_panel.editing_name() and e is InputEventKey:
		if e.keycode == KEY_ESCAPE and e.pressed:
			world.sheet_panel._division_name.release_focus()
			world.get_viewport().set_input_as_handled()
		return
	if world._tab_since >= 0 and not world.tab_held:
		if e is InputEventKey and e.keycode == KEY_TAB:
			if not e.pressed:
				var elapsed: int = Time.get_ticks_msec() - world._tab_since
				world._tab_since = -1
				if elapsed < world.TAB_HOLD_MS and world._can_wheel() and not world.journey.town().is_empty():
					world.journey.open_town()
			world.get_viewport().set_input_as_handled()
			return
		if e is InputEventKey and e.pressed and not e.echo:
			world._tab_since = -1
			if e.keycode == KEY_ESCAPE:
				world.get_viewport().set_input_as_handled()
				return
		elif e is InputEventMouseButton and e.pressed:
			world._tab_since = -1
	if world.tab_held:
		world._wheel_input(e)
		world.get_viewport().set_input_as_handled()
		return
	if world.journey != null and world.journey.town_menu.expanded:
		return
	if world.state == world.St.GAME and e is InputEventKey and e.pressed and not e.echo:
		if not world.map_open and not world._soul and not world.tab_held and world.boot_layer == null and not world._traveling \
				and not world.wait_menu.visible and not world.pause_menu.visible and not world.settings_menu.visible and not world.player.is_defeated():
			if world.commands != null and not world.sheet_open and not world.journey.book.visible and not world.recruit_dialog.visible and world.commands.handle(e.keycode):
				world.get_viewport().set_input_as_handled()
				return
			if e.keycode == KEY_TAB and world._can_wheel():
				world._short_interact = false
				world._tab_since = Time.get_ticks_msec()
				world.get_viewport().set_input_as_handled()
				return
			if e.keycode in [KEY_I, KEY_J, KEY_C, KEY_B] and world.journey != null:
				world.journey.show_page({KEY_I:"bag", KEY_J:"post", KEY_C:"study", KEY_B:"army"}[e.keycode])
				world.get_viewport().set_input_as_handled()
				return
			if e.keycode == KEY_M and not world.sheet_open:
				world._open_map()
				world.get_viewport().set_input_as_handled()
				return
		if world.map_open and e.keycode in [KEY_M, KEY_TAB]:
			world._close_map()
			world.get_viewport().set_input_as_handled()
			return
		if world.sheet_open and world.sheet_panel.cargo.visible:
			if e.keycode in [KEY_ESCAPE, KEY_P, KEY_F, KEY_TAB]:
				world._close_sheet()
			world.get_viewport().set_input_as_handled()
			return
		if world.sheet_open and (e.keycode in [KEY_ESCAPE, KEY_F, KEY_TAB] or (e.keycode == KEY_P and world.army_sheet.visible)):
			world._close_sheet()
			world.get_viewport().set_input_as_handled()
			return
		if e.keycode == KEY_P and not world.sheet_open and not world.map_open and not world._soul and not world.tab_held \
				and world.boot_layer == null and not world.wait_menu.visible and not world.pause_menu.visible and not world.settings_menu.visible:
			world._open_sheet("troops")
			world.get_viewport().set_input_as_handled()
			return
	if world.sheet_open:
		if e is InputEventKey and e.pressed and not e.echo:
			if e.keycode in [KEY_LEFT, KEY_RIGHT]:
				world.sheet_panel.cycle(-1 if e.keycode == KEY_LEFT else 1)
				world.get_viewport().set_input_as_handled()
			elif e.keycode == KEY_P:
				world.sheet_panel.select("troops")
				world.get_viewport().set_input_as_handled()
		return
	# T：原地等待（上古卷轴式）
	if world.state == world.St.GAME and e is InputEventKey:
		var tk := e as InputEventKey
		if tk.pressed and not tk.echo and tk.keycode == KEY_T \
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
		if k.keycode == KEY_F:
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
				world._short_interact = k.is_action("interact")
				return
			var tap: bool = world._short_interact
			world._short_interact = false
			if tap and world.player != null and world.player.is_processing_input() and not world._soul and not world.wait_menu.visible:
				var ticket: Dictionary = world.recruit_street.candidate() if world.journey != null and world.recruit_street != null else {}
				if not ticket.is_empty():
					if not world.player.lmb_held and not world.player.is_holding_cam and world.player.kit_ready() and not world._traveling:
						world._begin_recruit(ticket)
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
					elif not world._traveling:
						world.player.call("interact_mount")
			return
		elif k.keycode == KEY_BACKSPACE and k.pressed and not k.echo:
			# 退格：进/出灵魂观察
			if world._soul:
				world._exit_soul()
			elif world.player != null:
				world._enter_soul()
		elif k.keycode == KEY_ESCAPE and k.pressed:
			# 鼠标捕获的开关由 IAS 的 player.gd 负责（它自己处理 ESC）；
			# 这里只关界面/地图，避免两边各切一次导致"鼠标像坏了一样"
			if world.map_open:
				world._close_map()

	if world.map_open:
		world.atlas.handle_input(e)
