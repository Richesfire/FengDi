extends RefCounted
## 行囊和实景共用的挂件。实物只生成一份，切换时移到目标骨骼。
const Flight := preload("res://action/scripts/carry_flight.gd")
const Shield := preload("res://action/scripts/shield_trace.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
const IAS_SIDE := preload("res://action/animations/ias_side.res")
const IAS_OFF := preload("res://action/animations/ias_off.res")
const LONG := preload("res://action/scenes/weapon.tscn")
const ARROW := preload("res://action/animations/fd_arrow.res")
const STRING := preload("res://action/animations/fd_string.res")
# 新弓的局部 +X 指向上弭。箭杆搭在食指上方，向弓把侧边让出把芯、绕绳和箭杆半径。
const ARROW_PASS := Vector3(.050, 0, -.026)
const BOW_BODIES := {
	"w_bow_t1": preload("res://action/animations/fd_bow_t1.res"),
	"w_bow_t2": preload("res://action/animations/fd_bow_t2.res"),
	"w_bow_t3": preload("res://action/animations/fd_bow_t3.res")
}
const SHIELD_CLIP: Animation = preload("res://action/animations/switch_shield.res")
const CASE := preload("res://assets/carry/javelin_case.res")
const REAR_TIES := preload("res://assets/carry/quiver_rear_ties.res")
const SIDE_TIES := preload("res://assets/carry/quiver_side_ties.res")
const CHEST := "UpperChest"
const BELT := "Hips"
const HAND := "RightHand"
const ARM := "LeftUpperArm"
static var _meshes := {}
var _sk: Skeleton3D
var _sockets := {}
var parts := {}
# 每格一只袋。同款共用一根可转交给手的矛，其余按袋合批，绝不按物品编号覆盖第二袋。
var bags: Array = []
var cases: Array[MeshInstance3D] = []
var _carried := []
var _first := {}
var fetched: Node3D
var _seats := {}
var _grip_targets := {}
var free_hands := Vector2.ONE
var _reins := Vector2.ZERO
var _body: MeshInstance3D
var _place := "waist"
var _quiver_id := ""
var _off := ""
var _owner: CharacterBody3D
var _guard: Shield
var transferring_main := false
# IAS 的 MCH · 掌内定位.L 在 LeftHand 骨空间的位置（米）。
const LEFT_PALM := Vector3(0, -0.00297127, 0.0321129)
var _pole_grip: Node3D
var _pole: Node3D
var _pole_axis := Vector3.ZERO
var _sword: Node3D
var _home_grip := Transform3D.IDENTITY
var _blade_root: Node3D
var _blade_rest := Transform3D.IDENTITY


func _guard_changed(raised: bool) -> void:
	if is_instance_valid(_guard):
		_guard.collision_layer = 0
		_guard.queue_free()
		_guard = null
	if raised and _off != "" and parts.has(_off):
		_guard = Shield.new()
		_guard.attach(_owner, parts[_off])


func setup(sk: Skeleton3D, actor: CharacterBody3D = null) -> void:
	_owner = actor
	if actor:
		actor.melee.guard_changed.connect(_guard_changed)
	_sk = sk
	# 动画只控制这个局部变换。实物仍挂在右手，背挂和拔取时不受轨道干扰。
	_pole_grip = Node3D.new()
	_pole_grip.name = "PoleGrip"
	_sk.add_child(_pole_grip)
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


## 持械与收拔末帧都从同一份挂点读取，背挂和腰挂保持独立。
static func in_hand(id: String) -> Transform3D:
	var library: AnimationLibrary = preload("res://action/animations/ias_refined.res")
	var grips: Dictionary = library.get_meta(&"grip_offsets", {})
	var model := Profile.model(id)
	if id.is_empty() or grips.has(model):
		return grips.get(model, Transform3D.IDENTITY)
	# 同一动作可配不同外形。源模型指定沿用哪一份 IAS 校准及该模型自身的掌内偏移。
	var prop := mesh_for(id)
	var base: Transform3D = grips.get(prop.get_meta(&"grip_source", model), Transform3D.IDENTITY)
	return base.translated_local(prop.get_meta(&"grip_adjust", Vector3.ZERO))


static func mesh_for(id: String) -> ArrayMesh:
	if not _meshes.has(id):
		var path := "res://assets/carry/" + Profile.model(id) + ".res"
		if ResourceLoader.exists(path):
			_meshes[id] = load(path)
		else:
			_meshes[id] = IAS_OFF if Profile.kind(id) == "shield" else IAS_SIDE
	return _meshes[id]


## 新箭袋内嵌与袋里羽色、箭镞一致的单支箭。旧袋和无箭时仍用原通用箭。
static func missile_for(id: String) -> ArrayMesh:
	if id.is_empty() or Profile.kind(id) != "arrows":
		return ARROW
	return mesh_for(id).get_meta(&"missile", ARROW) as ArrayMesh


func select_missile(id: String) -> void:
	_quiver_id = id
	if fetched:
		(fetched as MeshInstance3D).mesh = missile_for(id)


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
	if not parts.has(id) or Profile.kind(id) != "bow":
		return
	var rest := mesh_for(id)
	var frame: ArrayMesh = rest.get_meta(&"frame") if rest.has_meta(&"frame") else BOW_BODIES.get(Profile.model(id))
	if not frame:
		return
	var body := parts[id] as MeshInstance3D
	var arrow_pass := ARROW_PASS if rest.has_meta(&"nocks") else Vector3.ZERO
	if amount <= 0.0:
		body.mesh = rest
		for child in body.get_children():
			child.visible = false
		if fetched.visible:
			var right := _sk.get_bone_global_pose(_sockets[HAND].bone_idx)
			var left := _sk.get_bone_global_pose(_sockets["LeftHand"].bone_idx)
			_nock(right.affine_inverse() * (left * (body.transform * arrow_pass)))
		else:
			fetched.transform = Transform3D.IDENTITY
		return
	body.mesh = frame
	while body.get_child_count() < 2:
		var line := MeshInstance3D.new()
		line.mesh = STRING
		line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(line)
	# 用本次骨骼求值的结果。BoneAttachment3D 此时仍可能保留上一帧的挂点。
	var palm := _sk.get_bone_global_pose(_sockets[HAND].bone_idx)
	var bow := _sk.get_bone_global_pose(_sockets["LeftHand"].bone_idx) * body.transform
	var nocks: PackedVector3Array = rest.get_meta(&"nocks", PackedVector3Array())
	var middle := (nocks[0] + nocks[1]) * .5 if nocks.size() == 2 else Vector3.ZERO
	var end := middle.lerp(bow.affine_inverse() * palm.origin, amount)
	for i in 2:
		var line := body.get_child(i) as MeshInstance3D
		line.visible = true
		var start := nocks[i] if nocks.size() == 2 else Vector3.RIGHT * (body.mesh.get_aabb().end.x if i == 0 else body.mesh.get_aabb().position.x)
		var axis := end - start
		var basis := Basis(Quaternion(Vector3.RIGHT, axis.normalized()))
		basis.x *= axis.length()
		line.transform = Transform3D(basis, start)
	_nock(palm.affine_inverse() * (bow * arrow_pass))


func _nock(direction: Vector3) -> void:
	if direction.length_squared() > 0.0001:
		fetched.transform = Transform3D(Basis(Quaternion(Vector3.RIGHT, direction.normalized())), Vector3.ZERO)


## 骨架空间米数。右手捏在袋口上方，箭尾留在指间外侧。
func _nock_gap() -> float:
	return 0.21


func arrow_grip(id: String) -> Vector3:
	var seat := seat_for(id)
	return seat * (Vector3.RIGHT * mesh_for(id).get_aabb().end.x) - seat.basis.x.normalized() * _nock_gap()


func guide_arrow(id: String, palm: Transform3D, seconds: float) -> void:
	var shaft := -seat_for(id).basis.x.normalized()
	var front := _sk.get_bone_global_pose(_sockets["LeftHand"].bone_idx).origin
	var aim := palm.origin.direction_to(front)
	var chest: int = _sockets[CHEST].bone_idx
	var turn := _sk.get_bone_global_pose(chest).basis * _sk.get_bone_global_rest(chest).basis.inverse()
	# 先沿袋口拔出，再在右胯外侧转向，不让箭尖从身后扫过腰腹。
	var clear := turn * Vector3(0.28, -0.92, -0.21)
	var guide := turn * Vector3(0.48, -0.22, 0.84)
	var axis := shaft.slerp(clear.normalized(), smoothstep(0.035, 0.205, seconds))
	axis = axis.slerp(guide.normalized(), smoothstep(0.125, 0.305, seconds))
	axis = axis.slerp(aim, smoothstep(0.255, 0.56, seconds))
	var local := (palm.basis.inverse() * axis).normalized()
	var gap := _nock_gap() * (1.0 - smoothstep(0.105, 0.48, seconds))
	fetched.transform = Transform3D(Basis(Quaternion(Vector3.RIGHT, local)), -local * gap)


## 横弩未上弦时弦在弓臂两端之间。装填过程中先拉弦、后放矢。
func crossbow(id: String, loaded: bool, progress := 0.0) -> void:
	if not parts.has(id) or Profile.kind(id) != "crossbow":
		return
	var rest := mesh_for(id)
	if not rest.has_meta(&"frame") and Profile.model(id) != "w_crossbow_t1":
		return
	var body := parts[id] as MeshInstance3D
	body.mesh = rest.get_meta(&"frame", preload("res://action/animations/fd_crossbow_frame.res"))
	while body.get_child_count() < 3:
		var part := MeshInstance3D.new()
		part.mesh = STRING if body.get_child_count() < 2 else ARROW
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(part)
	var tension := 1.0 if loaded else smoothstep(0.22, 0.53, progress)
	var nocks: PackedVector3Array = rest.get_meta(&"nocks", PackedVector3Array())
	var middle := (nocks[0] + nocks[1]) * .5 if nocks.size() == 2 else Vector3(.315, 0, .099)
	var latch := middle.lerp(Vector3(.008, 0, .099), tension)
	for side in 2:
		var line := body.get_child(side) as MeshInstance3D
		var start := nocks[side] if nocks.size() == 2 else Vector3(0.315, -0.451 if side == 0 else 0.451, 0.094)
		var axis := latch - start
		var q := Basis(Quaternion(Vector3.RIGHT, axis.normalized()))
		q.x *= axis.length()
		line.transform = Transform3D(q, start)
	var bolt := body.get_child(2) as MeshInstance3D
	bolt.visible = loaded or progress > 0.81
	bolt.mesh = (fetched as MeshInstance3D).mesh
	bolt.scale = Vector3(Flight.length_scale(bolt.mesh, "crossbow"), 1, 1)
	bolt.position = Flight.bolt_offset(bolt.mesh)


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
		"back", "pole":
			return [CHEST, _shaft(id, n, count)]
		"throw":
			return [CHEST, _first[id]]
		"shield":
			var seat: Transform3D = SHIELD_CLIP.get_meta("seat")
			return [CHEST, seat.translated_local(Vector3(0, 0, -n * .066))]
		"arrows":
			# 以袋口铜箍为锚。两种挂法都固定在腰带，多袋分别占用腰侧和后腰。
			var scale_ := Vector3.ONE * .80
			var rim := mesh_for(id).get_aabb().size.x * (.32 / 1.10) * scale_.x
			var rear := (_place == "rear") != (n % 2 == 1)
			var slant := Vector3(-.954, .283, .077) if rear else Vector3(-.396, .297, .879)
			var hip := Vector3(-.158, 1.018, -.19) if rear else Vector3(-.224, 1.005, -.053)
			hip += Vector3(-.035, -.106, -.022) * floorf(n * .5)
			slant = slant.normalized()
			return [BELT, _frame(BELT, hip - slant * rim, slant).scaled_local(scale_)]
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


## 袋口是局部原点。矛尾落在袋底，五支矛尖略错开。超大自定义容量限制外观实例数。
static func packed_spear(model: Mesh, index: int) -> Transform3D:
	var a := float(index-1) * TAU / 6.0
	var ring := 0.0 if index == 0 else 1.0
	var pitch := Vector3(1.0, ring*.012*sin(a), ring*.022*cos(a)).normalized()
	var start := Vector3(-1.233 + [0.032,0.0,.047,.018,.063,.013,.043][index%7],
			ring*.024*sin(a),ring*.029*cos(a))
	return Transform3D(Basis(Quaternion(Vector3.RIGHT,pitch)), start - pitch * model.get_aabb().position.x)


static func fill_case(node: MeshInstance3D, model: Mesh, left: int, reserve_one: bool) -> void:
	var start := 1 if reserve_one else 0
	var count := maxi(0,mini(left,7)-start)
	var bundle := node.get_node_or_null("Reserve") as MultiMeshInstance3D
	if count == 0:
		if bundle:
			bundle.hide()
		return
	if bundle == null:
		bundle = MultiMeshInstance3D.new()
		bundle.name = "Reserve"
		bundle.multimesh = MultiMesh.new()
		bundle.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		bundle.multimesh.instance_count = 7
		node.add_child(bundle)
	var group := bundle.multimesh
	group.mesh = model
	group.visible_instance_count = count
	for j in count:
		group.set_instance_transform(j,packed_spear(model,j+start))
	bundle.show()


func _pack_cases(items: Array) -> void:
	var rows := []
	for id: String in items:
		if Profile.kind(id) == "throw":
			var i := rows.size()
			var left := int(bags[i].left) if i<bags.size() and bags[i].id==id else Profile.capacity(id)
			rows.append({"id":id,"left":left})
	if rows == _carried:
		return
	_carried = rows
	_first.clear()
	while cases.size() > rows.size():
		cases.pop_back().free()
	var axis := Vector3(-.184,.982,-.024).normalized()
	var lateral := Vector3(axis.y,-axis.x,0).normalized()
	for i in rows.size():
		var id: String = rows[i].id
		if i>=cases.size():
			var pouch := MeshInstance3D.new()
			pouch.mesh = CASE
			pouch.name = "JavelinCase%d" % (i+1)
			_sockets[CHEST].add_child(pouch)
			cases.append(pouch)
		var node := cases[i]
		var center := Vector3(-.167,1.532,-.244) + lateral*(.143*i)
		node.transform = _frame(CHEST,center,axis,Vector3.FORWARD)
		var first := not _first.has(id)
		var model := mesh_for(id)
		if first:
			_first[id] = node.transform * packed_spear(model,0)
		fill_case(node,model,rows[i].left,first)


func _ties(id: String, n: int) -> void:
	var node: Node3D = parts[id]
	var straps := node.get_node_or_null("BeltTies") as MeshInstance3D
	if straps == null:
		straps = MeshInstance3D.new()
		straps.name = "BeltTies"
		node.add_child(straps)
	var rear := (_place == "rear") != (n % 2 == 1)
	straps.mesh = REAR_TIES if rear else SIDE_TIES
	straps.position = Vector3.RIGHT * mesh_for(id).get_aabb().size.x * (.32 / 1.10)
	straps.scale = Vector3(1.25,1.25,-1.25 if rear else 1.25)


func present(items: Array, main: String, off: String, place: String, smooth := false) -> void:
	_place = place
	# 战役会显式指定所选箭袋，野战和演武只带一种。移除末袋后恢复通用箭。
	if _quiver_id.is_empty() or _quiver_id not in items:
		var arrows := ""
		for item: String in items:
			if Profile.kind(item) == "arrows":
				arrows = item
				break
		if _quiver_id != arrows:
			select_missile(arrows)
	_pack_cases(items)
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
		elif Profile.kind(id) in ["back", "pole"]:
			shafts.append(id)
	var offsets := {}
	var shown := {}
	for id: String in items:
		var key := Profile.kind(id)
		if key == "throw":
			if shown.has(id):
				continue
			shown[id] = true
		var n := shafts.find(id)
		if n < 0:
			n = int(offsets.get(key, 0))
			offsets[key] = n + 1
		var rest := _rest(id, key, n, shafts.size())
		_seats[id] = [_sk.find_bone(rest[0]), rest[1]]
		if id == main:
			_set_part(id, "LeftHand" if key == "bow" else HAND, in_hand(id))
		elif id == off:
			_set_part(id, ARM, in_hand(id))
		else:
			_set_part(id, rest[0], rest[1])
		if key == "arrows":
			_ties(id, n)
		if key == "crossbow":
			crossbow(id, false)
	_pole = parts.get(main) if main != "" and Profile.style(main, off != "") == "pole" else null
	if _pole:
		_pole_axis = _shaft_offset(main)
		if not _sk.skeleton_updated.is_connected(sync_pole):
			_sk.skeleton_updated.connect(sync_pole)
		sync_pole()
	elif _sk.skeleton_updated.is_connected(sync_pole):
		_sk.skeleton_updated.disconnect(sync_pole)
	_sword = parts.get(main) if main != "" and Profile.style(main, off != "") == "back" else null
	if _sword:
		_home_grip = in_hand(main)
		if not _sk.skeleton_updated.is_connected(_align_sword):
			_sk.skeleton_updated.connect(_align_sword)
	elif _sk.skeleton_updated.is_connected(_align_sword):
		_sk.skeleton_updated.disconnect(_align_sword)
	if off != _off:
		_off = off
		if _owner and (_guard != null or _owner.melee.phase == "guard"):
			_guard_changed(_owner.melee.phase == "guard")
	var kind := Profile.kind(main)
	var both := Profile.style(main, off != "") in ["back", "polearm", "lance", "crossbow"]
	free_hands.x = 0.0 if both or kind == "bow" or off != "" else 1.0
	free_hands.y = 0.0 if main != "" and kind != "bow" else 1.0
	_reins = Vector2.ZERO
	_set_grip("GripLeft", free_hands.x == 0.0, smooth)
	_set_grip("GripRight", free_hands.y == 0.0, smooth)
	if kind != "bow":
		fetched.visible = false


## 收拔过渡也要接到当前动作的握位，否则交接最后一帧会沿杆跳回静态挂点。
func held_grip(id: String) -> Transform3D:
	if _pole and parts.get(id) == _pole:
		return _pole_grip.transform.translated_local(-_pole_axis)
	return in_hand(id)


func sync_pole() -> void:
	if transferring_main or not is_instance_valid(_pole):
		return
	_pole.transform = _pole_grip.transform.translated_local(-_pole_axis)
	if is_instance_valid(_blade_root):
		_blade_root.transform = _pole.transform * _blade_rest


## 与 IAS 的「双手对线」一致，右掌定握点，剑柄负 X 指向左掌。
## 只读本帧的最终骨骼，避免用上一帧挂点或把调整累加到下一帧。
func _align_sword() -> void:
	if transferring_main or not is_instance_valid(_sword):
		return
	var right := _sk.get_bone_global_pose(_sockets[HAND].bone_idx)
	var left := _sk.get_bone_global_pose(_sockets["LeftHand"].bone_idx)
	var axis := _home_grip.origin - right.affine_inverse() * (left * LEFT_PALM)
	var grip := _home_grip
	# 实战受击或混合步态时双手可能分离，此时平滑退回右手挂点，避免翻剑。
	var span := axis.length()
	if span > 0.06 and span < 0.18:
		var direction := axis / span
		var angle := grip.basis.x.angle_to(direction)
		var weight := smoothstep(0.06, 0.09, span) * (1.0 - smoothstep(0.125, 0.18, span))
		weight *= 1.0 - smoothstep(0.15, 0.35, angle)
		if weight > 0.0:
			var axis_turn := grip.basis.x.cross(direction)
			if axis_turn.length_squared() > 1e-14:
				grip.basis = Basis(axis_turn.normalized(), angle * weight) * grip.basis
	_sword.transform = grip
	if is_instance_valid(_blade_root):
		_blade_root.transform = grip * _blade_rest


func hold_reins(weight: Vector2) -> void:
	# 武器、盾和取箭始终优先。仅合拢牵缰的空手，放缰后还原对应手型。
	var goal := free_hands * weight
	if goal == _reins or not _body:
		return
	for i in 2:
		if goal[i] == _reins[i] or free_hands[i] == 0.0:
			continue
		var idx := _body.find_blend_shape_by_name("GripLeft" if i == 0 else "GripRight")
		if idx >= 0:
			_grip_targets.erase(idx)
			_body.set_blend_shape_value(idx, goal[i] * .91)
	_reins = goal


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
	# 碰撞与可见剑共用同一手内变换。换回其他武器时恢复原场景轴向。
	if is_instance_valid(_blade_root):
		_blade_root.transform = _blade_rest
		_blade_root = null
	var hand := Profile.style(id, off != "")
	if hand in ["side", "back", "pole", "lance", "polearm"] and parts.has(id):
		_blade_root = area.get_parent() as Node3D
		_blade_rest = _blade_root.transform
		_blade_root.transform = held_grip(id) * _blade_rest
	var hit := area.get_node("WeaponHitbox") as CollisionShape3D
	var shape := hit.shape as CapsuleShape3D
	var length := reach(id)
	shape.height = maxf(2.0 * shape.radius, length - 0.052)
	hit.position.z = (length + 0.052) * 0.5
	area.set("weapon_type", hand if hand in ["pole", "lance", "polearm"] else ("onehand" if hand == "side" else "greatsword"))
	area.set("visual_reach", length)
	area.set("_has_prev_xform", false)
