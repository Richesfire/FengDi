extends RefCounted
## 大城随玩家脚下的街区切换精模和碰撞。坊墙和院门共用形状，远景保留屋顶与巷墙。
const TILE := 120.0
const RANGE := 2
var _boxes := {}
var _tiles := {}
var _bodies := {}
var _draws := {}
var _center := Vector2i(1000000,1000000)
var _root: Node3D
var _pos := Vector2.ZERO
var total := 0
var active := 0


func setup(root: Node3D, center: Vector2) -> void:
	_root = root
	_pos = center


func _cell(p: Vector3) -> Vector2i:
	var xy := Vector2(p.x,p.z)-_pos
	return Vector2i((xy/TILE).round())


func add_box(at: Vector3, size: Vector3, angle: float) -> void:
	var id := _cell(at)
	# 尺寸只量化到毫米，避免同一段墙因方向和浮点舍入生成重复形状。
	var key := Vector3i((size*1000.).round())
	if not _boxes.has(key):
		var box := BoxShape3D.new()
		box.size = size
		_boxes[key] = box
	var chunk: Array = _tiles.get_or_add(id,[])
	chunk.append([_boxes[key],Transform3D(Basis(Vector3.UP,angle),at)])
	total += 1


func add_batch(instance: MultiMeshInstance3D, full: Mesh, distant: Mesh, center: Vector3) -> void:
	var tile := _cell(center)
	var items: Array = _draws.get_or_add(tile,[])
	items.append([instance,full,distant])


func _clear(id: Vector2i) -> void:
	if _bodies.has(id):
		for body: StaticBody3D in _bodies[id]:
			body.collision_layer = 0
			body.queue_free()
		_bodies.erase(id)
		active -= _tiles[id].size()
	for pair: Array in _draws.get(id,[]):
		pair[0].multimesh.mesh = pair[2]
		pair[0].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _fill(id: Vector2i) -> void:
	if _tiles.has(id):
		var shapes: Array = _tiles[id]
		var bodies: Array[StaticBody3D] = []
		# 同一个静态体上的本地形状共用宽相位。留小组以免超长形状数组重算过慢。
		for first in range(0,shapes.size(),64):
			var body := StaticBody3D.new()
			body.name = "StreetBlock%d_%d_%d"%[id.x,id.y,first]
			for i in range(first,mini(first+64,shapes.size())):
				var pair: Array = shapes[i]
				var owner := body.create_shape_owner(body)
				body.shape_owner_set_transform(owner,pair[1])
				body.shape_owner_add_shape(owner,pair[0])
			_root.add_child(body)
			bodies.append(body)
		_bodies[id] = bodies
		active += shapes.size()
	for pair: Array in _draws.get(id,[]):
		pair[0].multimesh.mesh = pair[1]
		pair[0].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func update(player: Vector2) -> void:
	var next := Vector2i(((player-_pos)/TILE).round())
	if next==_center:
		return
	var old := _center
	_center = next
	for x in range(-RANGE,RANGE+1):
		for y in range(-RANGE,RANGE+1):
			var offset := Vector2i(x,y)
			var was := old+offset
			var now := next+offset
			if maxi(absi(was.x-next.x),absi(was.y-next.y))>RANGE:
				_clear(was)
			if maxi(absi(now.x-old.x),absi(now.y-old.y))>RANGE:
				_fill(now)
