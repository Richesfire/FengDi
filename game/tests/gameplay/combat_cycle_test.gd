extends SceneTree
## 只读正式配置。输入规则用物理步推进，无帧率和鼠标设备依赖。
const Melee := preload("res://action/scripts/melee_cycle.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
const Shot := preload("res://action/scripts/shot_cycle.gd")
const Flight := preload("res://action/scripts/carry_flight.gd")
const Rules := preload("res://action/scripts/block_rules.gd")
const Gear := preload("res://scripts/world/world_gear.gd")
var _checks := 0
var _errors := 0


func _initialize() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	_tempo()
	_mastery()
	_guard()
	_queue()
	_early_hold()
	_profile()
	_shot()
	print("[战斗规则] 核对 ", _checks, " 项，失败 ", _errors)
	print("[战斗规则] ", "PASS" if _errors == 0 else "FAIL")
	quit(0 if _errors == 0 else 1)


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_errors += 1
		print("[战斗规则] FAIL ", label)


func _tempo() -> void:
	for hz in [24,30,60,120,240]:
		var dt := 1.0 / float(hz)
		for style: String in Melee.TEMPO:
			var plan: Vector4 = Melee.TEMPO[style]
			for speed: float in [0.5, 1.0, 2.0]:
				var cycle := Melee.new()
				cycle.rate = speed
				cycle.begin("left", style)
				cycle.release()
				var time := 0.0
				var start := -1.0
				var stop := -1.0
				while cycle.phase != "idle" and time < 5.0:
					cycle.advance(dt)
					time += dt
					if cycle.live() and start < 0:
						start = time
					if start >= 0 and not cycle.live() and stop < 0:
						stop = time
				var window: Vector2 = Rules.STRIKE_WINDOWS.left
				var label := "%s ×%.1f %d Hz" % [style, speed, hz]
				_check(absf(time - (plan.x + plan.y + plan.z) / speed) <= dt + 0.00001 and cycle.serial == 1, "短按时长 " + label)
				_check(absf(start - (plan.x + plan.y * window.x) / speed) <= dt + 0.00001 and
						absf(stop - (plan.x + plan.y * window.y) / speed) <= dt + 0.00001, "打击窗口 " + label)


func _guard() -> void:
	var m := Melee.new()
	m.begin("left","side")
	m.advance(2.0)
	_check(m.phase == "raise" and m.progress() == 1.0 and not m.live(), "按住蓄力停止在准备姿势")
	m.release()
	m.advance(1.0 / 60)
	_check(m.phase == "swing" and m.elapsed <= 0.017, "蓄力停留不抵消出手时长")
	_check(m.defend("right") and not m.guarding(), "早撤招有举防时间")
	m.advance(0.095)
	_check(m.guarding() and not m.defend("right"), "持续同向不重举")
	_check(m.defend("up") and not m.guarding(), "换防有空当")
	m.advance(0.1)
	_check(m.guarding() and m.defend("") and not m.guarding(), "放下防御")
	m.begin("up", "back")
	m.release()
	m.advance(m.duration)
	m.advance(0.45 * m.duration)
	_check(m.live() and not m.defend("down") and m.pending_guard == "down" and m.live(), "晚防不能打断已出手的主段")
	m.defend("")
	_check(m.pending_guard == "" and m.live(), "松开撤销晚防")
	m.defend("up")
	m.advance(0.31 * m.duration)
	_check(m.phase == "guard" and m.guard == "up" and not m.guarding() and not m.live(), "出刃结束再举防")
	for dir: String in Melee.DIRECTIONS:
		_check(Rules.covers(dir, Rules.counter(dir),Vector3.FORWARD, Vector3.FORWARD,false), "镜像方向 " + dir)
		_check(not Rules.covers(dir, Rules.counter(dir),Vector3.FORWARD, Vector3.BACK,true), "背后不可挡 " + dir)
		_check(Rules.covers(dir,"up",Vector3.FORWARD,Vector3.FORWARD,false,true), "空手统一挡 " + dir)
		_check(not Rules.covers(dir,"up",Vector3.FORWARD,Vector3.BACK,false,true), "拳防不挡背后 " + dir)
	_check(Rules.covers("projectile","left",Vector3.FORWARD,Vector3.FORWARD,true) and not Rules.covers(
			"projectile","up",Vector3.FORWARD,Vector3.FORWARD,false), "盾能挡箭，剑不能挡箭")


func _queue() -> void:
	var m := Melee.new()
	m.begin("right", "back")
	m.release()
	m.advance(m.duration)
	_check(not m.queue("left"), "尚未开放连击输入")
	m.advance(m.duration * 0.51)
	_check(m.queue("left"), "挥击期间接下一刀")
	m.release()
	m.advance(m.duration * 0.49)
	_check(m.phase == "raise" and m.release_pending and m.clip == "attack_combo_raise_right_to_left", "连击短按不丢失")
	m.advance(m.duration)
	_check(m.phase == "swing" and m.serial == 2 and m.direction == "left", "独立编号与方向")
	m.advance(m.duration)
	m.begin("up", "back", true, true)
	_check(m.clip == "attack_combo_raise_left_to_up_mid", "收势中段接续")
	m.defend("down")
	m.defend("")
	m.begin("left", "back")
	var duration: Vector4 = Melee.TEMPO.back
	_check(m.duration < duration.x, "变招缩短再提时间")
	m.reset()
	_check(m.phase == "idle" and not m.live() and m.queued == "" and m.pending_guard == "", "受击清空输入")


func _early_hold() -> void:
	for when: String in ["raise", "swing"]:
		for style: String in Melee.TEMPO:
			for cancel: String in ["tap", "guard", "reset", "hold"]:
				var m := Melee.new()
				m.begin("up", style)
				m.release()
				if when == "swing":
					m.advance(m.duration)
				var label := "%s %s %s" % [style, when, cancel]
				_check(m.hold_next("thrust") and not m.queued_release, "记录提前长按 " + label)
				if cancel == "tap":
					m.release()
				elif cancel == "guard":
					m.defend("left")
				elif cancel == "reset":
					m.reset()
				for frame in range(110):
					m.advance(1.0 / 60.0)
				if cancel == "hold":
					_check(m.phase == "raise" and m.direction == "thrust" and m.serial == 1
							and m.progress() == 1.0 and not m.live(), "下一刀停在蓄势 " + label)
					m.release()
					m.advance(1.0 / 60.0)
					_check(m.phase == "swing" and m.serial == 2 and not m.has_followup(), "松手只挥一刀 " + label)
				else:
					_check(not m.has_followup() and m.phase in ["idle", "guard"] and m.serial <= 1,
							"提前松手、撤招和打断清除预约 " + label)


func _profile() -> void:
	var id := "w_spear_t2"
	var gear := Gear.new()
	_check(gear.setup(null) and gear.add(id) and gear.put_on(id) and gear.add("w_shield_t1") and gear.put_on("w_shield_t1"), "同一件铁矛入格")
	_check(Profile.clip(id,false,"attack_up_swing") == "fd_lance_attack_up_swing" and
			Profile.clip(id,true,"attack_up_swing") == "fd_pole_attack_up_swing", "主手与配盾实招")
	_check(Profile.clip(id,true,"attack_combo_raise_right_to_left") == "fd_pole_attack_combo_raise_thrust_to_thrust"
			and Profile.clip(id,true,"block_left") == "dun_block_left", "纯刺的进攻限制不影响盾防")
	_check(Profile.matches("w_lance_t1", "不可配盾　长枪") and not Profile.matches("w_lance_t1", "可配盾 长枪"), "不可配盾支持组合查询，不反向误中")
	_check(Profile.matches(id,"可配盾 上下刺") and not Profile.matches(id,"不可配盾") and not Profile.matches("w_shield_t1", "不可配盾"), "配盾能力只筛主手")
	_check(Profile.matches("w_polearm_t1", "四向劈刺 双手长杆"), "四向长杆可按表中名称筛选")
	var original := Profile.spec(id)
	var row := original.duplicate(true)
	row.merge({"style":"polearm", "thrust":false, "tags":["军用","重型"], "power":1.32, "rate":1.15, "ride":false}, true)
	var initial := gear.outgoing()
	Profile._rows[id] = row
	_check(Profile.matches(id,"重型 军用") and Profile.matches(id,"限步战") and not Profile.matches(id,"骑枪冲刺"), "多标签和能力检索")
	_check(Profile.clip(id,false,"attack_left_swing") == "fd_polearm_attack_left_swing" and
			Profile.clip(id,true,"attack_left_swing") == "fd_pole_attack_thrust_swing", "修改单行后双手能劈、单手只刺")
	_check(is_equal_approx(gear.outgoing(),initial * 1.32) and is_equal_approx(Profile.rate(id),1.15), "行囊读取速度和伤害倍率")
	_check(Profile.melee_choice([id,"w_sword_t1"],true) == "w_sword_t1", "骑手跳过禁骑兵器")
	Profile._rows[id] = original
	_check(is_equal_approx(initial, gear.outgoing()) and Profile.style(id) == "lance", "还原内存样本")


func _shot() -> void:
	for kind: String in Shot.TYPES:
		var id := Profile.using_style(kind)[0]
		var shot := Shot.new()
		shot.begin(kind, id)
		if kind == "crossbow":
			shot.tick(kind, id, 0.35)
			shot.clear()
			_check(shot.loaded == "" and not shot.committed, "装填中断未消耗")
			shot.begin(kind, id)
			var event := ""
			for i in 300:
				event = shot.tick(kind,id,1.0 / 60)
				if event != "":
					break
			_check(event == Shot.LOADED and shot.loaded == id and not shot.committed, "弩先装填")
			shot.begin(kind,id)
			shot.clear()
			shot.begin(kind,id)
			_check(shot.phase == "ready", "取消瞄准保留弦上的箭")
		elif kind == "bow":
			shot._enter("ready")
		shot.let_go()
		var events := []
		for i in 240:
			var event := shot.tick(kind,id,1.0 / 60)
			if event != "":
				events.append(event)
		_check(events == [Shot.RELEASED,Shot.FINISHED], "一次动作只发射一次 " + kind)
		var velocity := Flight.velocity_for(Vector3.ZERO, Vector3.FORWARD * 30, kind)
		_check(is_equal_approx(velocity.length(),Flight.SPEED[kind]) and Flight.step(Vector3.ZERO, velocity, 30.0 / velocity.length()).y < 0,
				"远射下坠 " + kind)
		for altitude: float in [-7.0, 0.0, 7.0]:
			var range_m := 23.0 if kind == "throw" else 45.0
			var goal := Vector3(0, altitude, -range_m)
			var field := Flight.velocity_for(Vector3.ZERO, goal, kind, true)
			var impact := Flight.step(Vector3.ZERO, field, range_m / -field.z)
			_check(impact.distance_to(goal) < 0.0001 and is_equal_approx(field.length(), Flight.SPEED[kind]),
					"%s 高差 %.1f 米，野战校准保持标称初速" % [kind, altitude])


func _mastery() -> void:
	var m := Melee.new()
	var skill := m.mastery
	for n in range(0,Melee.Mastery.LIMIT+1):
		skill.points.side = Melee.Mastery.threshold(n)
		_check(skill.level("side")==n,"全等级无取整跳变 "+str(n))
	_check(not skill.earn("side") and not skill.earn("bogus") and not skill.earn("bow",-1),"熟练度上限和非法输入")
	m.rate = 1.2
	m.begin("left","side")
	var base: Vector4 = Melee.TEMPO.side
	_check(is_equal_approx(m.duration,base.x/1.2/1.18),"武器基础速度乘本人起手加成")
	var threat := m.duration + base.y*m.end_of_cut()/1.2/1.06
	_check(is_equal_approx(m.remaining_threat(),threat),"预判时长包含本人挥击速度")
	m.release()
	m.advance(m.duration)
	_check(is_equal_approx(m.duration,base.y/1.2/1.06),"挥击加成独立")
	m.advance(m.duration)
	_check(is_equal_approx(m.duration,base.z/1.2/1.09),"收势加成独立")
	m.reset()
	m.begin("left","back")
	_check(is_equal_approx(m.duration,Melee.TEMPO.back.x/1.2),"单手不会加速双手剑")
	m.reset()
	m.defend("up")
	_check(is_equal_approx(m.duration,Melee.GUARD_RAISE),"不改变格挡生效时间")
	for kind: String in Shot.TYPES:
		var shot := Shot.new()
		var id := Profile.first(kind)
		skill.earn(kind,1.0e6)
		shot.begin(kind,id,skill)
		if kind=="bow":
			shot._enter("ready")
		_check(is_equal_approx(shot.tempo(id),Profile.rate(id)*1.18),"远程准备或装填加速 "+kind)
		shot._enter("release")
		_check(is_equal_approx(shot.tempo(id),Profile.rate(id)),"离手时机保持原片 "+kind)
