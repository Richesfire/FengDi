extends RefCounted

const HIT_STUN := 0.35
const STUN_SPEED := 0.30

static func tick_stun(remaining: float, delta: float) -> float:
	return 0.0 if remaining <= delta + 0.000001 else remaining - delta

const MIRROR := {"left":"right", "right":"left", "up":"up", "down":"down", "thrust":"down"}


static func counter(direction: String) -> String:
	return MIRROR.get(direction, "")


static func matches(attack_dir: String, guard: String) -> bool:
	return guard != "" and guard == counter(attack_dir)


static func covers(attack: String, guard: String, facing: Vector3, incoming: Vector3,
		shield: bool, fists := false) -> bool:
	if guard.is_empty():
		return false
	var delta := Vector2(incoming.x, incoming.z)
	if delta.length_squared() > 0.001:
		var dot := Vector2(facing.x, facing.z).normalized().dot(delta.normalized())
		if dot < (0.08 if shield else 0.22):
			return false
	if fists:
		return attack in MIRROR
	if attack == "projectile":
		return shield
	return matches(attack, guard)


static func guard_speed(phase: String, direction: Vector2) -> float:
	# 持盾、蓄势仍可横移。后撤慢于迎击，出手只略收步幅。
	var factor := 1.0
	match phase:
		"guard": factor = 0.77
		"raise": factor = 0.88
		"swing": factor = 0.83
		"recover": factor = 0.94
	if phase != "idle" and direction.y > 0.0:
		factor *= 0.86
	return factor


static func impact(amount: float, incoming: Vector3, relative_velocity: Vector3, reach_fraction: float) -> float:
	# 双方沿交锋方向的相对速度。普通步战全刃命中保持装备面板值。
	var axis := Vector3(incoming.x, 0, incoming.z).normalized()
	var closing := relative_velocity.dot(axis)
	var speed := clampf(1.0 + (closing - clampf(closing, -2.0, 2.0)) * 0.042, 0.68, 1.9)
	var edge := lerpf(0.54, 1.0, smoothstep(0.02, 0.44, reach_fraction))
	return amount * speed * edge


const STRIKE_WINDOWS := {
	"left": Vector2(0.40, 0.77),
	"right": Vector2(0.39, 0.76),
	"up": Vector2(0.34, 0.74),
	"thrust": Vector2(0.36, 0.72),
}

static func striking(playback: AnimationNodeStateMachinePlayback, direction: String) -> bool:
	if playback == null or not STRIKE_WINDOWS.has(direction):
		return false
	var state := String(playback.get_current_node()).trim_prefix("s_")
	if state != "attack_" + direction + "_swing":
		return false
	var length := playback.get_current_length()
	if length <= 0.0:
		return false
	var progress := playback.get_current_play_position() / length
	var interval: Vector2 = STRIKE_WINDOWS[direction]
	return progress >= interval.x and progress < interval.y

static func sync_strike(hitbox: CollisionShape3D, area: Area3D, live: bool, amount: float) -> void:
	if hitbox == null or area == null:
		return
	area.damage = amount if live else 0.0
	if hitbox.disabled == live:
		hitbox.disabled = not live

static func rebound_duration(stall := 0.25) -> float:
	return maxf(0.22, stall + 0.04)


static func pull_speed(moment: float, duration: float) -> float:
	return clampf(moment * 1.6 / (duration * 0.40), 0.0, 2.2)


## 野战兵直接采样 AnimationPlayer。与动画树相同，前一成停刀，接着四成二次减速回弹。
static func rebound_position(moment: float, elapsed: float, duration: float) -> float:
	var span := duration * 0.40
	var t := clampf((elapsed - duration * 0.10) / span, 0.0, 1.0)
	var travel := pull_speed(moment, duration) * span * (1.0 - pow(1.0 - t, 3.0)) / 3.0
	return maxf(0.0, moment - travel)


static func rebound(actor: Node, tree: AnimationTree, playback: AnimationNodeStateMachinePlayback, blend: NodePath, stall: float, finish: Callable) -> Tween:
	var duration := rebound_duration(stall)
	var pull := duration * 0.40
	var speed := pull_speed(playback.get_current_play_position(), duration)
	tree.set("parameters/rebound/scale", 0.0)
	var tween := actor.create_tween()
	tween.tween_interval(duration * 0.10)
	tween.tween_property(tree, "parameters/rebound/scale", 0.0, pull).from(-speed).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(tree, blend, 0.0, duration * 0.50).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(finish)
	return tween
