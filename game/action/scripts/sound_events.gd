extends RefCounted
## 动作层只报告已经发生的事件。独立场景和逻辑测试不需要创建音频节点。
const GROUP := &"fengdi_sounds"


static func listener(actor: Node) -> Node:
	if not is_instance_valid(actor) or not actor.is_inside_tree():
		return null
	return actor.get_tree().get_first_node_in_group(GROUP)


static func has_listener(actor: Node) -> bool:
	return listener(actor) != null


static func at(actor: Node3D, cue: String, trim := 0.0, point := Vector3.INF) -> void:
	var receiver := listener(actor)
	if receiver:
		receiver.effect(actor, cue, trim, point)


static func swing(actor: Node3D, style: String, direction: String) -> void:
	if style == "empty":
		at(actor, "thrust", -6.0)
	elif direction == "thrust":
		at(actor, "thrust")
	elif style in ["back", "polearm", "pole", "lance"]:
		at(actor, "heavy")
	else:
		at(actor, "swing")


static func hit(victim: Node3D, source: Node, direction: String, armored: bool) -> void:
	var bare := direction in ["kick", "bash"]
	if not bare and direction != "projectile" and is_instance_valid(source):
		var cycle = source.get("melee")
		bare = cycle != null and cycle.style == "empty"
	at(victim, "fist" if bare else ("armor" if armored else "impact"))


## 检查这一帧实际飞过的线段，不把远处每一支箭都当成擦耳而过。
static func pass_by(missile: Node3D, shooter: Node3D, start: Vector3, end: Vector3) -> bool:
	var receiver := listener(missile)
	if not receiver:
		return true
	var hero: Node3D = receiver.listener()
	if not is_instance_valid(hero) or hero.get_viewport() != missile.get_viewport():
		return true
	var ear := hero.global_position + Vector3.UP * 1.45
	if shooter == hero:
		if ear.distance_squared_to(end) < 3.24:
			return false
		receiver.effect(hero, "arrow", -7.0, end)
		return true
	var closest := Geometry3D.get_closest_point_to_segment(ear, start, end)
	if closest.distance_squared_to(ear) > 9.0:
		return false
	receiver.effect(missile, "arrow", 0.0, closest)
	return true
