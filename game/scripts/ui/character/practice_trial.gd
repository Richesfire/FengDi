extends Control
const Sounds := preload("res://action/scripts/sound_events.gd")
const Keys := preload("res://scripts/input/bindings.gd")
## 演武校场。每轮一套临时行囊、角色与独立物理世界，不接触战役或存读档。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Gear := preload("res://scripts/world/world_gear.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
const Drops := preload("res://scripts/items/ground_props.gd")
const Outfit := preload("res://scripts/world/world_outfit.gd")
const Fighter := preload("res://scripts/army/field_fighter.gd")
const Yard := preload("res://action/scenes/drill_yard.tscn")
const Volley := preload("res://scripts/army/field_volley.gd")
const MODES := ["定靶", "对练", "迎骑", "对射"]
const DIR := {"up":"上", "thrust":"下", "down":"下", "left":"左", "right":"右"}
const MOVES := {"kick":"踢击", "bash":"盾击", "brace":"架矛", "couch":"骑枪冲刺"}
const PHASE := {"fetch":"取箭", "ready":"准备", "hold":"瞄准", "release":"出手", "recover":"收势", "cancel":"撤招"}
signal closed
var item := ""
var with_shield := false
var shield_id := ""
var arrows_id := ""
var quiver := "rear"
var mode := 0
var gear: Gear
var _drops: Drops
var _pieces := {}
var _nearby := 0
var hero: CharacterBody3D
var opponent: Fighter
var _volley := Volley.new()
var _viewport: SubViewport
var _stage: Node3D
var _kit: Fighter.Motion
var _picture: TextureRect
var _overlay: Control
var _reticle := preload("res://scripts/ui/common/ranged_reticle.gd").new()
var _notice := ""
var _notice_time := 0.0
var _prior_mouse := Input.MOUSE_MODE_VISIBLE
var _suspended := false
var _interact_target := ""
var _restarting := false
var _previously_mounted := false
var _refresh := 0.0


func _ready() -> void:
	name = "PracticeTrial"
	Ink.fill(self)
	mouse_filter = MOUSE_FILTER_STOP
	_prior_mouse = Input.mouse_mode
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.msaa_3d = get_viewport().msaa_3d
	_viewport.scaling_3d_mode = get_viewport().scaling_3d_mode
	_viewport.scaling_3d_scale = get_viewport().scaling_3d_scale
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	_picture = TextureRect.new()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.mouse_filter = MOUSE_FILTER_IGNORE
	_picture.texture = _viewport.get_texture()
	add_child(_picture)
	Ink.fill(_picture)
	add_child(_reticle)
	_overlay = Control.new()
	_overlay.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_overlay)
	Ink.fill(_overlay)
	_overlay.draw.connect(_hud)
	resized.connect(_resize)
	_resize()
	_round()


func _resize() -> void:
	_viewport.size = Vector2i(size.round().max(Vector2(2, 2)))
	_overlay.queue_redraw()


