extends RefCounted
## 玩家与野战单位共用一次远程动作的推进规则。仅在离弦或投出帧请求结算。
const LIB: AnimationLibrary = preload("res://action/animations/ias_extra.res")
const Profile := preload("res://action/scripts/carry_profile.gd")
const Pose := preload("res://action/scripts/combat_pose.gd")
const TYPES := ["bow", "crossbow", "throw"]
const LOADED := "loaded"
const RELEASED := "released"
const FINISHED := "finished"

var phase := ""
var loaded := ""
var committed := false
var pending := false
var _time := 0.0
var _cancel_pull := 0.0


func _enter(next: String, carry := 0.0) -> void:
	_time = maxf(carry, 0.0)
	phase = next


func _anim(clip: StringName) -> Animation:
	return Pose.LIB.get_animation(clip) if Pose.LIB.has_animation(clip) else LIB.get_animation(clip)


func begin(kind: String, id: String) -> void:
	pending = false
	committed = false
	if kind == "crossbow" and loaded != id:
		_enter("reload")
	else:
		_enter("fetch" if kind == "bow" else "ready")


func progress() -> float:
	return clampf(_time / Pose.LIB.get_animation("fd_crossbow_reload").length, 0.0, 1.0) if phase == "reload" else 0.0


func let_go() -> void:
	if phase in ["fetch", "ready", "hold"]:
		pending = true


func withdraw() -> void:
	_cancel_pull = pull()
	pending = false
	_enter("cancel")


func releasing(kind: String, id: String, dt: float) -> bool:
	return phase == "release" and not committed and _time + dt * Profile.rate(id) >= release_time(kind)


func _name(kind: String) -> String:
	return "fd_" + kind + "_" + ("idle_weapon" if phase in ["", "fetch"] else phase)


func sight_weight(kind: String) -> float:
	if kind not in ["bow", "crossbow"]:
		return 0.0
	match phase:
		"ready":
			var length := _anim(_name(kind)).length
			return smoothstep(0.44 * length, length, _time)
		"hold":
			return 1.0
		"release":
			return 1.0 - smoothstep(release_time(kind), release_time(kind) + 0.16, _time)
		"cancel":
			return 1.0 - smoothstep(0.0, 0.16, _time)
	return 0.0


func pull() -> float:
	match phase:
		"ready": return smoothstep(0.09, 0.55, _time)
		"hold": return 1.0
		"release": return 0.0 if committed else 1.0
		"cancel": return _cancel_pull * (1.0 - smoothstep(0.0, 0.39, _time))
	return 0.0


static func release_time(kind: String) -> float:
	return (6.0 if kind == "throw" else 2.0) / 24.0


func clear() -> void:
	_enter("")
	pending = false
	committed = false


func tick(kind: String, id: String, delta: float) -> String:
	if phase in ["", "fetch"]:
		return ""
	_time += delta * Profile.rate(id)
	var length := _anim(_name(kind)).length
	match phase:
		"reload":
			if _time >= length:
				loaded = id
				clear()
				return LOADED
		"ready":
			if _time >= length:
				_enter("release" if pending else "hold", _time - length)
		"hold":
			_time = fmod(_time, length)
			if pending:
				_enter("release")
		"release":
			if not committed and _time >= release_time(kind):
				committed = true
				return RELEASED
			if _time >= length:
				_enter("recover", _time - length)
		"recover", "cancel":
			if _time >= length:
				_enter("")
				return FINISHED
	return ""
