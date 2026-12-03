extends "res://action/scripts/player.gd"
## 世界侧薄壳：IAS 的 player.gd 一行未改，这里只追加一条机制。
##
## 收剑（recover）期间按下左键：
##   1. 取消当前收剑（recover_gen+1 让旧协程退出）
##   2. 按"收剑已播比例 p"映射到举剑动画的中段：raise_t = lerp(0.5, 0.9, p) * raise_len
##   3. 0.15 s 交叉淡化进入该帧（复用 IAS 的 combo 过渡曲线）
##
## 松手仍然走 IAS 原本的 `_release_attack()`（它会等举剑剩余时间再挥）。

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and is_recovering and not is_blocking:
			_quick_raise_from_recover()
			lmb_held = true
			return
	super._input(event)


## 收剑 → 举剑中段（立刻，不等收剑播完）
func _quick_raise_from_recover() -> void:
	var rec := "attack_" + current_attack + "_recover"
	var rec_len: float = _get_anim_length(rec, 0.4)
	var p: float = 0.5
	var cur = animation_tree.get("parameters/attack_state/%s/current_position" % rec)
	if cur != null and rec_len > 0.01:
		p = clampf(float(cur) / rec_len, 0.0, 1.0)
	# 取消收剑：代次 +1 让旧协程提前退出
	recover_gen += 1
	is_recovering = false
	# 0.15 s 过渡，然后举剑
	_set_combo_transition_time(current_attack)
	can_attack = true
	_begin_charge("", false, true)
	# 举剑从"中段"开始（按比例映射 50%~90%）
	var raise_name := "attack_" + current_attack + "_raise"
	var raise_len: float = _get_anim_length(raise_name, 0.5)
	var start_t: float = lerpf(0.5, 0.9, p) * raise_len
	_charge_start_msec = Time.get_ticks_msec() - int(start_t * 1000.0)
	await get_tree().physics_frame
	animation_tree.set("parameters/attack_state/%s/current_position" % raise_name, start_t)
	print("[战斗] 收剑→举剑中段：收剑进度 %.2f → 举剑 %.0f%%" % [p, start_t / maxf(raise_len, 0.01) * 100.0])
