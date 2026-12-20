extends RefCounted
## 行囊和实景共用的挂件。实物只生成一份，切换时移到目标骨骼。
const Profile := preload("res://action/scripts/carry_profile.gd")
const IAS_SIDE := preload("res://action/animations/ias_side.res")
const IAS_OFF := preload("res://action/animations/ias_off.res")
const LONG := preload("res://action/scenes/weapon.tscn")
const ARROW := preload("res://action/animations/fd_arrow.res")
const STRING := preload("res://action/animations/fd_string.res")
const BOW_BODIES := {
	"w_bow_t1": preload("res://action/animations/fd_bow_t1.res"),
	"w_bow_t2": preload("res://action/animations/fd_bow_t2.res"),
	"w_bow_t3": preload("res://action/animations/fd_bow_t3.res")
}
const SHIELD_CLIP: Animation = preload("res://action/animations/switch_shield.res")
const CHEST := "UpperChest"
const BELT := "Hips"
const HAND := "RightHand"
const ARM := "LeftUpperArm"
static var _meshes := {}
var _sk: Skeleton3D
var _sockets := {}
var parts := {}
var fetched: Node3D
var _seats := {}
var _grip_targets := {}
var _body: MeshInstance3D
var _place := "waist"


func setup(sk: Skeleton3D) -> void:
	_sk = sk
	_body = _sk.get_node_or_null("Body") as MeshInstance3D
	for key: String in [HAND, "LeftHand", ARM, CHEST, BELT]:
		var socket := BoneAttachment3D.new()
		socket.name = "Carry" + key
		_sk.add_child(socket)
		socket.bone_name = key
		_sockets[key] = socket
	fetched = MeshInstance3D.new()
	fetched.name = "FetchedArrow"
	(fetched as MeshInstance3D).mesh = ARROW
	_sockets[HAND].add_child(fetched)
	fetched.visible = false


static func mesh_for(id: String) -> ArrayMesh:
	if not _meshes.has(id):
		var path := "res://assets/carry/" + Profile.model(id) + ".res"
		if ResourceLoader.exists(path):
			_meshes[id] = load(path)
		else:
			_meshes[id] = IAS_OFF if Profile.kind(id) == "shield" else IAS_SIDE
	return _meshes[id]


static func _make(id: String) -> Node3D:
	if Profile.kind(id) == "back" and not ResourceLoader.exists("res://assets/carry/" + Profile.model(id) + ".res"):
		var holder := Node3D.new()
		var src := LONG.instantiate()
		var area := src.get_node("WeaponArea") as Node3D
		for child in area.get_children():
			if child is MeshInstance3D:
				var part := child.duplicate() as MeshInstance3D
				holder.add_child(part)
				part.transform = src.transform * area.transform * child.transform
		src.free()
		return holder
	var view := MeshInstance3D.new()
	view.mesh = mesh_for(id)
	return view


func hand(left := false) -> Vector3:
	return (_sockets["LeftHand" if left else HAND] as Node3D).global_position


func draw_string(id: String, amount: float) -> void:
	if not parts.has(id) or not BOW_BODIES.has(Profile.model(id)):
		return
	var body := parts[id] as MeshInstance3D
	if amount <= 0.0:
		body.mesh = mesh_for(id)
		for child in body.get_children():
			child.visible = false
		fetched.transform = Transform3D.IDENTITY
		return
	body.mesh = BOW_BODIES[Profile.model(id)]
	while body.get_child_count() < 2:
		var line := MeshInstance3D.new()
		line.mesh = STRING
		line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(line)
	var end := body.to_local(hand()) * amount
	for i in 2:
		var line := body.get_child(i) as MeshInstance3D
		line.visible = true
		var start := Vector3.RIGHT * (body.mesh.get_aabb().end.x if i == 0 else body.mesh.get_aabb().position.x)
		var axis := end - start
		var basis := Basis(Quaternion(Vector3.RIGHT, axis.normalized()))
		basis.x *= axis.length()
		line.transform = Transform3D(basis, start)
	var direction := (_sockets[HAND] as Node3D).to_local(body.global_position)
	if direction.length_squared() > 0.0001:
		fetched.basis = Basis(Quaternion(Vector3.RIGHT, direction.normalized()))


