extends Node3D
## 招募场景只借用动作骨架。编队、移动、交谈及出城由外层管理。
const CHARACTER := preload("res://action/assets/models/character.glb")
const BASE_MOTIONS := preload("res://action/animations/ias_refined.res")
const CLOTH := [
	[Color("90734e"), Color("74816e"), Color("877057")],
	[Color("596e74"), Color("556c5a"), Color("6b6455")],
	[Color("475567"), Color("4a6067"), Color("5e5148")],
	[Color("673935"), Color("3d485c"), Color("503b43")],
]
const HAIR := Color("271f1d")
const LEATHER := Color("432f25")
const TROUSERS := Color("4e4840")
const STEPS := 16

# 每种衣色只生成一次。原始蒙皮、动画及玩家材质均不修改。
static var _looks: Dictionary = {}
var _animation: AnimationPlayer
var _body: MeshInstance3D
var _source: Mesh
var _turn: Tween
var _at_rest := Vector3.ZERO

func setup(tier: int, variation: int) -> void:
	if _animation == null:
		var model := CHARACTER.instantiate() as Node3D
		add_child(model)
		_body = model.get_node("ren/Skeleton3D/Body")
		_source = _body.mesh
		_animation = model.get_node("AnimationPlayer")
		var library := AnimationLibrary.new()
		library.add_animation(&"idle", BASE_MOTIONS.get_animation("idle_empty"))
		library.add_animation(&"run", _animation.get_animation(&"run_forward_empty"))
		if _animation.has_animation(&"walk_forward_empty"):
			library.add_animation(&"walk",_animation.get_animation(&"walk_forward_empty"))
		_animation.remove_animation_library(&"")
		_animation.add_animation_library(&"", library)
	var rank := clampi(tier, 1, 4)
	var tint := posmod(variation, 3)
	var key := rank * 3 + tint
	if not _looks.has(key):
		_looks[key] = _dress(_source, _body.skin, rank, tint)
	_body.mesh = _looks[key]
	scale = Vector3.ONE * (0.923 + 0.009 * posmod(variation, 5))
	_animation.play(&"idle")
	_animation.seek(BASE_MOTIONS.get_animation("idle_empty").length * posmod(variation, 97) / 97.0, true)

## 交谈才启动这段动作。沿用人物步行动画的换重心拍点，短转一步，背身时交替两步。
func turn_for_talk(direction: Vector3) -> void:
	if direction.slide(Vector3.UP).length_squared()<.001: return
	_stop_turn()
	if _at_rest==Vector3.ZERO: _at_rest = global_basis.z.normalized()
	var angle := wrapf(atan2(direction.x,direction.z)-global_rotation.y,-PI,PI)
	if absf(angle)<.025: return
	var length := clampf(.19+absf(angle)*.175,.23,.76)
	if absf(angle)>.48 and _animation.has_animation(&"walk"):
		var beats := 1 if absf(angle)<1.65 else 2
		var half := _animation.get_animation(&"walk").length*.5
		_animation.play(&"walk",.13,clampf(half*beats/length,.8,1.95))
		_animation.seek(half if angle<0 else 0.,true)
	_turn = create_tween()
	_turn.tween_property(self,"rotation:y",rotation.y+angle,length).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_turn.tween_callback(_settle_turn)


func end_talk() -> void:
	if _at_rest==Vector3.ZERO: return
	if _animation.current_animation!=&"run":
		turn_for_talk(_at_rest)
	_at_rest = Vector3.ZERO


func _settle_turn() -> void:
	if _animation.current_animation==&"walk": _animation.play(&"idle",.18)
	_turn = null


func _stop_turn() -> void:
	if _turn:
		_turn.kill()
		_settle_turn()


func face_toward(direction: Vector3) -> void:
	_stop_turn()
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() > 0.000001:
		look_at(global_position + flat.normalized(), Vector3.UP, true)

