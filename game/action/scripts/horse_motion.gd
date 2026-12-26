extends RefCounted

## 单位为每个完整步态循环的米数，转步为弧度。与栗马源文件的触地标记对应。
const STRIDE := {&"walk": 1.78, &"walk_back": 1.32, &"trot": 2.84,
	&"canter": 3.94, &"gallop": 5.36, &"canter_right": 3.94, &"gallop_right": 5.36,
	&"turn_in_place_left": 1.10, &"turn_in_place_right": 1.10}
const FORWARD := [&"idle", &"walk", &"trot", &"canter", &"gallop"]
const RIGHT_LEAD := [&"canter_right", &"gallop_right"]
const RESTS := [&"fd_horse_breathe", &"fd_horse_watch", &"fd_horse_shake", &"fd_horse_rest"]
var player: AnimationPlayer
var tier := 0
var walk_limit := 2.30
var trot_limit := 5.70
var run_limit := 10.0
var margin := 0.21
var fade := 0.16
var slowest := 0.10
var fastest := 1.52
var _rest_time := 0.0
var _rest_index := 0
var _rest_delay := 7.0


func bind(ap: AnimationPlayer) -> void:
	player = ap
	# 马群共享只读轨道，不为每匹马复制整套动作。
	for key in player.get_animation_list():
		var looped := key == &"idle" or STRIDE.has(key) or RESTS.has(key)
		var clip := player.get_animation(key)
		if looped and clip.loop_mode != Animation.LOOP_LINEAR:
			clip.loop_mode = Animation.LOOP_LINEAR
	_rest_delay += float(ap.get_instance_id() % 51) / 10.0
	player.play(&"idle")
	player.advance(0.0)


func select_gait(speed: float, turn_rate: float) -> StringName:
	if speed < 0.075:
		tier = 0
		if speed < -0.075:
			return &"walk_back"
		if absf(turn_rate) > 0.015:
			return &"turn_in_place_left" if turn_rate < 0.0 else &"turn_in_place_right"
		return &"idle"
	var limits := [0.0, walk_limit, trot_limit, run_limit]
	tier = maxi(tier, 1)
	while tier < 4 and speed > float(limits[tier]) + margin:
		tier += 1
	while tier > 1 and speed < float(limits[tier - 1]) - margin:
		tier -= 1
	return FORWARD[tier]


func blend_time() -> float:
	return minf(fade, 0.105) if tier >= 3 else fade


func move(speed: float, turn_rate := 0.0, free_time := 0.0) -> StringName:
	var key := select_gait(speed, turn_rate)
	var old := StringName(player.current_animation)
	var carry := tier > 0 and old != &"idle" and (FORWARD.has(old) or RIGHT_LEAD.has(old))
	var phase := player.current_animation_position / player.current_animation_length if carry else 0.0
	if tier >= 3:
		# 跑步和疾驰各有两条领腿。已在跑动时等前蹄离地、后蹄尚未落地再换腿。
		# 回正后沿用原来的领腿，微调方向时不来回跳步。
		var right := RIGHT_LEAD.has(old)
		var running := right or old == &"canter" or old == &"gallop"
		if absf(turn_rate) >= 0.23 and (not running or (phase >= 0.79 and phase < 0.95)):
			right = turn_rate > 0.0
		if right:
			key = RIGHT_LEAD[tier - 3]
	if key == &"idle" and free_time > 0.0:
		_rest_time += free_time
		if _rest_time >= _rest_delay:
			var rest: StringName = RESTS[_rest_index]
			if _rest_time < _rest_delay + player.get_animation(rest).length:
				key = rest
			else:
				_rest_index = (_rest_index + 1) % RESTS.size()
				_rest_time = 0.0
	else:
		_rest_time = 0.0
	var clip := player.get_animation(key)
	var rotation := key == &"turn_in_place_left" or key == &"turn_in_place_right"
	var rate := 1.0
	if STRIDE.has(key):
		var travel := absf(turn_rate) if rotation else absf(speed)
		rate = clampf(travel * clip.length / float(STRIDE[key]), slowest, fastest)
	if key != old or not player.is_playing():
		# 换步延续同一动作周期，倒退与转步从独立起步姿势进入。
		player.play(key, blend_time())
		if carry:
			player.seek(phase * clip.length, false)
	player.speed_scale = rate
	return key
