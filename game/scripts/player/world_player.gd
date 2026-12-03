extends "res://action/scripts/player.gd"
## 世界侧薄壳：IAS 的 player.gd 一行未改，只追加一条机制。
##
## 收剑（recover）期间按下左键：
##   1. 立刻取消收剑（recover_gen+1）
##   2. 按"收剑已播比例 p"决定举剑从哪一段开始：pct = 50% ~ 90%
##   3. 运行时把举剑动画从 pct 处裁掉前段，生成新片段（wr_<dir>_raise_<pct>）并注册成状态机状态
##   4. 0.15 s 交叉淡化进入该状态 → 举剑真的从中段起播
##   5. 松手仍走 IAS 的 `_release_attack()`（只等剩余时间）

var _trimmed: Dictionary = {}     # "dir_pct" -> 状态名
var _trim_base_len: Dictionary = {}  # 状态名 -> 裁剪后的长度


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and is_recovering and not is_blocking:
			_quick_raise_from_recover()
			lmb_held = true
			return
	super._input(event)


func _quick_raise_from_recover() -> void:
	var dir := current_attack
	var rec := "attack_" + dir + "_recover"
	var rec_len: float = _get_anim_length(rec, 0.4)
	var p: float = 0.5
	var cur = animation_tree.get("parameters/attack_state/%s/current_position" % rec)
	if cur != null and rec_len > 0.01:
		p = clampf(float(cur) / rec_len, 0.0, 1.0)
	# 收剑进度 → 举剑起点百分比（50% ~ 90%，取 10% 档）
	var pct: int = int(round(lerpf(50.0, 90.0, p) / 10.0)) * 10
	var state := _ensure_trimmed_state(dir, pct)

	recover_gen += 1
	is_recovering = false
	_set_combo_transition_time(dir)
	can_attack = true
	_begin_charge("", false, true)
	# 立刻改成播"从中段开始"的举剑片段
	attack_sm.travel(state)
	# 回填起手时间：松手时只等剩余的那一段
	var raise_len: float = _get_anim_length("attack_" + dir + "_raise", 0.5)
	var start_t: float = raise_len * float(pct) / 100.0
	_charge_start_msec = Time.get_ticks_msec() - int(start_t * 1000.0)
	print("[战斗] 收剑 %.0f%% → 举剑从 %d%% 起播（裁掉前 %.3f s）" % [p * 100.0, pct, start_t])


## 生成/复用一个"从 pct% 开始"的举剑片段，并注册成状态机状态
func _ensure_trimmed_state(dir: String, pct: int) -> StringName:
	var key := "%s_%d" % [dir, pct]
	if _trimmed.has(key):
		return StringName(_trimmed[key])
	var ap: AnimationPlayer = null
	if animation_tree.anim_player != NodePath(""):
		ap = animation_tree.get_node_or_null(animation_tree.anim_player) as AnimationPlayer
	if ap == null or _attack_sm_node == null:
		return StringName("attack_%s_raise" % dir)
	var base := "s_attack_%s_raise" % dir
	if not ap.has_animation(base):
		return StringName("attack_%s_raise" % dir)
	var anim: Animation = ap.get_animation(base).duplicate(true)
	var t0: float = anim.length * float(pct) / 100.0
	# 裁掉 t0 之前的关键帧，并把剩下的时间整体前移
	for ti in anim.get_track_count():
		var idx := 0
		while idx < anim.track_get_key_count(ti) and anim.track_get_key_time(ti, idx) < t0:
			anim.track_remove_key(ti, idx)
		for k in anim.track_get_key_count(ti):
			anim.track_set_key_time(ti, k, maxf(anim.track_get_key_time(ti, k) - t0, 0.0))
	anim.length = maxf(anim.length - t0, 0.05)
	var clip_name := "wr_%s_raise_%d" % [dir, pct]
	if not ap.has_animation(clip_name):
		# AnimationPlayer 没有 add_animation；动画加在 AnimationLibrary 上
		var lib: AnimationLibrary = ap.get_animation_library(&"")
		if lib == null:
			lib = AnimationLibrary.new()
			ap.add_animation_library(&"", lib)
		lib.add_animation(StringName(clip_name), anim)
	var state_name := StringName("wr_%s_raise_%d" % [dir, pct])
	var node := AnimationNodeAnimation.new()
	node.animation = StringName(clip_name)
	_attack_sm_node.add_node(state_name, node, Vector2(1400, 1200 + pct))
	# 收剑/挥砍 → 该状态（0.15 s 淡化）；该状态 → 挥砍（0.15 s）
	for from_name in ["attack_%s_recover" % dir, "attack_%s_swing" % dir, "attack_%s_raise" % dir]:
		var from_sn := StringName(from_name)
		if _attack_sm_node.has_transition(from_sn, state_name):
			_attack_sm_node.remove_transition(from_sn, state_name)
		var tr := AnimationNodeStateMachineTransition.new()
		tr.xfade_time = 0.15
		tr.advance_mode = 0
		_attack_sm_node.add_transition(from_sn, state_name, tr)
	var to_swing := StringName("attack_%s_swing" % dir)
	if _attack_sm_node.has_transition(state_name, to_swing):
		_attack_sm_node.remove_transition(state_name, to_swing)
	var tr2 := AnimationNodeStateMachineTransition.new()
	tr2.xfade_time = 0.15
	tr2.advance_mode = 0
	_attack_sm_node.add_transition(state_name, to_swing, tr2)
	_trimmed[key] = state_name
	_trim_base_len[state_name] = anim.length
	return state_name


## 供测试读取：某状态的片段长度
func trimmed_length(state: StringName) -> float:
	return float(_trim_base_len.get(state, -1.0))