func set_running(value: bool) -> void:
	_stop_turn()
	var clip := &"run" if value else &"idle"
	if _animation != null and _animation.current_animation != clip:
		_animation.play(clip, 0.14)

func stride(speed: float) -> void:
	if _turn and speed<.1: return
	var clip := &"idle" if speed<.1 else &"walk" if speed<2.55 and _animation.has_animation(&"walk") else &"run"
	if _animation.current_animation!=clip:
		_animation.play(clip,.19)
	_animation.speed_scale = 1. if clip==&"idle" else clampf(speed/(1.55 if clip==&"walk" else 4.7),.52,1.6)


static func _dress(source: Mesh, binds: Skin, rank: int, tint: int, hat := false, coat := false) -> ArrayMesh:
	var cloth: Color = CLOTH[rank - 1][tint]
	var skin: Color = [Color("bc875f"), Color("ce9a71"), Color("b7805b")][tint]
	var trim := Color("b08c51") if rank >= 3 else cloth.darkened(0.32)
	var data := source.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var colors := PackedColorArray()
	var smooth: Dictionary[Vector3, Vector3] = {}
	# 硬边会拆分顶点。按位置合并法线后再加厚衣料，避免关节处开缝。
	for i in points.size():
		var p := points[i]
		smooth[p] = smooth.get(p, Vector3.ZERO) + normals[i]
	for i in points.size():
		var p := points[i]
		var arm := p.y > 0.8 and absf(p.x) > 0.245
		var color := cloth
		if p.y > 1.59:
			color = HAIR if p.y > 1.79 or (p.z < -0.04 and p.y > 1.68) else skin
		elif arm and p.y < 0.975:
			color = skin
		elif arm and p.y < 1.085:
			color = LEATHER
		elif p.y < 0.43:
			color = LEATHER
		elif not arm and p.y < 0.89:
			color = TROUSERS
		if color == cloth or color == TROUSERS:
			points[i] += smooth[p].normalized() * 0.017
		colors.append(color)
	data[Mesh.ARRAY_COLOR] = colors
	data[Mesh.ARRAY_VERTEX] = points
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.94
	var dressed := ArrayMesh.new()
	dressed.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	dressed.surface_set_material(0, material)

	# 附件全部放在同一个蒙皮表面，生成后无需逐帧挂接骨骼。
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(material)
	var hips := _binding(binds, &"Hips")
	var head := _binding(binds, &"Head")
	var chest := _binding(binds, &"Chest")
	var top := _binding(binds, &"UpperChest")
	# 衣摆、腰封与扣饰。每一圈依次为高度、横半径、纵半径和前后偏移。
	var legs := Vector2i(_binding(binds, &"LeftUpperLeg"), _binding(binds, &"RightUpperLeg"))
	var edge := Vector4(0.79, 0.237, 0.194, -0.039)
	var seam := Vector4(0.935, 0.213, 0.174, -0.043)
	_band(st, hips, cloth, seam, Vector4(1.06, 0.176, 0.164, -0.035))
	_band(st, hips, cloth, edge, seam, legs)
	_band(st, hips, trim, Vector4(0.765, 0.24, 0.196, -0.039), edge, legs)
	_band(st, hips, LEATHER, Vector4(1.013, 0.194, 0.175, -0.036), Vector4(1.093, 0.18, 0.17, -0.036))
	_strip(st, hips, Color("bb9655"), Vector3(0, 1.03, 0.143), Vector3(0, 1.078, 0.143), 0.066)
	# 交领延伸至腰间。前片沿胸部贴合。
	if not coat:
		_strip(st, top, trim, Vector3(-0.086, 1.568, 0.038), Vector3(0.006, 1.435, 0.118), 0.042)
		_strip(st, top, trim, Vector3(0.086, 1.568, 0.038), Vector3(0, 1.435, 0.125), 0.048)
		_strip(st, chest, trim, Vector3(0, 1.435, 0.125), Vector3(-0.088, 1.26, 0.133), 0.048)
		_strip(st, chest, trim, Vector3(-0.088, 1.26, 0.133), Vector3(-0.14, 1.147, 0.028), 0.046)
	# 束发、头巾与髻。
	if not hat:
		_band(st, head, HAIR, Vector4(1.762, 0.094, 0.12, -0.005), Vector4(1.84, 0.087, 0.097, -0.006))
		_band(st, head, HAIR, Vector4(1.84, 0.087, 0.097, -0.006), Vector4(1.879, 0.005, 0.005, -0.014))
		_band(st, head, cloth.darkened(0.22), Vector4(1.765, 0.102, 0.127, -0.005), Vector4(1.818, 0.097, 0.12, -0.005))
		_band(st, head, trim, Vector4(1.81, 0.098, 0.123, -0.005), Vector4(1.819, 0.098, 0.121, -0.005))
		_band(st, head, HAIR, Vector4(1.85, 0.042, 0.038, -0.03), Vector4(1.912, 0.049, 0.046, -0.03))
		_band(st, head, HAIR, Vector4(1.912, 0.049, 0.046, -0.03), Vector4(1.928, 0, 0, -0.03))
		_band(st, head, trim, Vector4(1.865, 0.045, 0.044, -0.03), Vector4(1.878, 0.047, 0.046, -0.03))
	for side in [-1.0, 1.0]:
		_strip(st, head, HAIR, Vector3(0.015 * side, 1.733, 0.108), Vector3(0.055 * side, 1.739, 0.097), 0.009)
		_strip(st, head, HAIR, Vector3(0.02 * side, 1.718, 0.106), Vector3(0.048 * side, 1.721, 0.1), 0.006)
	_strip(st, head, Color("753a2e"), Vector3(-0.018, 1.665, 0.099), Vector3(0.018, 1.665, 0.099), 0.006)
	st.generate_normals()
	st.commit(dressed)
	return dressed