func _round() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_volley.clear()
	if is_instance_valid(_stage):
		_stage.free()
	_restarting = false
	_previously_mounted = false
	_notice_time = 0.0
	_stage = Yard.instantiate()
	hero = _stage.get_node("Player")
	hero.enable_world_defeat = true
	hero.world_handles_interact = true
	_interact_target = ""
	_daylight()
	_viewport.add_child(_stage)
	hero.get_node("PlayerHUD").hide()
	hero.enable_loadout()
	# 与主世界共用玩家相机和操作偏好，入场与换武器均保留玩家的默认视线。
	var prefs := get_tree().get_first_node_in_group(&"player_view_settings")
	if prefs:
		prefs.apply_player_view(hero)
		preload("res://scripts/world/world_sky.gd").apply_exposure(hero.camera_3d, prefs.auto_exposure, OS.get_cmdline_user_args())
	var ranged := Profile.kind(item) in Fighter.Shot.TYPES
	_kit = hero.loadout
	gear = Gear.new()
	if not gear.setup(null):
		close.call_deferred()
		return
	_equip()
	_pieces.clear()
	_nearby = 0
	_drops = Drops.new()
	_stage.add_child(_drops)
	_drops.bind_actor(hero, _floor)
	hero.loadout_input.connect(_shortcut)
	hero.world_practice.connect(_practice)
	_kit.ranged.consume = _consume
	_kit.finished.connect(_finished)
	var sample := Profile.melee_choice([item, "w_sword_t1"])
	var stance := {"weapon":sample, "tier":2, "division":1, "shield":""}
	var distance := 12.0 if ranged else 1.75
	if mode == 1:
		stance.tier = 3
		distance = maxf(distance, 4.2)
		if with_shield or ranged:
			stance.shield = Profile.first("shield", shield_id)
			if ranged:
				stance.weapon = Profile.pair_with(stance.shield, sample)
	elif mode == 2:
		stance = {"weapon":Profile.melee_choice(["w_spear_t3","w_spear_t1"],true), "division":3, "tier":3, "shield":""}
		distance = 23.0
	elif mode == 3:
		# 选弓、弩或投掷时让陪练用同款。选近战可直接试盾防和冲向射手。
		var missile := item if ranged else Profile.first("bow")
		if missile.is_empty():
			missile = Profile.first("crossbow")
		if missile.is_empty():
			missile = Profile.first("throw")
		stance = {"weapon":Profile.melee_choice(["w_sword_t1"]), "ranged":missile, "division":2, "tier":3, "shield":""}
		distance = 12.0
	opponent = Fighter.new()
	_stage.add_child(opponent)
	stance["name"] = ["校场陪练","对练剑士","持矛骑手","校场射手"][mode]
	opponent.setup("yard", "partner", 0, stance, true)
	opponent.in_battle = true
	opponent.released.connect(_volley.fire)
	opponent.guard_contact.connect(_notify.bind("对手挡下了这一击"))
	opponent.global_position = Vector3(0, 0, hero.position.z - distance)
	opponent.face(Vector2.DOWN, 1.0)
	hero.focus_hud.bottom_pad = 56.0
	if _suspended:
		_stage.process_mode = Node.PROCESS_MODE_DISABLED
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_overlay.queue_redraw()


func _daylight() -> void:
	var sun := _stage.get_node("DirectionalLight3D") as DirectionalLight3D
	sun.rotation_degrees = Vector3(-37,-48,0)
	sun.light_color = Color("ffe2b9")
	sun.light_energy = 1.55
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 85.0
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("6493b5")
	sky.sky_horizon_color = Color("f4dfbf")
	sky.ground_horizon_color = Color("dec6a4")
	sky.sky_curve = 0.22
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e1e6ee")
	env.ambient_light_energy = 0.75
	env.fog_enabled = true
	env.fog_density = 0.004
	env.fog_light_color = Color("e7d8c1")
	env.fog_sky_affect = 0.0
	_stage.get_node("WorldEnvironment").environment = env


func _equip() -> void:
	# 选中样品优先。备用剑用来试收拔与切盾，弓弩实配一袋箭。
	var backup := Profile.first("back" if Profile.style(item) == "side" else "side")
	var shield := Profile.first("shield", shield_id)
	var items := [backup, item, shield]
	if Profile.kind(item) in ["bow", "crossbow"]:
		items.append(Profile.first("arrows", arrows_id))
	elif Profile.kind(item) == "throw":
		items.append(item)
	for id: String in items:
		if id != "" and (not gear.worn(id) or Profile.kind(id)=="throw") and gear.add(id):
			# 试招只看兵器手感，不让临时角色或备用武器的力量不足拖慢移速。
			gear.hero.strength = maxi(gear.hero.strength, int(gear.table.get_item(id).strength))
			gear.put_on(id)
	if item.is_empty():
		gear.draw("empty")
	elif gear.shield_ready() and not with_shield:
		gear.select_extra(shield)
	gear.quiver = quiver
	Outfit.apply(hero.get_node("CharacterRig/character"), Outfit.uniform(4))
	_apply(false)


func _apply(animate: bool) -> void:
	hero.apply_equipment(gear.incoming(), gear.outgoing(), gear.movement())
	_kit.equip(gear.rack(), gear.primary() if gear.drawn != "empty" else "",
			gear.shield_id() if gear.shield_ready() else "", gear.arrow_id(), gear.quiver, animate, gear.throw_bags())


func _consume(id: String, arrows: String) -> Dictionary:
	if not gear.consume_ranged(id, arrows):
		return {}
	return gear.shot_receipt()


func _finished(action: String) -> void:
	if action == "spent":
		hero.apply_equipment(gear.incoming(), gear.outgoing(), gear.movement())
		if gear.drawn == "empty" or gear.drawn in ["bow","crossbow"] and not gear.has_arrows():
			_notify("已用尽　Home 补给重练")


