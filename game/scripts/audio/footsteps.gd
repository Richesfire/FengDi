extends RefCounted
## 跟随下身动画与马的实际步相。归一化相位取自角色鞋底和栗马蹄壳的接地位置。
## 每组的第一行是接地相位，第二行是相对力度（dB）。同拍的对角双蹄只触发一次。
const HORSE := {
	"walk":[[0.0,.25,.50,.75], [-1.7,0.0,-1.7,0.0]],
	"walk_back":[[0.0,.50], [-1.0,-.6]],
	"turn_in_place_left":[[0.0,.255,.50,.7575], [-1.9,0.0,-1.9,-.8]],
	"turn_in_place_right":[[0.0,.255,.50,.7575], [-1.9,0.0,-1.9,-.8]],
	"trot":[[0.0,.51], [0.0,-.8]],
	"canter":[[0.0,.25,.50], [-1.7,.5,-.3]],
	"gallop":[[0.0,.1825,.3925,.5725], [-1.8,0.0,-.3,-.8]]
}
const WALK := [.12,.61]
const WALK_SWORD := [.21,.70]
const WALK_BACK := [.13,.61]
const RUN := [.17,.66]
const RUN_BACK := [.13,.58]
var _body := 0
var _rider := 0
var _last := Vector3.ZERO
var _floor := false
var _fall := 0.0
var _quiet := 1.0
var _phase := -1.0
var _state := ""
var _feet := []
var _rustle := 0.0


func reset() -> void:
	_body = 0
	_rider = 0
	_phase = -1.0
	_state = ""
	_fall = 0.0
	_quiet = 1.0
	_rustle = 0.0


## 跨过循环尾时仍要捕捉第 0 拍。重置、跳帧或切换动作不补放之前的声音。
static func crossed(before: float, now: float, beats: Array) -> int:
	if before < 0.0 or before == now or fposmod(now - before, 1.0) > .45:
		return -1
	for i in beats.size():
		var beat: float = beats[i]
		if (before < now and before < beat and beat <= now) or \
				(before > now and (beat > before or beat <= now)):
			return i
	return -1


static func hoof_cue(gait: String, index: int, ground: String) -> String:
	var paired := gait in ["walk_back", "trot"] or (gait == "canter" and index == 1)
	if paired and ground in ["stone","soil"]:
		return "trot_" + ground
	return "hoof_" + ground


## 换领腿只镜像左右蹄，保留同一拍点。原地右转有独立步相，不能一律去掉后缀。
static func gait_key(gait: String) -> String:
	return gait.trim_suffix("_right") if gait in ["canter_right","gallop_right"] else gait


func _horse(audio: Node, mount: CharacterBody3D, ground: String, speed: float) -> void:
	var gait := gait_key(mount._last_gait)
	var ap: AnimationPlayer = mount._ap
	if not HORSE.has(gait) or not ap or not ap.is_playing() or ap.current_animation_length <= 0.0:
		_state = ""
		_phase = -1.0
		return
	var before := _phase
	_phase = fposmod(ap.current_animation_position / ap.current_animation_length, 1.0)
	if gait != _state:
		# HorseMotion 同向换挡时延续步相，原地转步、倒退则从头播放。
		const FORWARD := ["walk","trot","canter","gallop"]
		var carry := _state in FORWARD and gait in FORWARD
		_state = gait
		if not carry:
			return
	var beat := crossed(before, _phase, HORSE[gait][0])
	if beat < 0 or _quiet < .043:
		return
	_quiet = 0.0
	var trim := clampf(speed*.40-3.1, -3.1, .5) + float(HORSE[gait][1][beat])
	# 密集飞驰有腾空间隙，降低四连拍的总响度，避免每蹄都压过周围环境。
	if gait == "gallop":
		trim -= 1.4
	audio.local(hoof_cue(gait, beat, ground), trim)
	if speed > 3.0 and _rustle <= 0.0 and beat == 0:
		audio.local("tack", -15.0)
		_rustle = audio.bank.rng.randf_range(2.1, 4.3)


func _markers(hero: CharacterBody3D, state: String) -> Array:
	if state.begins_with("run_back_"):
		return RUN_BACK
	if state.begins_with("run_forward_"):
		return RUN
	if state.begins_with("walk_back_"):
		return WALK_BACK
	if state == "walk_forward_weapon" and hero.animation_tree:
		var moves: AnimationNodeStateMachine = hero.animation_tree.tree_root.get_node("move_state")
		var node := moves.get_node(state) as AnimationNodeAnimation
		if node:
			var clip := String(node.animation)
			if clip.begins_with("s_") or clip.begins_with("dsj_"):
				return WALK_SWORD
	return WALK


func _on_foot(audio: Node, hero: CharacterBody3D, ground: String, speed: float) -> void:
	var sm: AnimationNodeStateMachinePlayback = hero.move_sm
	if speed < .13 or hero.is_mounting or hero.is_dismounting or not sm or not sm.is_playing():
		_phase = -1.0
		_state = ""
		return
	var state := String(sm.get_current_node())
	var running := state.begins_with("run_")
	var length := sm.get_current_length()
	if length <= 0.0 or not (running or state.begins_with("walk_")):
		_state = ""
		_phase = -1.0
		return
	var before := _phase
	_phase = fposmod(sm.get_current_play_position() / length, 1.0)
	if state != _state:
		_state = state
		_feet = _markers(hero,state)
		return
	var foot := crossed(before, _phase, _feet)
	if foot < 0 or _quiet < .18:
		return
	_quiet = 0.0
	var brisk: bool = running and not hero.crouching
	var trim := -8.0 if hero.crouching else (0.0 if brisk else -2.2)
	var family := "run_" if brisk and ground != "water" else "step_"
	audio.local(family + ground, trim - (.55 if foot == 1 else 0.0))
	if hero.has_weapon and brisk and _rustle <= 0.0:
		audio.local("gear", -10.0)
		_rustle = audio.bank.rng.randf_range(1.45, 3.1)


func advance(audio: Node, hero: CharacterBody3D, ground: String, dt: float) -> void:
	var mounted: bool = hero.riding and is_instance_valid(hero.mount_horse)
	var body: CharacterBody3D = hero.mount_horse if mounted else hero
	var pos := body.global_position
	var floor_now := body.is_on_floor()
	if _body != body.get_instance_id() or pos.distance_squared_to(_last) > 9.0:
		if _rider == hero.get_instance_id() and _body != body.get_instance_id():
			audio.local("tack")
		reset()
		_rider = hero.get_instance_id()
		_body = body.get_instance_id()
		_last = pos
		_floor = floor_now
		_rustle = 1.1
		return
	var delta := pos - _last
	_last = pos
	_quiet += dt
	_rustle -= dt
	if not floor_now:
		_fall = maxf(_fall, -body.velocity.y)
		_floor = false
		_state = ""
		_phase = -1.0
		return
	if not _floor and _fall > 3.4:
		var impact := clampf((_fall-7.0)*.85, -4.0, 1.0)
		if mounted:
			audio.local(hoof_cue("trot",0,ground), impact+1.0)
			audio.local("tack", -7.0)
		elif ground == "water":
			audio.local("step_water", impact+1.5)
		else:
			audio.local("land", impact)
			audio.local("step_" + ground, impact-4.5)
		_quiet = 0.0
		_rustle = 1.1
	_floor = true
	_fall = 0.0
	var speed := Vector2(delta.x,delta.z).length() / maxf(dt,.001)
	if mounted:
		_horse(audio,body,ground,speed)
	else:
		_on_foot(audio,hero,ground,speed)