static func _binding(binds: Skin, bone_name: StringName) -> int:
	for i in binds.get_bind_count():
		if binds.get_bind_name(i) == bone_name:
			return i
	return 0

static func _band(st: SurfaceTool, bone: int, color: Color, low: Vector4, high: Vector4, legs := Vector2i.ZERO) -> void:
	for i in STEPS:
		var a := TAU * i / STEPS
		var b := TAU * (i + 1) / STEPS
		_quad(st, bone, color, _point(low, a), _point(high, a), _point(high, b), _point(low, b), legs)

static func _point(row: Vector4, angle: float) -> Vector3:
	return Vector3(row.y * sin(angle), row.x, row.w + row.z * cos(angle))

static func _strip(st: SurfaceTool, bone: int, color: Color, a: Vector3, b: Vector3, width: float) -> void:
	var offset := Vector3(b.y - a.y, a.x - b.x, 0).normalized() * width * 0.5
	_quad(st, bone, color, a - offset, b - offset, b + offset, a + offset)

static func _quad(st: SurfaceTool, bone: int, color: Color, a: Vector3, b: Vector3, c: Vector3, d: Vector3, legs := Vector2i.ZERO) -> void:
	st.set_color(color)
	st.set_bones(PackedInt32Array([bone, legs.x, legs.y, 0]))
	st.set_weights(PackedFloat32Array([1.0, 0.0, 0.0, 0.0]))
	for point in [a, b, c, a, c, d]:
		if legs != Vector2i.ZERO:
			# 腰间随髋，衣摆两侧随大腿，前后中央柔和过渡。
			var swing := 0.84 * (1.0 - smoothstep(0.765, 0.935, point.y))
			var left := swing * smoothstep(-0.10, 0.10, point.x)
			st.set_weights(PackedFloat32Array([1.0 - swing, left, swing - left, 0.0]))
		st.add_vertex(point)
