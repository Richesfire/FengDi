extends Control
## 演武校场。每轮一套临时行囊、角色与独立物理世界，不接触战役或存读档。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
const Gear := preload("res://scripts/world/world_gear.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
const Outfit := preload("res://scripts/world/world_outfit.gd")
const Fighter := preload("res://scripts/army/field_fighter.gd")
const Yard := preload("res://action/scenes/drill_yard.tscn")
const MODES := ["定靶", "对练", "迎骑"]
const DIR := {"up":"上", "thrust":"下", "down":"下", "left":"左", "right":"右"}
const MOVES := {"kick":"踢击", "bash":"盾击", "brace":"架矛", "couch":"骑枪冲刺"}
const PHASE := {"fetch":"取箭", "ready":"准备", "hold":"瞄准", "release":"出手", "recover":"收势", "cancel":"撤招"}
signal closed
var item := ""
var with_shield := false
var mode := 0
var gear: Gear
var hero: CharacterBody3D
var opponent: Fighter
var _viewport: SubViewport
var _stage: Node3D
var _kit: Fighter.Motion
var _picture: TextureRect
var _overlay: Control
var _notice := ""
var _notice_time := 0.0
var _old_hp := 0.0
var _prior_mouse := Input.MOUSE_MODE_VISIBLE
var _suspended := false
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
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	_picture = TextureRect.new()
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.mouse_filter = MOUSE_FILTER_IGNORE
	_picture.texture = _viewport.get_texture()
	add_child(_picture)
	Ink.fill(_picture)
	_overlay = Control.new()
	_overlay.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_overlay)
	Ink.fill(_overlay)
	_overlay.draw.connect(_hud)
	resized.connect(_resize)
	_resize()
	_round()


func _resize() -> void:
	var factor := minf(1.0, 2160.0 / maxf(1.0, size.x))
	_viewport.size = Vector2i((size * factor).round().max(Vector2(2, 2)))
	_overlay.queue_redraw()


func _round() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if is_instance_valid(_stage):
		_stage.free()
	_restarting = false
	_previously_mounted = false
	_notice_time = 0.0
	_stage = Yard.instantiate()
	hero = _stage.get_node("Player")
	hero.enable_world_defeat = true
	var mount: CollisionShape3D = _stage.get_node("Horse/MountArea/CollisionShape3D")
	mount.shape = BoxShape3D.new()
	mount.shape.size = Vector3(4.0, 2.5, 4.0)
	mount.transform = Transform3D.IDENTITY
	_daylight()
	_viewport.add_child(_stage)
	hero.get_node("PlayerHUD").hide()
	hero.enable_loadout()
	# 从右肩观察，给手上兵器和背负箭袋让出视线。初始远射机位对准十二米处胸口。
	var ranged := Profile.kind(item) in Fighter.Shot.TYPES
	hero.cam_pitch = -0.093 if ranged else -0.23
	hero.cam_yaw = 0.055 if ranged else 0.0
	hero.camera_pivot.rotation = Vector3(hero.cam_pitch,hero.cam_yaw,0.0)
	_kit = hero.loadout
	gear = Gear.new()
	if not gear.setup(null):
		close.call_deferred()
		return
	_equip()
	hero.loadout_input.connect(_shortcut)
	_kit.ranged.consume = _consume
	_kit.finished.connect(_finished)
	var sample := Profile.melee_choice([item, "w_sword_t1"])
	var stance := {"weapon":sample, "tier":2, "division":1, "shield":""}
	var distance := 12.0 if ranged else 1.75
	if mode == 1:
		stance.tier = 3
		distance = maxf(distance, 4.2)
		if with_shield:
			stance.shield = _first("shield")
	elif mode == 2:
		stance = {"weapon":Profile.melee_choice(["w_spear_t3","w_spear_t1"],true), "division":3, "tier":3, "shield":""}
		distance = 23.0
	opponent = Fighter.new()
	_stage.add_child(opponent)
	opponent.setup("yard", "partner", 0, stance, true)
	opponent.in_battle = true
	opponent.global_position = Vector3(0, 0, hero.position.z - distance)
	opponent.face(Vector2.DOWN, 1.0)
	_old_hp = opponent.health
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


static func _first(style: String) -> String:
	var list := Profile.using_style(style)
	return "" if list.is_empty() else list[0]


func _equip() -> void:
	# 选中样品优先。备用剑用来试收拔与切盾，弓弩实配一袋箭。
	var backup := _first("back" if Profile.style(item) == "side" else "side")
	var shield := _first("shield")
	var items := [backup, item, shield]
	if Profile.kind(item) in ["bow", "crossbow"]:
		items.append(_first("arrows"))
	for id: String in items:
		if id != "" and not gear.worn(id) and gear.add(id):
			gear.put_on(id)
	if item.is_empty():
		gear.draw("empty")
	elif gear.shield_ready() and not with_shield:
		gear.select_extra(shield)
	gear.quiver = "back"
	Outfit.apply(hero.get_node("CharacterRig/character"), {"身":"qin_body_t2", "腿":"qin_boot_t2"})
	_apply(false)


