extends Node
## 只借用当前视口已有的跟随镜头。进场取当前构图，退场交还原局部机位，不改角色朝向。
const IN_TIME := .54
const OUT_TIME := .33
var _eye: Camera3D
var _rest: Transform3D
var _normal_fov: float
var _from: Transform3D
var _from_fov: float
var _target: Transform3D
var _framing: float
var _elapsed := 0.
var _leaving := false
var _indoor := false
var _return_base: Transform3D
var _return_fov: float
var _last_step := -1
var _exclude: Array[RID] = []


func begin(eye: Camera3D, viewer: Node3D, speaker: Node3D, indoor: bool) -> void:
	_eye = eye
	_indoor = indoor
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 100
	process_physics_priority = -100
	name = "ConversationFraming"
	var old = eye.get_node_or_null("ConversationFraming")
	_from = eye.global_transform
	_from_fov = eye.fov
	if old!=null:
		old.restore()
		eye.remove_child(old)
		old.queue_free()
	_rest = eye.transform
	_normal_fov = eye.fov
	eye.add_child(self)
	var mounted := not indoor and bool(viewer.get("riding"))
	if viewer is CollisionObject3D: _exclude.append(viewer.get_rid())
	var base := viewer.global_position
	if mounted and is_instance_valid(viewer.get("mount_horse")):
		base = viewer.mount_horse.global_position
		if viewer.mount_horse is CollisionObject3D: _exclude.append(viewer.mount_horse.get_rid())
	var aim := speaker.global_position + Vector3.UP * (1.40*speaker.scale.y)
	var forward := (aim-base).slide(Vector3.UP)
	if forward.length_squared()<.01: forward = -_from.basis.z.slide(Vector3.UP)
	forward = forward.normalized()
	var right := forward.cross(Vector3.UP)
	var gap := (aim-base).slide(Vector3.UP).length()
	var depth := clampf(1.66-gap*.20,.94,1.42) if not mounted else 1.74
	if indoor and gap>3.:
		depth = 1.36
	var rise := 1.68 if not mounted else 2.46
	var shoulder := base+Vector3.UP*rise
	var side := clampf(.62+.31/maxf(.65,gap),.66,1.)
	if mounted: side += .32
	elif indoor and gap>3.:
		side = lerpf(side,.45,smoothstep(3.,5.4,gap))
	# 路旁墙体优先，群聊时从未被同伴挡住的一侧取景，绝不隐藏人物。
	var best := -INF
	var position := _from.origin
	for bias: float in [1.,1.48,.69,-1.,-1.45]:
		var point := shoulder-forward*depth+right*side*bias
		if indoor:
			var hall := viewer.get_parent() as Node3D
			point = hall.to_global(room_point(hall,hall.to_local(shoulder),hall.to_local(point)))
		else:
			point = _clear(shoulder,point,speaker)
		var score := -absf(bias-1.)*.21 - absf((point-shoulder).dot(forward)+depth)
		if not _clear(aim,point,speaker).is_equal_approx(point): score -= 5.
		for child in speaker.get_parent().get_children():
			if child==speaker or child==viewer or not child.has_method("face_toward") or not child.visible: continue
			var face: Vector3 = child.global_position+Vector3.UP*1.46
			var nearest := Geometry3D.get_closest_point_to_segment(face,point,aim)
			if face.distance_to(nearest)<.33: score -= 2.
		if score>best:
			best = score
			position = point
	_target = Transform3D(Basis.IDENTITY,position).looking_at(aim,Vector3.UP)
	_framing = clampf(rad_to_deg(2.*atan((1.06 if mounted else .83)/maxf(.35,aim.distance_to(position)))),25.,57.)
	_eye.global_transform = _from
	_eye.fov = _from_fov


## 行走和交谈共用同一条室内视线。各房间按自己的门槛与墙面收镜。
static func room_point(hall: Node3D, start: Vector3, goal: Vector3) -> Vector3:
	var chamber := hall.has_node("Lodger") and hall.has_node("Solid_Bed")
	var width := 2.93 if chamber else 7.54
	var front: float = hall.get_node("Exit").position.z - .16 if chamber else 6.89
	var back := -2.93 if chamber else -6.89
	var best := start
	for n in range(1,25):
		var p := start.lerp(goal,n/24.)
		if absf(p.x)>width or p.z>front or p.z<back: break
		if not chamber and absf(p.x)>1.89 and p.z< -6.07: break
		best = p
	return best


func _clear(start: Vector3, end: Vector3, speaker: Node3D) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(start,end,1)
	query.exclude = _exclude
	query.collide_with_bodies = true
	var hit := speaker.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty(): return end
	return start.move_toward(end,maxf(.0,start.distance_to(hit.position)-.16))


func restore() -> void:
	_eye.transform = _rest
	_eye.fov = _normal_fov


func release() -> void:
	if _leaving: return
	_leaving = true
	_last_step = Engine.get_physics_frames()
	_elapsed = 0.
	# 告辞时随玩家的镜头支点一起运动，快速转头或切换地点不会把镜头拖回前一个人。
	_from = _eye.transform
	_from_fov = _eye.fov
	_return_base = _rest
	_return_fov = _normal_fov


func _physics_process(_delta: float) -> void:
	# 让常规跟随和射线始终根据玩家的原机位计算，渲染前再混入告辞时的余量。
	if _leaving and not _indoor:
		restore()


func _process(delta: float) -> void:
	_elapsed += minf(delta,.075)
	if not _leaving:
		var t := smoothstep(0.,IN_TIME,_elapsed)
		_eye.global_transform = _from.interpolate_with(_target,t)
		_eye.fov = lerpf(_from_fov,_framing,t)
		return
	if _indoor or Engine.get_physics_frames()!=_last_step:
		_last_step = Engine.get_physics_frames()
		_return_base = _eye.transform
		_return_fov = _eye.fov
	var t := smoothstep(0.,OUT_TIME,_elapsed)
	_eye.transform = _from.interpolate_with(_return_base,t)
	_eye.fov = lerpf(_from_fov,_return_fov,t)
	if t>=1.:
		_eye.transform = _return_base
		_eye.fov = _return_fov
		_eye.remove_child(self)
		queue_free()
