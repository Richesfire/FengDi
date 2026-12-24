extends SceneTree
## --script res://tests/world/recruit_scene_test.gd -- --start --fresh --choose-origin --at=108.71,34.33
## 用真实主场景和临时样本。固定街口为二阶兵，既验证累计费用也能验证余额不足。
const Rules := preload("res://scripts/settlements/recruitment.gd")
const Street := preload("res://scripts/settlements/recruit_street.gd")
const Dialog := preload("res://scripts/ui/town/recruit_dialog.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const Armies := preload("res://scripts/world/world_armies.gd")
var _world: Node
var _hero: CharacterBody3D
var _street: Street
var _dialog: Dialog
var _rules: Rules
var _errors := 0


class SampleWorld extends "res://scripts/core/main.gd":
	func _restore_recruitment(sv: Dictionary) -> bool:
		if not super(sv):
			return false
		for n in 200:
			recruitment._seed = n
			var row := recruitment._draw({"slots": [], "id": "xianyang", "small": false, "culture": "qin"}, 0, range(40))
			if row.unit.begins_with("qin_t2_"):
				return true
		return false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		_errors += 1
		print("[招募实测] FAIL ", message)


func _tap(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		if code==KEY_TAB:
			# 直接派发短按，实机截屏耗时不应把两帧拉长成轮盘长按。
			Input.flush_buffered_events()
		else:
			await process_frame
			await process_frame
	if code==KEY_TAB:
		await process_frame
		await process_frame


func _shot(title: String) -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--recruit-shots=") and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var path := arg.trim_prefix("--recruit-shots=").path_join("FengDi-" + title + ".png")
			_check(root.get_texture().get_image().save_png(path) == OK, "保存画面 " + title)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not (args.has("--start") and args.has("--fresh") and args.has("--choose-origin")):
		quit(2)
		return
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	_world = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	_world.set_script(SampleWorld)
	root.add_child(_world)
	current_scene = _world
	var deadline := Time.get_ticks_msec() + 100000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		_dialog = _world.get("recruit_dialog")
		if _dialog != null and _dialog.visible and _world.get("boot_layer") == null:
			break
	if _dialog == null or not _dialog.visible:
		print("[招募实测] FAIL 出身页未就绪")
		quit(1)
		return
	_rules = _world.get("recruitment")
	_street = _world.get("recruit_street")
	_hero = _world.get("player")
	var clock: Clock = _world.get("world_time")
	var army: Armies = _world.get("armies")
	_check(paused and _rules.origin == "" and _rules.economy.gold == 0, "开局选择出身前停表")
	var pivot: Node3D = _hero.get("camera_pivot")
	_check(pivot.global_position.distance_to(_hero.global_position) < 3.0, "选择出身时相机已就位")
	await _shot("Origin")
	await _tap(KEY_ESCAPE)
	_check(not paused and _rules.origin == "" and _rules.economy.gold == 0, "暂不选择")
	for i in 20:
		await physics_frame
	if _street.place.get("id") != "xianyang" or not _street.people.has(0):
		print("[招募实测] FAIL 城内候选 ", _street.place.get("id"), " ", _street.people.keys())
		quit(1)
		return
	var row: Dictionary = _street.people[0]
	var npc: Node3D = row.actor
	var ticket: Dictionary = row.ticket.duplicate()
	_check(ticket.tier == 2 and _rules.visit(_street.place).size() == 12, "咸阳十二人，近点为二阶样本")
	_check(_street.candidate().is_empty(), "远处不可交谈")
	var count_by_gate := {}
	for item: Dictionary in _rules.visit(_street.place):
		count_by_gate[item.ward] = int(count_by_gate.get(item.ward,0))+1
	_check(count_by_gate.size()==3 and count_by_gate.values().all(func(n):return n==4),"三处坊口各四人")
	npc.face_toward(Vector3(0,0,signf(npc.global_position.z-_street.place.center.z)))
	var idle_facing: Vector3 = npc.global_basis.z.normalized()
	var pos := npc.global_position + Vector3(0.,.05,-signf(npc.global_position.z-_street.place.center.z)*2.35)
	var aim := 0.0 if pos.z>npc.global_position.z else PI
	_hero.set("cam_yaw",aim)
	_hero.get("camera_pivot").rotation.y = aim
	_hero.global_position = pos
	_hero.velocity = Vector3.ZERO
	_hero.set("cam_pitch", -0.13)
	_hero.get("camera_pivot").rotation.x = -0.13
	for i in 24:
		await physics_frame
	_check(_street.candidate() == ticket and not row.label.visible and _hero.town_prompt.contains("交谈"), "人物在身边显示交谈提示")
	_check(npc.global_basis.z.normalized().dot(idle_facing)>.999,"靠近或准星选中都不转身")
	var street_view := root.get_camera_3d()
	var initial_view := street_view.global_transform
	var fov := street_view.fov
	_hero.set("is_holding_cam", true)
	await _tap(KEY_F)
	_check(not paused and not _dialog.visible, "自由观察锁定期间不打断镜头")
	_hero.set("is_holding_cam", false)
	await _shot("RecruitStreet")
	await _tap(KEY_F)
	if not paused or not _dialog.visible:
		print("[招募实测] FAIL F 触发交谈")
		quit(1)
		return
	var pick := _dialog.find_child("Origin2", true, false) as Button
	if pick == null:
		print("[招募实测] FAIL 首次交谈补选出身")
		quit(1)
		return
	pick.grab_focus()
	await _tap(KEY_ENTER)
	await _tap(KEY_ENTER)
	_check(_rules.origin == "merchant" and _rules.economy.gold == Rules.MERCHANT_START_GOLD and _dialog.visible, "商户盘缠，选后回到同一报价")
	var t := clock.minute
	await _tap(KEY_P)
	await _tap(KEY_T)
	_check(paused and clock.minute == t and not _world.get("sheet_open") and not _world.get("wait_menu").visible,
			"谈话停表且不打开其他界面")
	_check(not row.label.visible, "对话期间隐藏交谈提示")
	_check(_dialog.company.actor==npc and _dialog.company.offers.size()==4 and _dialog.company.tickets().is_empty(),"应募者只报人数，不自动选择")
	_check(_dialog.find_child("RecruitPlus0",true,false)==null and _dialog.find_child("Talk_take_2",true,false)!=null,"用对白询问具体人数")
	await create_timer(.85).timeout
	_check(street_view==root.get_camera_3d() and _hero.visible and street_view.global_position.distance_to(initial_view.origin)>.1,"第三人称原镜头重构图")
	var head := street_view.unproject_position(npc.global_position+Vector3.UP*1.4)
	_check(absf(head.x/root.size.x-.5)<.06 and npc.global_basis.z.normalized().dot(idle_facing)<-.95,"应募者转向玩家，站在画面中心")
	await _shot("RecruitOffer")
	var speech := _dialog.company
	if speech._groups.size()>1:
		speech._select("pick")
		var other: int = speech._groups[1][0]
		speech._select("add_%d"%other)
		_check(speech.tickets()==[speech.offers[other].ticket] and speech.actor==npc,"点名同伴时保持原说话人")
		speech._select("undo")
		_check(speech.tickets().is_empty(),"可撤回最后的点名")
		speech._select("add_0")
		speech._select("add_%d"%other)
		speech._select("confirm")
		_check(speech.tickets().size()==2 and speech._subtitle.text.contains(speech.offers[other].name) and army.soldier_count()==0,"混编逐个点名，未答应前不入队")
	await _tap(KEY_ESCAPE)
	_check(not paused and _rules.economy.gold == Rules.MERCHANT_START_GOLD and army.soldier_count() == 0, "取消未交易")
	await create_timer(.45).timeout
	_check(street_view.global_position.distance_to(initial_view.origin)<.1 and absf(fov-street_view.fov)<.2,"告辞回到原有机位")
	_rules.economy.gold = 799
	await _tap(KEY_F)
	await _tap(KEY_ENTER)
	_check(_dialog.find_child("Hire",true,false)==null and _dialog.company._subtitle.text.contains("还差 1 钱") and _rules.economy.gold==799,"差一钱只能重选或告辞")
	await _tap(KEY_ESCAPE)
	_rules.economy.gold = 3500
	await _tap(KEY_F)
	await _tap(KEY_ENTER)
	await _tap(KEY_ENTER)
	if paused or _street.runners.size() != 1:
		print("[招募实测] FAIL 确认交易或出城")
		quit(1)
		return
	_check(_rules.economy.gold == 2700 and army.soldier_count() == 1 and not _rules.hire(ticket)
			and not _street.people.has(0) and _rules.visit(_street.place).size() == 11, "只扣八百钱，只入队一次")
	var start := npc.global_position
	for i in 15:
		await physics_frame
	_check(start.distance_to(npc.global_position) > 0.05, "原角色沿街跑动")
	await _shot("RecruitRun")
	var snap: Dictionary = JSON.parse_string(JSON.stringify(_world.call("_save_snapshot"), "", true, true))
	var read_clock := Clock.new()
	read_clock.restore(snap.t, snap.world_time)
	var read_army := Armies.new(read_clock)
	var read := Rules.new(read_clock, read_army)
	_check(snap.v == 5 and read_army.load_catalog() and read_army.restore(snap.armies) and read.setup()
			and read.restore(snap.recruitment) and not read.choose("merchant") and read.economy.gold == 2700
			and read_army.soldier_count() == 1 and read.visit(_street.place) == _rules.visit(_street.place), "跑动中存读不重发")
	var old := snap.duplicate(true)
	old.erase("recruitment")
	old.v = 3
	var migrated: Dictionary = _world.call("_migrate_save", old, 3)
	_check(migrated.v == 5 and migrated.armies == snap.armies and migrated.recruitment.origin == "", "旧档保留部队，待选出身")
	_world.call("_do_wait", 22)
	_check(_street.runners.is_empty() and npc.global_position.z > _street.place.center.z + _street.place.half
			and npc.is_queued_for_deletion() and army.soldier_count() == 1, "经过南门后回收，不重复入队")
	print("[招募实测] 咸阳 ", ticket.name, " 3500→", _rules.economy.gold, " 钱，人数=", army.soldier_count(),
			" 出城相对坐标=", npc.global_position - _street.place.center)
	await _tap(KEY_P)
	_check(_world.get("army_sheet").is_visible_in_tree() and _world.get("_army_status").text.contains("编制"), "部队页统御提示")
	await _tap(KEY_ESCAPE)
	_world.call("_do_wait", 1)
	_check(_rules.visit(_street.place).size() == 11, "未满一天")
	_world.call("_do_wait", 1)
	_check(_rules.visit(_street.place).size() == 12 and not _rules.hire(ticket), "满一天随机补员，旧确认失效")
	_rules.economy.gold = 35000
	await _tap(KEY_F)
	if not _dialog.visible or not is_instance_valid(_dialog.company):
		print("[招募实测] FAIL 第二次坊口交谈")
		quit(1)
		return
	var all_price := 0
	for o: Dictionary in _dialog.company.offers:
		all_price += int(o.cost)
	var contacted: Node3D = _dialog.company.actor
	await _tap(KEY_DOWN)
	await _tap(KEY_DOWN)
	await _tap(KEY_ENTER)
	_check(_dialog.company.tickets().size()==3 and _dialog.company.actor==contacted and army.soldier_count()==1,"三人只报价，保持原说话者")
	await _tap(KEY_DOWN)
	await _tap(KEY_ENTER)
	for i in 3: await _tap(KEY_DOWN)
	await _tap(KEY_ENTER)
	_check(_dialog.company.tickets().size()==4 and _dialog.company._subtitle.text.contains(str(all_price)),"口头确认全组总价")
	await _tap(KEY_ENTER)
	_check(not paused and _street.runners.size()==4 and army.soldier_count()==5 and _rules.economy.gold==35000-all_price,"一次谈话整组四人出发，只收一次总价")
	_check(_street.people.size()==8 and _street.departing().values().reduce(func(a,b):return a+b,0)==4,"其他两组保留，待归队四人")
	_street.move_runners(1000.)
	_check(_street.runners.is_empty() and army.soldier_count()==5,"全组出城无重复")
	await _world.call("_travel_ll", Vector2(109.2, 34.4))
	for i in 14:
		await physics_frame
	if _street.place.get("id") != "v3_ch_003":
		print("[招募实测] FAIL 戏镇加载 ", _street.place.get("id"))
		quit(1)
		return
	var town := _rules.visit(_street.place)
	_check(town.size() == 6 and _street.people.size() == 6 and _street.runners.is_empty(), "切换至镇，清理旧城")
	count_by_gate.clear()
	for recruit in town:
		count_by_gate[recruit.ward] = int(count_by_gate.get(recruit.ward,0))+1
		_check(recruit.tier in [1, 2], "镇阶位")
		var actor: Node3D = _street.people[recruit.slot].actor
		var p := actor.global_position
		_check(absf(p.y - _world.call("_street_ground", p.x, p.z)) < 0.05, "镇上士兵贴地")
	_check(count_by_gate.size()==2 and count_by_gate.values().all(func(n):return n==3),"小镇两组各三人")
	_world.call("_do_wait", 13)
	for i in 35:
		await physics_frame
	if DisplayServer.get_name() != "headless":
		await create_timer(3.5).timeout
	await _shot("RecruitTown")
	var town_menu = _world.journey.town_menu
	_check(town_menu.visible and town_menu.kind == "镇" and town_menu.town_name == "戏" and town_menu.width_m == Street.Town.HALF * 2.0, "戏镇标签与范围")
	await _tap(KEY_TAB)
	await create_timer(0.25).timeout
	_check(town_menu.expanded and town_menu.place_id == _street.place.id, "县治能打开当前镇的菜单")
	await _shot("TownSmall")
	for i in 3:
		await _tap(KEY_DOWN)
	await _tap(KEY_ENTER)
	_check(town_menu.expanded and town_menu.branch!=null and town_menu.branch.kind=="tavern" and town_menu.branch._options.size()==1 and not _world.journey.book.visible,"酒肆在一级菜单旁只列出本镇一家")
	await _shot("TownInnFlyout")
	await _tap(KEY_ENTER)
	_check(_world.journey.book.visible and _world.journey.book.city.id=="v3_ch_003" and _world.journey.book.page=="tavern","回车进选中的酒肆")
	await _tap(KEY_ESCAPE)
	await _tap(KEY_ESCAPE)
	await _tap(KEY_ESCAPE)
	print("[招募实测] 戏镇候选=", town.size(), "，随队=", army.soldier_count(), "，盘缠=", _rules.economy.gold)
	print("[招募实测] ", "PASS" if _errors == 0 else "FAIL 共 %d 项" % _errors)
	quit(0 if _errors == 0 else 1)