func _shortcut(action: String) -> void:
	if not hero.kit_ready(action in ["stow","next","shield"]) or hero.lmb_held:
		return
	var changed := false
	match action:
		"drop_hand":
			_drop_hand()
			return
		"stow", "next":
			var next := gear.next_main(hero.riding) if action == "next" else (gear.primary() if gear.drawn == "empty" else "empty")
			if hero.riding and (next == "" or (next != "empty" and not Profile.mounted(next))):
				_notify("请下马后再用这件兵器")
				return
			changed = gear.draw(next)
		"shield":
			changed = gear.switch_shield()
		"quiver":
			if gear.has_arrows():
				quiver = "rear" if gear.quiver == "waist" else "waist"
				gear.quiver = quiver
				changed = true
		"ranged":
			if not _kit.start_ranged():
				_notify("未配箭　Home 补给重练")
	if changed:
		_apply(true)


func _drop_hand() -> void:
	var id := _kit.current_id if _kit.current_id != "" else _kit.current_off
	if id.is_empty() or not gear.worn(id):
		return
	var point := _drops.landing()
	if not point.is_finite():
		_notify("脚边没有合适的落点")
		return
	var slot := gear.equipped_slot(id)
	var key := Gear.SLOTS.find(slot) + 1
	var piece := gear.take_piece(id, true)
	if piece.is_empty():
		return
	piece.slot = slot
	_pieces[key] = piece
	_drops.display(key, id, Vector2(point.x, point.z),piece.left)
	Sounds.at(hero, "gear", 4.0)
	_apply(false)
	_notify("已放下" + Profile.title(id))


## 试招没有行囊页。F 捡回时归还原携行格，Home 或换场时整个临时场景一同释放。
func _pickup() -> bool:
	var key := _drops.nearest(_pieces)
	if key == 0:
		return false
	var piece: Dictionary = _pieces[key]
	if not gear.add(piece.id, piece.left):
		return true
	if not gear.put_on(piece.id, piece.slot):
		gear.take_loose(piece.id)
		return true
	if Profile.kind(piece.id) == "shield" and not gear.shield_ready():
		gear.select_extra(piece.id)
	Sounds.at(hero, "gear", 2.0)
	_drops.models[key].queue_free()
	_drops.models.erase(key)
	_pieces.erase(key)
	_nearby = 0
	_apply(true)
	_notify("已捡回" + Profile.title(piece.id))
	return true


func _practice(skill: String) -> void:
	if skill == "盾防":
		_notify("格挡成功")


func _notify(value: String) -> void:
	_notice = value
	_notice_time = 1.35
	_overlay.queue_redraw()


func _restart(next_mode: int) -> void:
	if _restarting:
		return
	mode = next_mode
	_restarting = true
	_stage.process_mode = Node.PROCESS_MODE_DISABLED
	_round.call_deferred()


func _physics_process(dt: float) -> void:
	if _restarting or _suspended or not is_instance_valid(opponent):
		return
	if not _pieces.is_empty():
		_nearby = _drops.nearest(_pieces)
	if _nearby and _pieces.has(_nearby):
		hero.world_interact_hint = "捡回"
		hero.world_subject = Profile.title(_pieces[_nearby].id)
		hero.world_prop = _drops.models.get(_nearby)
	elif not hero.world_interact_hint.is_empty():
		hero.world_interact_hint = ""
		hero.world_prop = null
	if hero.riding != _previously_mounted:
		_previously_mounted = hero.riding
		if hero.riding and gear.drawn != "empty" and not Profile.mounted(gear.primary()):
			gear.draw("empty")
			_apply(false)
			_notify("已收起限步战兵器")
	_volley.step(dt)
	if hero.is_defeated() or opponent.is_dead():
		return
	var dest := Vector2(hero.global_position.x,hero.global_position.z)
	if mode == 0:
		opponent.face(dest - opponent.point(), dt)
		opponent.step(dt, opponent.point(), null, false, false, _floor)
	else:
		opponent.step(dt, dest, hero, mode == 3, true, _floor)


static func _floor(_x: float, _z: float) -> float:
	return 0.0


func _interaction() -> String:
	var drop := _drops.nearest(_pieces) if not _pieces.is_empty() else 0
	if drop > 0:
		return "item/" + str(drop)
	if hero.riding:
		return "dismount" if hero._can_dismount() else ""
	var target: Dictionary = hero._find_mount_target()
	return "" if target.is_empty() else "mount/" + str(target.horse.get_instance_id())


