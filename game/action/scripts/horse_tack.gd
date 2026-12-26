extends MeshInstance3D
## 辔头和鞍垫使用马体的蒙皮。两根缰绳取骨骼修改后的扣位和握点，随控缰动作张弛。
const TACK := preload("res://assets/actors/ma_tack.res")
const Surface := preload("res://scripts/world/actor_surface.gd")
const SEGMENTS := 14
# 六套马甲共用坐骑 12 的笼头。下列两点位于 head 骨局部空间的左右鼻革扣。
const ARMORED_BIT := [Vector3(.112,.46,-.045), Vector3(-.112,.46,-.045)]
var _horse: CharacterBody3D
var _sk: Skeleton3D
var _rider_sk: Skeleton3D
var _bit := PackedVector3Array()
var _buckle := PackedVector3Array([Vector3.ZERO,Vector3.ZERO])
var _palm := PackedVector3Array([Vector3.ZERO,Vector3.ZERO])
var _hands := PackedInt32Array()
var _neck := Vector3.ZERO
var _collar := 0.0
var _head: int
var _base: int
var _pad: MeshInstance3D
var _bridle: MeshInstance3D
var _ribbon := ImmediateMesh.new()
var _pending := false


func _item(id: String) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	var body := _sk.get_node("FD_Ma_LOD0") as MeshInstance3D
	item.name = id
	item.mesh = TACK.get_item_mesh(TACK.find_item_by_name(id))
	item.skeleton = ^".."
	item.skin = body.skin
	item.custom_aabb = body.custom_aabb
	Surface.tack(item)
	_sk.add_child(item)
	return item


func bind(horse: CharacterBody3D, sk: Skeleton3D) -> void:
	_horse = horse
	_sk = sk
	name = "Reins"
	mesh = _ribbon
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var leather := StandardMaterial3D.new()
	leather.albedo_color = Color("502a18")
	leather.roughness = .71
	leather.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = leather
	horse.add_child(self)
	_head = sk.find_bone("head")
	_base = sk.find_bone("neck.001")
	_bridle = _item("bridle")
	_pad = _item("pad")
	_bit.append(_bridle.mesh.get_meta("left"))
	_bit.append(_bridle.mesh.get_meta("right"))
	sk.skeleton_updated.connect(_follow_head)
	_set_visible(false)


func _set_visible(show_tack: bool) -> void:
	visible = show_tack
	_bridle.visible = show_tack and _horse._barding_id.is_empty()
	_pad.visible = _bridle.visible
	# 披甲时缰绳须绕过辟领，缰尾松手后搭在领缘。裸马和只有胸革的轻装仍走原来的弧线。
	match _horse._barding_id:
		"ma_bard_t2": _collar = .036
		"ma_bard_t3", "ma_bard_t4": _collar = .069
		"ma_bard_t5", "ma_bard_t6": _collar = .078
		_: _collar = 0.0


func seat(sk: Skeleton3D) -> void:
	if sk == _rider_sk and (sk != null or not visible):
		return
	if is_instance_valid(_rider_sk) and _rider_sk.skeleton_updated.is_connected(_follow_hands):
		_rider_sk.skeleton_updated.disconnect(_follow_hands)
	_rider_sk = sk
	_set_visible(sk != null)
	if sk:
		_hands = PackedInt32Array([sk.find_bone("LeftHand"),sk.find_bone("RightHand")])
		sk.skeleton_updated.connect(_follow_hands)
		_follow_head()
		_follow_hands()


func barding_changed() -> void:
	_set_visible(visible)
	_follow_head()


func _follow_head() -> void:
	if not visible:
		return
	var model := global_transform.affine_inverse() * _sk.global_transform
	var head := model * _sk.get_bone_global_pose(_head)
	for i in 2:
		_buckle[i] = head * (_bit[i] if _bridle.visible else ARMORED_BIT[i])
	_neck = model * _sk.get_bone_global_pose(_base).origin


func _follow_hands() -> void:
	if not visible or not is_instance_valid(_rider_sk):
		return
	var model := global_transform.affine_inverse() * _rider_sk.global_transform
	for i in 2:
		var hand := model * _rider_sk.get_bone_global_pose(_hands[i])
		_palm[i] = hand * Vector3(0,-.003,.032)
	if not _pending:
		_pending = true
		_draw_reins.call_deferred()


func _draw_reins() -> void:
	_pending = false
	if not visible or not is_instance_valid(_horse.rider) or not is_inside_tree():
		return
	var hold: Vector2 = _horse.rider._seat_modifier.rein_weight()
	var pull := clampf(-_horse._reins.effort, 0.0, 1.0)
	var fast := smoothstep(_horse.walk_speed,_horse.gallop_speed,_horse.speed)
	_ribbon.clear_surfaces()
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var first := _buckle[i]
		# 双手持械时缰带搭在鬐甲两侧，避免被挥出的兵器拉长。
		var loose := _neck + Vector3(side*(.122 + 1.44 * _collar), .22 + .47 * _collar, .12)
		var end := loose.lerp(_palm[i],hold[i])
		var inside: float = _horse.rein_direction() * side
		var drop := clampf(.202 - .088*fast - .135*pull - .075*inside, .025, .30)
		var curve := Vector3(side*.123, -drop, .035)
		# 在后半段外绕。两端的位移为零，鼻革扣与持缰掌心保持不动。
		var around := side * _collar * lerpf(.55, 1.0, hold[i])
		_ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		for j in SEGMENTS + 1:
			var t := float(j) / SEGMENTS
			var arch := 4.0*t*(1.0-t)
			var offset := curve + Vector3.RIGHT * (around * (.28 + 1.12*t))
			var point := first.lerp(end,t) + offset * arch
			var tangent := (end - first + offset * (4.0 - 8.0*t) + Vector3.RIGHT * (around * 1.12 * arch)).normalized()
			var edge := tangent.cross(Vector3(side,.16,.09)).normalized() * .009
			_ribbon.surface_set_normal(edge.cross(tangent).normalized())
			_ribbon.surface_add_vertex(point - edge)
			_ribbon.surface_add_vertex(point + edge)
		_ribbon.surface_end()
