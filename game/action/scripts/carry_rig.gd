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
var _transfer := {}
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
	var offset := Vector3.ZERO
	var style := Profile.pole_style(id)
	if style in ["polearm", "lance"]:
		# 这两份模型的握柄有离轴量，按杆芯对准；戟刃朝外侧，平行于背甲。
		offset = Vector3(0, -.002971, .032113)
	# 按实物尾端定高度，避免不同握点让长枪高出木矛一截。戟尾略高于矛尾。
	var drop := .225
	if family == "pole":
		var tail := mesh_for(id).get_aabb().position.x
		drop = (center.y - (.54 if style == "polearm" else .27)) / axis.y + tail
	var seat := _frame(CHEST, center - axis * drop, axis, Vector3.FORWARD)
	return seat.translated_local(-offset)


func _rest(id: String, key: String, n: int, count: int) -> Array:
	var gap := float(n) * 0.05
	match key:
		"side":
			return [BELT, _frame(BELT, Vector3(0.21 + gap, 1.103, 0.16), Vector3(0.085, -0.53, -0.84))]
		"back", "pole", "throw":
			return [CHEST, _shaft(id, n, count)]
		"shield":
			var seat: Transform3D = SHIELD_CLIP.get_meta("seat")
			return [CHEST, seat.translated_local(Vector3(0, 0, -n * .066))]
		"arrows":
			if _place == "back":
				return [CHEST, _frame(CHEST, Vector3(-.252 - gap, 1.273, -.214), Vector3(0.283, 0.956, 0.068))]
			return [BELT, _frame(BELT, Vector3(-0.224 - gap, 0.716, -0.135), Vector3(0.015, 0.91, -0.41))]
		"bow":
			return [CHEST, _frame(CHEST, Vector3(0.12 + gap, 1.285, -.242 - gap), Vector3(-0.60, 0.799, 0))]
		_:
			return [CHEST, Transform3D.IDENTITY]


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
	_place = place
	for id: String in parts.keys():
		if id not in items:
			_transfer.erase(id)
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
		if id == main:
			if key == "bow":
				_set_part(id, "LeftHand", Transform3D.IDENTITY, smooth)
			else:
				_set_part(id, HAND, Transform3D.IDENTITY, false)
		elif id == off:
			_set_part(id, ARM, Transform3D.IDENTITY, false)
		else:
			var rest := _rest(id, key, n, shafts.size())
			_set_part(id, rest[0], rest[1], smooth and key == "bow")
	# 20 骨主角沿用取物帧切换握姿。演武人物由分指骨骼驱动。
	var body := _sk.get_node_or_null("Body") as MeshInstance3D
	if body and body.get_blend_shape_count() > 0:
		var left := body.find_blend_shape_by_name("GripLeft")
		var right := body.find_blend_shape_by_name("GripRight")
		var kind := Profile.kind(main)
		var both := kind == "back" or (kind == "pole" and not Profile.accepts_shield(main))
		if left >= 0:
			body.set_blend_shape_value(left, 1.0 if both or kind == "bow" or off != "" else 0.0)
		if right >= 0:
			body.set_blend_shape_value(right, 1.0 if main != "" and kind != "bow" else 0.0)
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