func _input(event: InputEvent) -> void:
	if is_queued_for_deletion() or not is_visible_in_tree():
		return
	get_viewport().set_input_as_handled()
	if event.is_action_pressed("ui_cancel"):
		close()
		return
	if _suspended:
		if event is InputEventMouseButton and event.pressed:
			_resume_trial()
		return
	if _restarting:
		return
	if event is InputEventKey and Keys.code(event) == KEY_F:
		# 与实战相同，松开时确认仍对着按键时的目标，避免连按和交互穿透。
		if not event.echo:
			if event.pressed:
				_interact_target = _interaction()
			else:
				var target := _interact_target
				_interact_target = ""
				if target != "" and target == _interaction():
					if target.begins_with("item/"):
						_pickup()
					else:
						hero.interact_mount()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_HOME:
			_restart(mode)
			return
		if Keys.code(event) == KEY_T:
			_restart((mode + 1) % MODES.size())
			return
	_viewport.push_input(event, true)


func _notification(what: int) -> void:
	if not is_inside_tree() or is_queued_for_deletion() or not is_instance_valid(hero):
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_interact_target = ""
		_suspended = true
		hero.release_world_controls()
		_stage.process_mode = Node.PROCESS_MODE_DISABLED
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN and _suspended:
		_resume_trial()


func _resume_trial() -> void:
	if not is_visible_in_tree() or is_queued_for_deletion() or not is_instance_valid(_stage):
		return
	_suspended = false
	if not _restarting:
		_stage.process_mode = Node.PROCESS_MODE_INHERIT
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func close() -> void:
	if is_queued_for_deletion():
		return
	_restarting = true
	hide()
	set_process_input(false)
	if is_instance_valid(_stage):
		_stage.process_mode = Node.PROCESS_MODE_DISABLED
	Input.mouse_mode = _prior_mouse
	closed.emit()
	queue_free()


func _exit_tree() -> void:
	Input.mouse_mode = _prior_mouse

func _process(dt: float) -> void:
	if not _restarting and is_instance_valid(hero) and not _suspended and not hero.is_holding_cam \
			and not hero.is_defeated() and _kit and _kit.held in Fighter.Shot.TYPES and not _kit.ranged.committed:
		_reticle.show_aim(_kit.ranged.phase, _kit.ranged.progress())
	else:
		_reticle.hide()
	_notice_time = maxf(0.0, _notice_time - dt)
	_refresh -= dt
	if _refresh <= 0.0:
		_refresh = 1.0 / 30.0
		_overlay.queue_redraw()


func _text(value: String, pos: Vector2, px: int, color: Color, align := 0.0, face := "body") -> void:
	var font := Ink.font(face)
	var length := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var start := (pos - Vector2(length * align, 0)).round()
	_overlay.draw_string_outline(font, start, value, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 4, Color("100f0cb0"))
	_overlay.draw_string(font, start, value, HORIZONTAL_ALIGNMENT_LEFT, -1, px, color)


func _health_bar(pos: Vector2, width: float, amount: float, color: Color, k: float) -> void:
	var length := clampf(amount, 0.0, 1.0) * width
	_overlay.draw_line(pos, pos + Vector2(width,0), Color("130f0ace"), 7*k)
	_overlay.draw_line(pos, pos + Vector2(length,0), color, 3*k)
	Ink.diamond(_overlay,pos,4*k,Ink.GOLD)
	Ink.diamond(_overlay,pos + Vector2(width,0),4*k,Ink.GOLD)


func _status() -> String:
	if hero.is_defeated():
		return "落败　·　Home 再试"
	if opponent.is_dead():
		return "击倒　·　Home 再试"
	if hero.technique.busy():
		return MOVES.get(hero.technique.kind,"")
	if _kit.ranged.phase == "reload":
		return "装填　%d%%" % roundi(100 * _kit.ranged.progress())
	if _kit.ranged.phase != "":
		return PHASE.get(_kit.ranged.phase,"")
	if _kit.held == "crossbow" and _kit.ranged.loaded == _kit.current_id:
		return "已上弦"
	if hero.is_blocking:
		return "格挡" if _kit.unarmed() else str(DIR.get(hero.block_dir,"")) + "挡"
	if hero.is_charging or hero.is_attacking:
		var direction: String = DIR.get(hero.current_attack,"")
		var verb := "拳" if _kit.unarmed() else ("刺" if _kit.thrust_only() or direction == "下" else "劈")
		return direction + verb + ("　蓄势" if hero.is_charging else "")
	if hero.riding and is_instance_valid(hero.mount_horse):
		var horse = hero.mount_horse
		return "%s　%.1f 米/秒" % [horse.gait_label(), absf(horse.speed)]
	return ""


