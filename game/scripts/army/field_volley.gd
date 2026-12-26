extends RefCounted
## 野战与演武都由所在场景按物理步推进，暂停、退出或换场时不留下上一轮的箭。
const Fighter := preload("res://scripts/army/field_fighter.gd")
const Rig := preload("res://action/scripts/carry_rig.gd")
const Flight := preload("res://action/scripts/carry_flight.gd")
var bolts: Array[Flight] = []


func clear() -> void:
	for bolt in bolts:
		if is_instance_valid(bolt):
			bolt.queue_free()
	bolts.clear()


func fire(a: Fighter, victim: CharacterBody3D) -> void:
	var prop: Mesh = Rig.mesh_for(a.ranged_id) if a.ranged_kind == "throw" else Rig.missile_for(a._quiver_id)
	var start := a.projectile_start()
	var goal := Flight.field_goal(victim, start, a.ranged_kind, a.shot_speed)
	var amount := (11.0 + a.rank * 3.5) * Fighter.Profile.power(a.ranged_id) * a.arrow_power
	var bolt := Flight.new()
	bolt.launch_at(a, prop, start, a.ranged_kind, amount, goal, a.shot_speed)
	bolts.append(bolt)


func step(dt: float) -> void:
	for i in range(bolts.size() - 1, -1, -1):
		var bolt := bolts[i]
		var hit := bolt.sweep(dt)
		if hit.is_empty():
			continue
		bolts.remove_at(i)
		var body := hit.get("collider") as CharacterBody3D
		if body and (body.is_in_group("player") or (body is Fighter and body.in_battle)):
			bolt.finish(hit)
			# 命中可能同步结束战斗并清空本批飞行物。
			if bolts.is_empty():
				return
		elif not body and not hit.has("expired"):
			# 箭杆撞上地面或墙面也有声响，未参战角色仍不结算命中。
			bolt.finish(hit)
		else:
			bolt.queue_free()
