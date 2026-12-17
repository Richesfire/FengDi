extends Node3D
## 只有附近的实物占用场景节点。原地存双精度经纬度，回到此地时重新投向当前地表。
const Campaign := preload("res://scripts/world/world_campaign.gd")
const Rig := preload("res://action/scripts/carry_rig.gd")
const Outfit := preload("res://scripts/world/world_outfit.gd")
const REACH := 2.3
const VISIBLE_RANGE := 16.0
const MAX_SHOWN := 32
var models := {}
var _game: Campaign
var _hero: CharacterBody3D
var _terrain: Node3D
var _height: Callable
var _delay := 0.0
var _revision := -1
var _loaded: RefCounted
var _last := Vector2.INF
var _hint := ""
var _next := 0


func setup(game: Campaign, hero: CharacterBody3D, terrain: Node3D, height: Callable) -> void:
	_game = game
	_hero = hero
	_terrain = terrain
	_height = height


func _scale_x() -> float:
	return 111320.0 * cos(deg_to_rad(_terrain.center_lat))


func _longitude(point: Vector3) -> float:
	return wrapf(_terrain.center_lon + (point.x - _terrain.global_position.x) / _scale_x(), -180.0, 180.0)


func _latitude(point: Vector3) -> float:
	return _terrain.center_lat - (point.z - _terrain.global_position.z) / 110540.0


func _world_point(row: Dictionary) -> Vector2:
	return Vector2(_terrain.global_position.x + wrapf(row.lon - _terrain.center_lon, -180.0, 180.0) * _scale_x(),
			_terrain.global_position.z + (_terrain.center_lat - row.lat) * 110540.0)


func _facing() -> Vector3:
	var camera: Camera3D = _hero.camera_3d
	var f := -camera.global_basis.z if camera != null else -_hero.global_basis.z
	f.y = 0.0
	return f.normalized() if f.length_squared() > .001 else Vector3.FORWARD


func _clear_line(p: Vector3) -> bool:
	var from := _hero.global_position + Vector3.UP * 1.12
	var ray := PhysicsRayQueryParameters3D.create(from, p + Vector3.UP * .16, 1, [_hero.get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func release(id: String, on_body: bool) -> Dictionary:
	var f := _facing()
	var side := f.cross(Vector3.UP)
	if _loaded != _game.ground:
		_refresh()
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
		if step < 9 and _occupied(p):
			continue
		var result := _game.drop_piece(id, on_body, _longitude(p), _latitude(p))
		if result.ok:
			_next = (index + 1) % 9
			_refresh()
		return result
	return {"ok": false, "message": "脚边没有合适的落点，请移至平地"}


func _occupied(p: Vector3) -> bool:
	for item: Node3D in models.values():
		if item.global_position.distance_squared_to(p) < .32 * .32:
			return true
	return false


func clear_prompt() -> void:
	if _hint != "" and is_instance_valid(_hero) and _hero.world_interact_hint == _hint:
		_hero.world_interact_hint = ""
	_hint = ""


func reset() -> void:
	clear_prompt()
	for item: Node3D in models.values():
		item.queue_free()
	models.clear()
	_revision = -1
	_delay = 0.0
	_next = 0


func target() -> int:
	if not is_visible_in_tree() or _game.active_battle or _hero.riding or _hero.world_ui_blocked \
			or not _hero.is_processing_input() or not _hero.kit_ready() or _hero.lmb_held or _hero.is_holding_cam:
		return 0
	var best := INF
	var choice := 0
	var f := _facing()
	for key: int in models:
		if not _game.ground.pieces.has(key):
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


func collect(key: int) -> Dictionary:
	if key == 0 or key != target():
		return {"ok":false, "message":"再靠近一些"}
	var result := _game.collect_piece(key)
	if result.ok:
		clear_prompt()
		_refresh()
	return result


func tick(delta: float, allow: bool) -> void:
	if _game.ground.pieces.is_empty() and models.is_empty():
		clear_prompt()
		return
	_delay -= delta
	if _loaded != _game.ground or _revision != _game.ground.revision or _delay <= 0.0:
		_refresh()
	var key := target() if allow else 0
	if key == 0:
		clear_prompt()
		return
	var row: Dictionary = _game.ground.pieces[key]
	var title: String = _game.gear.table.get_item(row.id).name
	if Rig.Profile.kind(row.id) == "arrows":
		title = "箭袋（余 %d 支）" % row.left
	_hint = "F · 捡回 " + title
	_hero.world_interact_hint = _hint


func _refresh() -> void:
	var stock := _game.ground
	if _loaded != stock:
		reset()
	_loaded = stock
	_delay = .22
	var p := _hero.global_position
	var here := Vector2(p.x, p.z)
	if _revision == stock.revision and _last.distance_squared_to(here) < .25:
		return
	_revision = stock.revision
	_last = here
	var near := {}
	for key: int in stock.nearby(_longitude(p), _latitude(p)):
		var at := _world_point(stock.pieces[key])
		if at.distance_squared_to(here) <= VISIBLE_RANGE * VISIBLE_RANGE:
			near[key] = at
	if near.size() > MAX_SHOWN:
		var order := near.keys()
		order.sort_custom(func(a, b): return here.distance_squared_to(near[a]) < here.distance_squared_to(near[b]))
		for i in range(MAX_SHOWN, order.size()):
			near.erase(order[i])
	for key in models.keys():
		if not near.has(key):
			models[key].queue_free()
			models.erase(key)
	for key: int in near:
		if not models.has(key):
			var item := _make(stock.pieces[key].id)
			if item == null:
				continue
			add_child(item)
			models[key] = item
		_ground(models[key], near[key], key)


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
static func _make(id: String) -> Node3D:
	var view: Node3D
	var kind := Rig.Profile.kind(id)
	if kind != "":
		view = Rig._make(id)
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
	if box.size.z < box.size.y and box.size.z < box.size.x:
		rot = Basis(Vector3.RIGHT, -PI * .5)
	elif box.size.x < box.size.y:
		rot = Basis(Vector3.BACK, PI * .5)
	box = Transform3D(rot, Vector3.ZERO) * box
	var root := Node3D.new()
	root.name = "Drop_" + id
	root.add_child(view)
	view.transform = Transform3D(rot, Vector3(-box.get_center().x, -box.position.y, -box.get_center().z)) * view.transform
	return root
