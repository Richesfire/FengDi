extends RefCounted
## 同一片水共用一组脚印。只记玩家脚下或坐骑蹄下最近一秒的扰动，
## 不依赖镜头、不增加水网查询线程，也不建立额外的物理体。
const Rivers := preload("res://scripts/terrain/river_surface.gd")
const MAX_RINGS := 8
const INTERVAL := 0.15
const LIFE := 1.18

var _material: ShaderMaterial
var _rings := PackedVector4Array()
var _count := 0
var _subject := 0
var _region := -1
var _time := 0.0
var _last := Vector3.ZERO
var _anchor := Vector2.ZERO
var _foot := 1.0


func surface() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = preload("res://shaders/water.gdshader")
		_material.set_shader_parameter("wave_normal", preload("res://shaders/water_ripples.tres"))
		_material.set_shader_parameter("debug_water", OS.get_cmdline_user_args().has("--pinkwater"))
		_rings.resize(MAX_RINGS)
	return _material


func _clear() -> void:
	if _count > 0:
		_material.set_shader_parameter("wake_area", Vector4.ZERO)
	_count = 0
	_subject = 0
	_time = 0.0


func _contact(terrain: Node3D, world: Vector3, riding: bool) -> float:
	var p := world - terrain.global_position
	var ll: Vector2 = terrain.lonlat_of(p.x, p.z)
	var r := Rivers.profile(ll.x, ll.y)
	var depth: float
	if r.y > 0.0 and r.z > -900.0 and r.x <= Rivers.render_half(r.y):
		depth = r.z - p.y
	elif p.y <= 0.08 and terrain.is_sea(ll.x, ll.y):
		depth = -p.y
	else:
		return 0.0
	# 水面下太深时脚步在河床上，不能在数米高的水面上画脚印。
	return smoothstep(-0.08, 0.12, depth) * (1.0 - smoothstep(1.0, 2.0 if riding else 1.6, depth))


func advance(terrain: Node3D, player: Node3D, delta: float) -> void:
	if _material == null:
		return
	if not is_instance_valid(player) or not player is CharacterBody3D or not player.is_inside_tree():
		_clear()
		return
	var mount: Node3D = player.get("mount_horse") if player.get("riding") else null
	var riding := is_instance_valid(mount) and mount.is_inside_tree()
	var body := mount if riding else player
	var point := body.global_position
	var at := Vector2(point.x, point.z)
	var jump_limit := 2.0 + 32.0 * delta
	if _region != terrain.build_seq or body.get_instance_id() != _subject or delta > 0.5 \
			or point.distance_squared_to(_last) > jump_limit * jump_limit:
		_clear()
		_subject = body.get_instance_id()
		_region = terrain.build_seq
		_anchor = at
		_last = point
		return
	_last = point
	_time = minf(_time + delta, 0.5)
	# 保持最旧的在前。静止时只让残余涟漪衰减，退尽后不查询河网也不再上传。
	var old_count := _count
	_count = 0
	for i in old_count:
		var ring := _rings[i]
		ring.z += delta / LIFE
		if ring.z < 1.0:
			_rings[_count] = ring
			_count += 1
	var moved := at - _anchor
	if _time >= INTERVAL and moved.length_squared() > (0.52 if riding else 0.17):
		var contact := _contact(terrain, point, riding)
		if contact > 0.0 and _count < MAX_RINGS:
			var speed := moved.length() / maxf(_time, INTERVAL)
			var power := contact * (0.58 + 0.52 * smoothstep(0.5, 7.5, speed))
			var side := moved.normalized().orthogonal() * _foot
			var centre := at + side * (0.18 if riding else 0.09)
			_rings[_count] = Vector4(centre.x, centre.y, 0.0, power * (1.33 if riding else 1.0))
			_count += 1
			_foot = -_foot
		_anchor = at
		_time = 0.0
	if _count == 0:
		if old_count > 0:
			_material.set_shader_parameter("wake_area", Vector4.ZERO)
		return
	# 只有覆盖整段尾波的包围盒内才进入着色器的短循环。
	var lo := at
	var hi := at
	for i in _count:
		var center := Vector2(_rings[i].x, _rings[i].y)
		lo = lo.min(center)
		hi = hi.max(center)
	var mid := (lo + hi) * 0.5
	var radius := 2.8 + (hi - lo).length() * 0.5
	_material.set_shader_parameter("wake_rings", _rings)
	_material.set_shader_parameter("wake_area", Vector4(mid.x, mid.y, radius * radius, _count))