func _hud() -> void:
	if _restarting or not is_instance_valid(hero) or not is_instance_valid(opponent):
		return
	var k := clampf(minf(size.x / 1280.0, size.y / 720.0),0.6,2.4)
	var center := size * 0.5
	var pad := 40.0 * k
	var title := Profile.title(_kit.current_id) if _kit.current_id != "" else "空手"
	if _kit.shield:
		title += " · " + Profile.title(_kit.current_off)
	if _kit.held in ["bow","crossbow"]:
		title += "　%d 矢" % gear.ready_count()
	elif _kit.held == "throw" or gear.drawn == "throw" and _kit.busy():
		title = Profile.title(gear.primary()) + "　%d 支" % gear.ready_count()
	var big := maxi(16,roundi(24*k))
	var small := maxi(12,roundi(16*k))
	var mid := maxi(13,roundi(18*k))
	_text(title, Vector2(pad,46*k), big, Ink.PAPER,0,"script")
	_health_bar(Vector2(pad,65*k),210*k,hero.health / hero.max_health,Color("cf6141"),k)
	_text("%s　·　%.1f 米" % [MODES[mode],hero.global_position.distance_to(opponent.global_position)],
			Vector2(size.x-pad,46*k),big,Ink.PAPER,1,"script")
	_health_bar(Vector2(size.x-pad-210*k,65*k),210*k,opponent.health / opponent.maximum,Ink.GOLD,k)
	var subtitle := _status()
	if subtitle != "":
		_text(subtitle,Vector2(center.x,50*k),mid,Ink.GOLD,0.5)
	if _notice_time > 0.0:
		_text(_notice,Vector2(center.x,86*k),mid,Ink.PAPER,0.5)
	var hint := "左键蓄势，松开出招　　右键锁向格挡　　"+Keys.caption("kick")+" 踢击"
	if _kit.held == "crossbow":
		hint = "左键装填　　再次按住瞄准，松开发射　　右键取消"
	elif _kit.held in ["bow","throw"]:
		hint = "按住左键瞄准，松开出手　　右键取消" + ("　　"+Keys.caption("arrows")+" 切换腰侧和后腰" if _kit.held == "bow" else "")
	elif _kit.shield:
		hint += "　　举盾 + "+Keys.caption("kick")+" 盾击"
	elif Profile.spec(_kit.current_id).get("brace",false):
		hint += "　　"+Keys.caption("technique")+" 架矛"
	if Profile.spec(_kit.current_id).get("couch",false):
		hint += "　　骑马加速 + "+Keys.caption("technique")+" 压枪"
	if size.x < 960 and hint.length() > 39:
		hint = hint.replace("左键蓄势，松开出招　　右键锁向格挡","左攻　右防")
	var second := Keys.caption("wait")+" 切换对手　　Home 重练　　Esc 返回演武"
	if hero.riding:
		var forward := Keys.caption("move_forward")
		var back := Keys.caption("move_back")
		second = "点按 %s / %s 换档，松键巡航　　双击 %s 催马　　双击 %s 勒停" % [forward,back,forward,back]
		if size.x >= 820:
			second += "　　%s / %s 转向　　慢步低头 %s 下马　　Esc 返回" % [Keys.caption("move_left"),Keys.caption("move_right"),Keys.caption("interact")]
	elif size.x >= 820:
		second = "滚轮 换兵器 / 盾　　%s 收拔　　%s 放下　　%s 拾取 / 上下马　　" % [Keys.caption("stow"),Keys.caption("drop"),Keys.caption("interact")] + second
	_text(hint,Vector2(center.x,size.y-52*k),small,Ink.PAPER,0.5)
	_text(second,Vector2(center.x,size.y-23*k),small,Ink.GOLD,0.5)
	if _suspended:
		_overlay.draw_rect(Rect2(Vector2.ZERO,size),Color("070c0c9a"))
		_text("单击继续试招",center,big,Ink.PAPER,0.5,"script")
