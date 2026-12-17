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
const CHEST := "UpperChest"
const BELT := "Hips"
const HAND := "RightHand"
const ARM := "LeftUpperArm"
static var _meshes := {}
var _sk: Skeleton3D
var _sockets := {}
var parts := {}
var fetched: Node3D
var _transfer := {}
var _pack := []
var _place := "waist"


func setup(sk: Skeleton3D) -> void:
	_sk = sk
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
		var path := "res://assets/carry/" + id + ".res"
		if ResourceLoader.exists(path):
			_meshes[id] = load(path)
		else:
			_meshes[id] = IAS_OFF if Profile.kind(id) == "shield" else IAS_SIDE
	return _meshes[id]


static func _make(id: String) -> Node3D:
	if Profile.kind(id) == "back" and not ResourceLoader.exists("res://assets/carry/" + id + ".res"):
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
	if not parts.has(id) or not BOW_BODIES.has(id):
		return
	var body := parts[id] as MeshInstance3D
	if amount <= 0.0:
		body.mesh = mesh_for(id)
		for child in body.get_children():
			child.visible = false
		fetched.transform = Transform3D.IDENTITY
		return
	body.mesh = BOW_BODIES[id]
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


func _frame(bone: String, point: Vector3, axis: Vector3, normal := Vector3.UP) -> Transform3D:
	var x := axis.normalized()
	var z := x.cross(normal).normalized()
	var rest := _sk.get_bone_global_rest(_sk.find_bone(bone))
	return rest.affine_inverse() * Transform3D(Basis(x, z.cross(x), z), point)


func _rest(key: String, n: int) -> Array:
	var gap := float(n) * 0.05
	match key:
		"side":
			return [BELT, _frame(BELT, Vector3(0.21 + gap, 1.103, 0.16), Vector3(0.085, -0.53, -0.84))]
		"back":
			return [CHEST, _frame(CHEST, Vector3(-0.115 - gap, 1.79, -0.225 - gap), Vector3(0.55, -0.83, -0.09))]
		"shield":
			var next_to_pack := _place == "back" and _pack.any(func(id): return Profile.kind(id) == "arrows")
			return [CHEST, _frame(CHEST, Vector3(0.080 if next_to_pack else 0.0, 1.202, -0.297 - gap if next_to_pack else -0.252 - gap), Vector3.RIGHT)]
		"arrows":
			if _place == "back":
				return [CHEST, _frame(CHEST, Vector3(-0.245 - gap, 1.273, -0.255 - gap), Vector3(0.283, 0.956, 0.068))]
			return [BELT, _frame(BELT, Vector3(-0.224 - gap, 0.716, -0.135), Vector3(0.015, 0.91, -0.41))]
		"bow":
			return [CHEST, _frame(CHEST, Vector3(0.12 + gap, 1.285, -0.365 - gap), Vector3(-0.60, 0.799, 0))]
		_:
			return [CHEST, _frame(CHEST, Vector3(-0.105 - gap, 1.12, -0.224 - gap), Vector3(-0.46, 0.887, 0.0))]


func _set_part(id: String, socket: String, xf: Transform3D, blend: bool) -> void:
	var node := parts.get(id) as Node3D
	var parent: BoneAttachment3D = _sockets[socket]
	if node == null:
		node = _make(id)
		node.name = id
		parts[id] = node
		parent.add_child(node)
	elif node.get_parent() != parent:
		if blend:
			_transfer[id] = {"from": (node.get_parent() as Node3D).transform * node.transform, "to": xf, "t": 0.0}
		node.reparent(parent, false)
	node.visible = true
	node.transform = xf
	if not blend:
		_transfer.erase(id)


func present(items: Array, main: String, off: String, place: String, smooth := false) -> void:
	_pack = items.duplicate()
	_place = place
	for id: String in parts.keys():
		if id not in items:
			_transfer.erase(id)
			parts[id].free()
			parts.erase(id)
	var offsets := {}
	for id: String in items:
		var key := Profile.kind(id)
		var n := int(offsets.get(key, 0))
		offsets[key] = n + 1
		if id == main:
			if key == "bow":
				_set_part(id, "LeftHand", Transform3D.IDENTITY, smooth)
			else:
				_set_part(id, HAND, Transform3D.IDENTITY, false)
		elif id == off:
			_set_part(id, ARM, Transform3D.IDENTITY, smooth)
		else:
			var rest := _rest(key, n)
			_set_part(id, rest[0], rest[1], smooth and key in ["shield","bow"])
	if Profile.kind(main) != "bow":
		fetched.visible = false
	if smooth:
		advance(0.0)


func advance(delta: float) -> void:
	if _transfer.is_empty():
		return
	for id: String in _transfer.keys():
		var motion: Dictionary = _transfer[id]
		var node: Node3D = parts[id]
		var parent := node.get_parent() as Node3D
		motion.t = minf(1.0, motion.t + delta / 0.21)
		var t := smoothstep(0.0, 1.0, motion.t)
		var frame: Transform3D = motion.from.interpolate_with(parent.transform * motion.to, t)
		frame.origin += Vector3(0.28, 0.18, -0.1) * sin(PI * t)
		node.transform = parent.transform.affine_inverse() * frame
		if motion.t >= 1.0:
			node.transform = motion.to
			_transfer.erase(id)


func socket_for(id: String) -> String:
	if not parts.has(id):
		return ""
	var socket := parts[id].get_parent() as BoneAttachment3D
	return socket.bone_name


func reach(id: String) -> float:
	if id == "" or Profile.kind(id) in ["bow","back"]:
		return 0.93
	return mesh_for(id).get_aabb().end.x

