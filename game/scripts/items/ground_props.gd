extends Node3D
## 战役和校场共用落点、实体外观、距离、朝向和遮挡检查。归属和存档由各自场景处理。
const Rig := preload("res://action/scripts/carry_rig.gd")
const Outfit := preload("res://scripts/world/world_outfit.gd")
const Barding := preload("res://action/scripts/horse_barding.gd")
const Goods := preload("res://assets/carry/qin_goods.res")
const REACH := 2.3
var models := {}
var _hero: CharacterBody3D
var _height: Callable
var _next := 0


func bind_actor(hero: CharacterBody3D, height: Callable) -> void:
	_hero = hero
	_height = height


func _facing() -> Vector3:
	var camera: Camera3D = _hero.camera_3d
	var f := -camera.global_basis.z if camera != null else -_hero.global_basis.z
	f.y = 0.0
	return f.normalized() if f.length_squared() > .001 else Vector3.FORWARD


func _clear_line(p: Vector3) -> bool:
	var from := _hero.global_position + Vector3.UP * 1.12
	var ray := PhysicsRayQueryParameters3D.create(from, p + Vector3.UP * .16, 1, [_hero.get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func landing(reserved: Array[Vector3] = []) -> Vector3:
	var f := _facing()
	var side := f.cross(Vector3.UP)
	# 连续丢弃时在面前扇形散开，遇到墙或陡坎就退回脚边。
	for step in 10:
		var index := (_next + step) % 9
		var lateral := float([0, -1, 1][index % 3]) * .48
		var p := _hero.global_position + f * (.95 + .36 * (index / 3)) + side * lateral
		if step == 9:
			p = _hero.global_position + f * .25
		p.y = _height.call(p.x, p.z)
		if not p.is_finite() or absf(p.y - _hero.global_position.y) > (3.2 if _hero.riding else 1.25) or not _clear_line(p):
			continue
		if step < 9 and (_occupied(p) or reserved.any(func(used: Vector3): return used.distance_squared_to(p) < .32*.32)):
			continue
		_next = (index + 1) % 9
		return p
	return Vector3.INF


func _occupied(p: Vector3) -> bool:
	for item: Node3D in models.values():
		if item.global_position.distance_squared_to(p) < .32 * .32:
			return true
	return false


func nearest(pieces: Dictionary) -> int:
	if not is_visible_in_tree() or _hero.riding or _hero.world_ui_blocked \
			or not _hero.is_processing_input() or not _hero.kit_ready() or _hero.lmb_held or _hero.is_holding_cam:
		return 0
	var best := INF
	var choice := 0
	var f := _facing()
	for key: int in models:
		if not pieces.has(key):
			continue
		var item: Node3D = models[key]
		if not item.visible:
			continue
		var delta := item.global_position - _hero.global_position
		if absf(delta.y) > 1.35:
			continue
		delta.y = 0.0
		var dist := delta.length()
		var look := f.dot(delta.normalized())
		if dist > REACH or (dist > .72 and look < .15):
			continue
		var cost := dist + (1.0 - look) * 1.4
		if cost < best and _clear_line(item.global_position):
			best = cost
			choice = key
	return choice


func display(key: int, id: String, at: Vector2, left := -1) -> void:
	if not models.has(key):
		var item := _make(id,left)
		if item == null:
			return
		add_child(item)
		models[key] = item
	_ground(models[key], at, key)


func _ground(item: Node3D, at: Vector2, key: int) -> void:
	var y: float = _height.call(at.x, at.y)
	var dy_x: float = _height.call(at.x - .23, at.y) - _height.call(at.x + .23, at.y)
	var dy_z: float = _height.call(at.x, at.y - .23) - _height.call(at.x, at.y + .23)
	var n := Vector3(dy_x, .46, dy_z).normalized()
	if not is_finite(y) or not n.is_finite():
		item.hide()
		return
	item.show()
	var along := Vector3.FORWARD.rotated(Vector3.UP, float(key % 13) * .77)
	var x := along.cross(n).normalized()
	item.global_transform = Transform3D(Basis(x, n, x.cross(n)), Vector3(at.x, y + .025, at.y))


## 同一套可编辑武器、衣甲资源平放，复用网格，不为掉落物创建骨骼或碰撞体。
static func _make(id: String, left := -1) -> Node3D:
	var view: Node3D
	var kind := Rig.Profile.kind(id)
	if kind == "throw":
		var bag := MeshInstance3D.new()
		bag.mesh = Rig.CASE
		Rig.fill_case(bag, Rig.mesh_for(id), left if left>=0 else Rig.Profile.capacity(id), false)
		view = bag
	elif kind != "":
		view = Rig._make(id)
	elif id.begins_with("ma_bard_"):
		var barding := MeshInstance3D.new()
		barding.mesh = Barding.piece(id)
		if not barding.mesh:
			barding.free()
			return null
		barding.material_override = Barding.material()
		view = barding
	elif id.begins_with("misc_"):
		var parcel := MeshInstance3D.new()
		var index := Goods.find_item_by_name(id)
		parcel.mesh = Goods.get_item_mesh(index) if index >= 0 else preload("res://assets/carry/parcel_linen.res")
		view = parcel
	else:
		var mesh := Outfit._fitted_piece(id)
		if mesh == null:
			return null
		var piece := MeshInstance3D.new()
		piece.mesh = mesh
		view = piece
	var parts: Array = [view] if view is MeshInstance3D else view.get_children()
	var box := AABB()
	for child: MeshInstance3D in parts:
		var bounds := child.transform * child.mesh.get_aabb()
		box = box.merge(bounds) if box.has_volume() else bounds
	var rot := Basis.IDENTITY
	if id.begins_with("misc_"):
		# 货物有预先摆好的底面，漆罐、水瓠不按最薄轴旋倒。
		rot = Basis.IDENTITY
	elif box.size.z < box.size.y and box.size.z < box.size.x:
		rot = Basis(Vector3.RIGHT, -PI * .5)
	elif box.size.x < box.size.y:
		rot = Basis(Vector3.BACK, PI * .5)
	box = Transform3D(rot, Vector3.ZERO) * box
	var root := Node3D.new()
	root.name = "Drop_" + id
	root.add_child(view)
	view.transform = Transform3D(rot, Vector3(-box.get_center().x, -box.position.y, -box.get_center().z)) * view.transform
	return root
