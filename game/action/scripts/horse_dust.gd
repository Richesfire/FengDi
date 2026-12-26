extends MultiMeshInstance3D
## 扬尘留在落蹄处。只给玩家坐骑分配一批面片，按四蹄各自的抬起、着地触发。
const River := preload("res://scripts/terrain/river_surface.gd")
const CAPACITY := 32
const TERRAIN_LAYER := 1 << 28

class Puff:
	var point: Vector3
	var drift: Vector3
	var age := 0.0
	var duration := 0.0
	var diameter := 0.0
	var opacity := 0.0

var _cloud: Array[Puff] = []
var _next := 0
var _horse: CharacterBody3D
var _probe := PhysicsRayQueryParameters3D.new()
var _rng := RandomNumberGenerator.new()
static var _grain: QuadMesh


static func _soft_quad() -> QuadMesh:
	if _grain:
		return _grain
	var texture := Image.create(64,64,false,Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.frequency = .082
	for y in 64:
		for x in 64:
			var r := Vector2(x-31.5,y-31.5).length() / 31.5
			var grain := noise.get_noise_2d(x,y)
			var a := (1.0 - smoothstep(.04,.99,r + grain*.28)) * (1.0 - smoothstep(.84,1.0,r))
			texture.set_pixel(x,y,Color(1,1,1,a * (.67 + .33*grain)))
	texture.generate_mipmaps()
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.billboard_keep_scale = true
	material.vertex_color_use_as_albedo = true
	material.proximity_fade_enabled = true
	material.proximity_fade_distance = .28
	material.albedo_texture = ImageTexture.create_from_image(texture)
	_grain = QuadMesh.new()
	_grain.material = material
	return _grain


func bind(body: CharacterBody3D) -> void:
	_horse = body
	_probe.exclude = [body.get_rid()]
	_probe.collision_mask = body.collision_mask
	name = "HoofDust"
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = _soft_quad()
	multimesh.instance_count = CAPACITY
	multimesh.visible_instance_count = 0
	for j in CAPACITY:
		_cloud.append(Puff.new())
	body.add_child(self)


func impact(point: Vector3, force: float) -> void:
	_probe.from = point + Vector3.UP * .24
	_probe.to = point - Vector3.UP * .20
	var hit := get_world_3d().direct_space_state.intersect_ray(_probe)
	if hit.is_empty() or hit.normal.y < .7 or not hit.collider is StaticBody3D:
		return
	var ground: StaticBody3D = hit.collider
	if ground.collision_layer & TERRAIN_LAYER:
		# 流式地形使用相对地区原点的高度。海面、河面和门洞石板不扬土。
		var stream := ground.get_parent()
		if not "terrain" in stream or not is_instance_valid(stream.terrain):
			return
		var p: Vector3 = hit.position - stream.terrain.global_position
		var ll: Vector2 = stream.terrain.lonlat_of(p.x,p.z)
		if p.y <= .1 or stream.terrain.on_gate_pavement(ll.x,ll.y) or p.y <= River.level(ll.x,ll.y)+.1:
			return
	elif not ground.is_in_group(&"earthen_ground"):
		return
	var forward := -_horse.global_basis.z
	var scatter := _horse.global_basis.x
	for i in (4 if force >= .72 else 2):
		var puff := _cloud[_next]
		_next = (_next + 1) % CAPACITY
		puff.point = hit.position + Vector3.UP * .037 + scatter * _rng.randf_range(-.065,.065)
		puff.drift = scatter * _rng.randf_range(-.67,.67) + Vector3.UP * _rng.randf_range(.24,.59)
		puff.drift += forward * _rng.randf_range(-1.39,.30)
		puff.age = 0.0
		puff.duration = _rng.randf_range(.32,.52) * (.75 + .45*force)
		puff.diameter = _rng.randf_range(.36,.63) * (.6 + .68*force)
		puff.opacity = _rng.randf_range(.20,.33) * force


func advance(dt: float) -> void:
	var count := 0
	for puff in _cloud:
		if puff.age >= puff.duration:
			continue
		puff.age += dt
		var u := minf(1.0,puff.age/puff.duration)
		puff.point += puff.drift * (dt * (1.0-u*.66))
		var size := puff.diameter * (.23 + 1.1*sqrt(u))
		var alpha := puff.opacity * (1.0 - smoothstep(.05,1.0,u))
		multimesh.set_instance_transform(count,Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*size),puff.point))
		multimesh.set_instance_color(count,Color(.49,.36,.22,alpha))
		count += 1
	multimesh.visible_instance_count = count