func _apply(animate: bool) -> void:
	hero.apply_equipment(gear.incoming(), gear.outgoing(), gear.movement())
	_kit.equip(gear.rack(), gear.primary() if gear.drawn != "empty" else "",
			gear.shield_id() if gear.shield_ready() else "", gear.arrow_id(), gear.quiver, animate)


func _consume(id: String, arrows: String) -> Dictionary:
	if not gear.consume_ranged(id, arrows):
		return {}
	return {"rack":gear.rack(), "arrows":gear.arrow_id()}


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
				gear.quiver = "back" if gear.quiver == "waist" else "waist"
				changed = true
		"ranged":
			if not _kit.start_ranged():
				_notify("未配箭　Home 补给重练")
	if changed:
		_apply(true)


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
	if hero.riding != _previously_mounted:
		_previously_mounted = hero.riding
		if hero.riding and gear.drawn != "empty" and not Profile.mounted(gear.primary()):
			gear.draw("empty")
			_apply(false)
			_notify("已收起限步战兵器")
	if _old_hp > opponent.health:
		_notify("命中　−%d" % roundi(_old_hp - opponent.health))
		_old_hp = opponent.health
	if hero.is_defeated() or opponent.is_dead():
		return
	var dest := Vector2(hero.global_position.x,hero.global_position.z)
	if mode == 0:
		opponent.face(dest - opponent.point(), dt)
		opponent.step(dt, opponent.point(), null, false, false, _floor)
	else:
		opponent.step(dt, dest, hero, false, true, _floor)


static func _floor(_x: float, _z: float) -> float:
	return 0.0


func _input(event: InputEvent) -> void:
	if is_queued_for_deletion() or not is_visible_in_tree():
		return
	get_viewport().set_input_as_handled()
	if event.is_action_pressed("ui_cancel"):
		close()
		return
	if _suspended:
		if event is InputEventMouseButton and event.pressed:
			_suspended = false
			_stage.process_mode = Node.PROCESS_MODE_INHERIT
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return
	if _restarting:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_HOME:
			_restart(mode)
			return
		if event.keycode == KEY_T:
			_restart((mode + 1) % MODES.size())
			return
	_viewport.push_input(event, true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_inside_tree() and is_instance_valid(hero):
		_suspended = true
		hero.release_world_controls()
		_stage.process_mode = Node.PROCESS_MODE_DISABLED
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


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
		title += "　%d 矢" % (gear.arrow_count(gear.arrow_id()) if gear.has_arrows() else 0)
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
	if _kit.held in Fighter.Shot.TYPES and not hero.is_defeated():
		_overlay.draw_circle(center, 2.7*k,Color("100f0cb0"))
		_overlay.draw_circle(center, 1.6*k,Ink.PAPER)
		var gap := 5.5*k if _kit.ranged.phase == "hold" else 11.0*k
		for side in [Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN]:
			_overlay.draw_line(center+side*gap,center+side*(gap+5.0*k),Ink.PAPER,maxf(1,k),true)
	var hint := "左键蓄势，松开出招　　右键格挡 / 变招　　E 踢击"
	if _kit.held == "crossbow":
		hint = "左键装填　　再次按住瞄准，松开发射　　右键取消"
	elif _kit.held in ["bow","throw"]:
		hint = "按住左键瞄准，松开出手　　右键取消" + ("　　R 切换取箭位置" if _kit.held == "bow" else "")
	elif _kit.shield:
		hint += "　　举盾 + E 盾击"
	elif Profile.spec(_kit.current_id).get("brace",false):
		hint += "　　V 架矛"
	if Profile.spec(_kit.current_id).get("couch",false):
		hint += "　　骑马加速 + V 压枪"
	if size.x < 960 and hint.length() > 39:
		hint = hint.replace("左键蓄势，松开出招　　右键格挡 / 变招","左攻　右防")
	var second := "T 换对手　　Home 重练　　Esc 返回演武"
	if size.x >= 820:
		second = "滚轮 换兵器 / 盾　　X 收拔　　F 上下马　　" + second
	_text(hint,Vector2(center.x,size.y-52*k),small,Ink.PAPER,0.5)
	_text(second,Vector2(center.x,size.y-23*k),small,Ink.GOLD,0.5)
	if _suspended:
		_overlay.draw_rect(Rect2(Vector2.ZERO,size),Color("070c0c9a"))
		_text("单击继续试招",center,big,Ink.PAPER,0.5,"script")
