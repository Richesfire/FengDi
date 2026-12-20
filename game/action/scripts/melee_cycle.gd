extends RefCounted
## 玩家、演武场和野战每个实体各有一个实例。只有物理步推进战斗时间。
## 动作片段服从同一节拍；镜头、走路、AI 思考时间不参与判定。
const Rules := preload("res://action/scripts/block_rules.gd")
const Mastery := preload("res://action/scripts/weapon_mastery.gd")
const DIRECTIONS := ["left", "right", "up", "thrust"]
# 起手、主段、收势、顺势再提。单位为秒，不包含玩家按住蓄势的停留。
const TEMPO := {
	"back": Vector4(0.245, 0.675, 0.305, 0.305),
	"side": Vector4(0.215, 0.545, 0.255, 0.255),
	"pole": Vector4(0.265, 0.540, 0.325, 0.315),
	"lance": Vector4(0.305, 0.595, 0.365, 0.355),
	"polearm": Vector4(0.315, 0.680, 0.385, 0.375),
	"empty": Vector4(0.175, 0.365, 0.220, 0.205),
}
const GUARD_RAISE := 0.155
const GUARD_RETURN := 0.205
const GUARD_READY := 0.085
const COMMIT := 0.15
const BUFFER_OPEN := 0.25
const FEINT_GRACE := 0.21

signal guard_changed(raised: bool)
var style := "back"
var rate := 1.0
var mastery := Mastery.new()
var _form := 0.0
var phase := "idle"
var direction := ""
var guard := ""
var clip := "idle_weapon"
var elapsed := 0.0
var duration := 0.0
var release_pending := false
var queued := ""
var queued_release := false
# 连招窗口前的长按先记住方向，窗口开启前松手仍算一次过早的轻点。
var _held_next := ""
var pending_guard := ""
# 每次举起即有独立编号，变招和同向续招也计入。serial 仍只对真正挥出的刀递增。
var attempt := 0
var serial := 0
var _feint := 0.0


func _pace(stage: String) -> float:
	match stage:
		"raise": return rate * (1.0 + Mastery.RAISE * _form)
		"swing": return rate * (1.0 + Mastery.STRIKE * _form)
		"recover": return rate * (1.0 + Mastery.RECOVER * _form)
	return 1.0


func _enter(next: String, state: String, seconds: float) -> void:
	var toggled := (phase == "guard") != (next == "guard")
	phase = next
	clip = state
	elapsed = 0.0
	duration = seconds / _pace(next)
	if toggled:
		guard_changed.emit(phase == "guard")


func clear_input() -> void:
	_held_next = ""
	queued = ""
	queued_release = false
	pending_guard = ""
	release_pending = false
	_feint = 0.0


func reset() -> void:
	clear_input()
	guard = ""
	direction = ""
	_enter("idle", "idle_weapon", 0.0)


func begin(which: String, weapon: String, chain := false, midway := false) -> void:
	attempt += 1
	var from := direction
	var feint := _feint > 0.0
	clear_input()
	guard = ""
	style = weapon
	_form = mastery.fraction(style)
	direction = which
	var pace: Vector4 = TEMPO[style]
	var seconds := pace.x
	var name := "attack_%s_raise" % direction
	if chain and from != "":
		name = "attack_combo_raise_%s_to_%s" % [from, direction]
		# 反向借势。重回同侧时给手腕和肩膀留出绕回的时间。
		seconds = pace.w + (0.055 if from == direction else 0.0)
		if midway:
			name += "_mid"
			seconds *= 0.76
	elif feint:
		seconds *= 0.82
	_enter("raise", name, seconds)


func hold_next(which: String) -> bool:
	if pending_guard != "" or (phase != "swing" and not (phase == "raise" and release_pending)):
		return false
	if phase == "swing" and progress() >= BUFFER_OPEN:
		return queue(which)
	_held_next = which
	return true


func has_followup() -> bool:
	return _held_next != "" or queued != ""


func queue(which: String) -> bool:
	if phase != "swing" or progress() < BUFFER_OPEN or pending_guard != "":
		return false
	_held_next = ""
	queued = which
	queued_release = false
	return true


func release() -> void:
	_held_next = ""
	if phase == "raise":
		release_pending = true
	elif phase == "swing" and queued != "":
		queued_release = true


func swing() -> void:
	release_pending = false
	serial += 1
	var pace: Vector4 = TEMPO[style]
	_enter("swing", "attack_%s_swing" % direction, pace.y)


func defend(which: String) -> bool:
	if which == "":
		pending_guard = ""
		if phase != "guard":
			return false
		_enter("lower", "block_%s_recover" % guard, GUARD_RETURN)
		guard = ""
		return true
	if phase == "guard" and guard == which:
		return false
	if phase == "swing" and progress() >= COMMIT and progress() < end_of_cut():
		# 已经出手不能瞬间卸力。此间松开右键会撤销预约。
		pending_guard = which
		_held_next = ""
		queued = ""
		queued_release = false
		return false
	var feint := phase in ["raise", "swing"]
	clear_input()
	if feint:
		_feint = FEINT_GRACE
	guard = which
	_enter("guard", "block_" + guard, GUARD_RAISE)
	return true


func progress() -> float:
	return clampf(elapsed / maxf(duration, 0.001), 0.0, 1.0)


func end_of_cut() -> float:
	var window: Vector2 = Rules.STRIKE_WINDOWS[direction]
	return window.y


## 从当前姿势立即松手，到刃口不再有效还剩多久。蓄力时不预测玩家何时松手。
func remaining_threat() -> float:
	if phase == "raise":
		var pace: Vector4 = TEMPO[style]
		return duration - elapsed + pace.y * end_of_cut() / _pace("swing")
	if phase == "swing":
		return maxf(0.0, duration * end_of_cut() - elapsed)
	return 0.0


func live() -> bool:
	if phase != "swing":
		return false
	var window: Vector2 = Rules.STRIKE_WINDOWS[direction]
	return progress() >= window.x and progress() < window.y


func guarding() -> bool:
	return phase == "guard" and elapsed >= GUARD_READY


func advance(delta: float) -> bool:
	if phase == "idle" or delta <= 0.0:
		return false
	_feint = maxf(_feint - delta, 0.0)
	# 跨过动画边界的余量归下一段。长按蓄势期间只停在最后一帧，不积攒出手时间。
	var stop := end_of_cut() * duration if phase == "swing" and pending_guard != "" else duration
	var total := elapsed + delta
	elapsed = minf(total, stop)
	if phase == "swing" and _held_next != "" and progress() >= BUFFER_OPEN:
		queue(_held_next)
	if total + 0.000001 < stop:
		return false
	match phase:
		"raise":
			if not release_pending:
				return false
			swing()
		"swing":
			if pending_guard != "":
				var next := pending_guard
				clear_input()
				guard = next
				_enter("guard", "block_" + guard, GUARD_RAISE)
			elif queued != "":
				var tap := queued_release
				begin(queued, style, true)
				release_pending = tap
			else:
				var pace: Vector4 = TEMPO[style]
				_enter("recover", "attack_%s_recover" % direction, pace.z)
		"recover", "lower":
			reset()
		_:
			return false
	elapsed = clampf(total - stop, 0.0, duration)
	return true