## 横弩未上弦时弦在弓臂两端之间。装填过程中先拉弦、后放矢。
func crossbow(id: String, loaded: bool, progress := 0.0) -> void:
	if not parts.has(id) or Profile.model(id) != "w_crossbow_t1":
		return
	var body := parts[id] as MeshInstance3D
	body.mesh = preload("res://action/animations/fd_crossbow_frame.res")
	while body.get_child_count() < 3:
		var part := MeshInstance3D.new()
		part.mesh = STRING if body.get_child_count() < 2 else ARROW
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(part)
	var tension := 1.0 if loaded else smoothstep(0.22, 0.53, progress)
	var latch := Vector3(lerpf(0.315, 0.008, tension), 0, 0.099)
	for side in 2:
		var line := body.get_child(side) as MeshInstance3D
		var start := Vector3(0.315, -0.451 if side == 0 else 0.451, 0.094)
		var axis := latch - start
		var q := Basis(Quaternion(Vector3.RIGHT, axis.normalized()))
		q.x *= axis.length()
		line.transform = Transform3D(q, start)
	var bolt := body.get_child(2) as MeshInstance3D
	bolt.visible = loaded or progress > 0.81
	bolt.scale = Vector3(0.515 / ARROW.get_aabb().size.x, 1, 1)
	bolt.position = Vector3(0.008 - ARROW.get_aabb().position.x * bolt.scale.x, 0, 0.10)


func _frame(bone: String, point: Vector3, axis: Vector3, normal := Vector3.UP) -> Transform3D:
	var x := axis.normalized()
	var z := x.cross(normal).normalized()
	var rest := _sk.get_bone_global_rest(_sk.find_bone(bone))
	return rest.affine_inverse() * Transform3D(Basis(x, z.cross(x), z), point)


## 以背心为基准，沿同一斜线横向排开，不按件数向背后堆深度。
func _shaft(id: String, n: int, count: int) -> Transform3D:
	var armor := _sk.get_node_or_null("Wear_身") as MeshInstance3D
	var plated := armor and armor.visible and armor.mesh != null and armor.mesh.resource_name != "qin_body_t1"
	var axis := Vector3(-.415, .909, -.046).normalized()
	var across := Vector3(axis.y, -axis.x, 0).normalized()
	var center := Vector3(-.025, 1.342, -.198 if plated else -.176)
	center += across * ((float(n) - .5 * (count - 1)) * .054)
	var family := Profile.kind(id)
	if family == "back":
		return _frame(CHEST, center + axis * .41, -axis)
	var style := Profile.pole_style(id)
	# 按实物尾端定高度，避免不同握点让长枪高出木矛一截。戟尾略高于矛尾。
	var drop := .225
	if family == "pole":
		var tail := mesh_for(id).get_aabb().position.x
		drop = (center.y - (.54 if style == "polearm" else .27)) / axis.y + tail
	var seat := _frame(CHEST, center - axis * drop, axis, Vector3.FORWARD)
	return seat.translated_local(-_shaft_offset(id))


func _shaft_offset(id: String) -> Vector3:
	# 戟和长枪的模型原点偏离杆芯。背挂和手滑向握柄时沿同一根轴计算。
	return Vector3(0, -.002971, .032113) if Profile.model(id) in ["w_polearm_t1", "w_lance_t1"] else Vector3.ZERO


func _rest(id: String, key: String, n: int, count: int) -> Array:
	var gap := float(n) * 0.05
	match key:
		"side":
			return [BELT, _frame(BELT, Vector3(0.21 + gap, 1.103, 0.16), Vector3(0.085, -0.53, -0.84), Vector3.DOWN)]
		"back", "pole", "throw":
			return [CHEST, _shaft(id, n, count)]
		"shield":
			var seat: Transform3D = SHIELD_CLIP.get_meta("seat")
			return [CHEST, seat.translated_local(Vector3(0, 0, -n * .066))]
		"arrows":
			if _place == "back":
				return [CHEST, _frame(CHEST, Vector3(-.252 - gap, 1.273, -.214), Vector3(0.283, 0.956, 0.068))]
			return [BELT, _frame(BELT, Vector3(-0.224 - gap, 0.716, -0.135), Vector3(0.015, 0.91, -0.41))]
		"crossbow":
			return [CHEST, _frame(CHEST, Vector3(0.0, 1.205, -.286 - gap), Vector3(-.39, .92, 0), Vector3.FORWARD)]
		"bow":
			return [CHEST, _frame(CHEST, Vector3(0.12 + gap, 1.285, -.242 - gap), Vector3(-0.60, 0.799, 0), Vector3.DOWN)]
		_:
			return [CHEST, Transform3D.IDENTITY]


## 交接以本帧的骨架为准。BoneAttachment3D 到 skeleton_updated 才同步，直接读它会落后一帧。
func seat_for(id: String) -> Transform3D:
	var seat: Array = _seats[id]
	return _sk.get_bone_global_pose(seat[0]) * seat[1]


func grip_for(id: String) -> Vector3:
	if Profile.kind(id) not in ["pole", "throw"]:
		return Vector3.ZERO
	var seat: Array = _seats[id]
	var rest: Transform3D = _sk.get_bone_global_rest(seat[0]) * seat[1]
	var center := _shaft_offset(id)
	# 先握住齐肩处的杆芯，再沿杆滑到出招握点。不能把戟尾当作肩上的把手。
	var along := (1.71 - (rest * center).y) / rest.basis.x.y
	return center + Vector3.RIGHT * clampf(along, 0.0, mesh_for(id).get_aabb().end.x - .18)


func _set_part(id: String, socket: String, xf: Transform3D) -> void:
	var node := parts.get(id) as Node3D
	var parent: BoneAttachment3D = _sockets[socket]
	if node == null:
		node = _make(id)
		node.name = id
		parts[id] = node
		parent.add_child(node)
	elif node.get_parent() != parent:
		node.reparent(parent, false)
	node.visible = true
	node.transform = xf


func present(items: Array, main: String, off: String, place: String, smooth := false) -> void:
	_place = place
	for id: String in parts.keys():
		if id not in items:
			_seats.erase(id)
			parts[id].free()
			parts.erase(id)
	var shafts: Array[String] = []
	for id: String in items:
		# 戟刃沿横排负方向伸出，预留最外侧一位，不改滚轮顺序。
		if Profile.pole_style(id) == "polearm":
			shafts.push_front(id)
		elif Profile.kind(id) in ["back", "pole", "throw"]:
			shafts.append(id)
	var offsets := {}
	for id: String in items:
		var key := Profile.kind(id)
		var n := shafts.find(id)
		if n < 0:
			n = int(offsets.get(key, 0))
			offsets[key] = n + 1
		var rest := _rest(id, key, n, shafts.size())
		_seats[id] = [_sk.find_bone(rest[0]), rest[1]]
		if id == main:
			_set_part(id, "LeftHand" if key == "bow" else HAND, Transform3D.IDENTITY)
		elif id == off:
			_set_part(id, ARM, Transform3D.IDENTITY)
		else:
			_set_part(id, rest[0], rest[1])
		if key == "crossbow":
			crossbow(id, false)
	var kind := Profile.kind(main)
	var both := Profile.style(main, off != "") in ["back", "polearm", "lance", "crossbow"]
	_set_grip("GripLeft", both or kind == "bow" or off != "", smooth)
	_set_grip("GripRight", main != "" and kind != "bow", smooth)
	if kind != "bow":
		fetched.visible = false


func _set_grip(key: StringName, closed: bool, smooth: bool) -> void:
	if not _body or _body.get_blend_shape_count() == 0:
		return
	var idx := _body.find_blend_shape_by_name(key)
	if idx < 0:
		return
	var target := 1.0 if closed else 0.0
	if smooth:
		_grip_targets[idx] = target
	else:
		_grip_targets.erase(idx)
		_body.set_blend_shape_value(idx, target)


func advance(delta: float) -> void:
	if _grip_targets.is_empty():
		return
	for idx: int in _grip_targets.keys():
		var goal: float = _grip_targets[idx]
		var value := move_toward(_body.get_blend_shape_value(idx), goal, delta / .085)
		_body.set_blend_shape_value(idx, value)
		if value == goal:
			_grip_targets.erase(idx)


func socket_for(id: String) -> String:
	if not parts.has(id):
		return ""
	var socket := parts[id].get_parent() as BoneAttachment3D
	return socket.bone_name


func reach(id: String) -> float:
	if id == "":
		return 0.26
	if Profile.kind(id) in ["bow", "crossbow"] or (parts.has(id) and not parts[id] is MeshInstance3D):
		return 0.93
	return maxf(0.18, mesh_for(id).get_aabb().end.x)


## WeaponArea 的本地 +Z 与实物的 +X 同向，长度和格挡碰撞必须随模型一起换。
func bind_blade(id: String, off: String, area: Area3D) -> void:
	var hit := area.get_node("WeaponHitbox") as CollisionShape3D
	var shape := hit.shape as CapsuleShape3D
	var length := reach(id)
	shape.height = maxf(2.0 * shape.radius, length - 0.052)
	hit.position.z = (length + 0.052) * 0.5
	var hand := Profile.style(id, off != "")
	area.set("weapon_type", hand if hand in ["pole", "lance", "polearm"] else ("onehand" if hand == "side" else "greatsword"))
	area.set("visual_reach", length)
	area.set("_has_prev_xform", false)
