extends SceneTree
## 直接检查六件马甲的蒙皮、悬点与运行时动作，不读写玩家存档。
const Barding := preload("res://action/scripts/horse_barding.gd")
const Drape := preload("res://action/scripts/barding_motion.gd")
const Mount := preload("res://action/scenes/horse.tscn")
const Preview := preload("res://action/assets/models/horse.glb")
var _errors := 0
var _checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, msg: String) -> void:
	_checks += 1
	if not ok:
		_errors += 1
		if _errors < 12:
			print("[马甲摆动] FAIL ", msg)


func _inspect(piece: Drape, rig: Skeleton3D, tier: int) -> void:
	var mesh := piece.mesh
	var id := "ma_bard_t%d" % tier
	_check(mesh.get_surface_count() == 1 and mesh.resource_name == id, id + " 单表面")
	var arrays := mesh.surface_get_arrays(0)
	var tags: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var names := PackedStringArray()
	for i in piece.skin.get_bind_count():
		var name := piece.skin.get_bind_name(i)
		if name.is_empty():
			name = rig.get_bone_name(piece.skin.get_bind_bone(i))
		names.append(name)
	var longest := 0.0
	var regions := {}
	var bad := 0
	var anchored := 0
	for i in tags.size():
		var t := tags[i]
		var key := roundi(t.x)
		if not t.is_finite() or absf(t.x - key) > .001 or absi(key) > 4 or t.y < -.001 or t.y > .8:
			bad += 1
		if t.y < .001:
			anchored += 1
			continue
		regions[key] = true
		longest = maxf(longest, t.y)
		if key == 0:
			bad += 1
		elif absi(key) < 4:
			# 腹帘、掩膊和后帘由背部承托，腿只能碰开下摆。
			for j in 4:
				var k := i*4 + j
				var bone := names[joints[k]]
				if weights[k] > .0001 and not (bone.begins_with("spine") or bone.begins_with("pelvis")):
					bad += 1
	_check(bad == 0 and anchored > 200 and tags.size() == arrays[Mesh.ARRAY_VERTEX].size(), id + " 悬点与权重")
	_check(longest > .1 and absf(longest - float(mesh.get_meta(&"free_length", 0.0))) < .001, id + " 垂长")
	for side: int in [-1, 1]:
		_check(regions.has(side*4) and regions.has(side) == (tier > 1) and regions.has(side*2) == (tier >= 4) \
				and regions.has(side*3) == (tier == 2 or tier >= 4), id + " 左右分片")
	var lods: PackedInt32Array = mesh.get_meta(&"lod_faces", PackedInt32Array())
	var prev: int = arrays[Mesh.ARRAY_INDEX].size() / 3
	_check(lods.size() >= 2, id + " 近远分档")
	for count in lods:
		_check(count > 0 and count < prev, id + " 远处减面")
		prev = count


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(0, 1.5, 4)
	camera.make_current()
	var horse := Mount.instantiate() as CharacterBody3D
	root.add_child(horse)
	horse.set_physics_process(false)
	var rig := horse.get_node("Model/ma/Skeleton3D") as Skeleton3D
	var body := rig.get_node("FD_Ma_LOD0") as MeshInstance3D
	var ap := horse.get_node("Model/AnimationPlayer") as AnimationPlayer
	_check(rig.get_bone_count() == 61 and body.skin.get_bind_count() == 61, "沿用栗马骨架")
	var count := rig.get_child_count()
	var part := Barding.attach(rig, "ma_bard_t1") as Drape
	_check(part != null and part.is_physics_processing() and part.material_override is ShaderMaterial, "近景启用")
	for tier in range(1, 7):
		var changed := Barding.attach(rig, "ma_bard_t%d" % tier) as Drape
		_check(changed == part and rig.get_child_count() == count + 1 and part.skin == body.skin, "换装复用原节点与蒙皮")
		_inspect(part, rig, tier)
	var preview := Preview.instantiate() as Node3D
	root.add_child(preview)
	var still := Barding.attach(preview.get_node("ma/Skeleton3D"), "ma_bard_t6") as Drape
	_check(not still.is_physics_processing() and still.material_override == Barding.material() and still.mesh == part.mesh, "试装静态复用")
	var other := Mount.instantiate() as CharacterBody3D
	root.add_child(other)
	other.set_physics_process(false)
	var second := Barding.attach(other.get_node("Model/ma/Skeleton3D"), "ma_bard_t6") as Drape
	_check(second != part and second.mesh == part.mesh and second.material_override == part.material_override, "两马共享资源")
	# 先用实际调度跑两帧，再逐帧推进真动作，避免测试依赖渲染帧率。
	await physics_frame
	await physics_frame
	await physics_frame
	_check(part._started and part._sampled, "物理帧实际调度")
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var step := 1.0 / 60.0
	var highest := 0.0
	var opening := 0.0
	var unequal := 0.0
	var independent := second._swing
	for clip in [&"walk_start", &"walk", &"quick_start", &"canter_right", &"gallop_right", &"gallop", &"turn_in_place_left", &"jump", &"land", &"rear", &"quick_stop", &"rein_halt"]:
		ap.play(clip, 0.0)
		var frames := maxi(2, floori(ap.current_animation_length / step) - 1)
		for i in frames:
			ap.advance(step)
			if clip == &"gallop":
				horse.position.z -= 12.0 * step
			part._physics_process(step)
			var move := part._swing
			var lift := part._clearance
			highest = maxf(highest, absf(move.y))
			opening = maxf(opening, lift[lift.max_axis_index()])
			unequal = maxf(unequal, absf(lift.x - lift.y))
			_check(move.is_finite() and move.length() < .42 and lift.is_finite() and lift[lift.max_axis_index()] <= .246, "动作有限且限幅 " + clip)
	_check(highest > .027 and opening > .035 and unequal > .02, "真实步态有惯性并分左右让腿")
	_check(second._swing == independent, "互不串动")
	ap.play(&"idle", 0.0)
	ap.advance(0.0)
	for rate in [30, 60, 120]:
		var dt := 1.0 / float(rate)
		horse.position = Vector3.ZERO
		part._reset()
		for j in rate:
			horse.position.z -= 10.0 * dt
			part._physics_process(dt)
		var before := part._swing.y
		var rebound := 0.0
		for j in rate * 2:
			part._physics_process(dt)
			rebound = maxf(rebound, part._swing.y)
		_check(before < -.025 and rebound > .01 and absf(part._swing.y) < .003, "急停回摆并收稳 %d Hz" % rate)
	var saved := part._swing
	horse.position.z += 3.0
	part._physics_process(step)
	_check(part._swing == Vector4.ZERO and part._clearance == Vector4.ZERO and part._velocity == Vector3.ZERO, "瞬移清空")
	part._physics_process(step)
	horse.position.z += .20
	part._physics_process(step)
	_check(part._swing != saved, "近景恢复")
	if DisplayServer.get_name() != "headless":
		_check(part.get_instance_shader_parameter(&"drape") == part._swing and second.get_instance_shader_parameter(&"drape") == independent, "每匹马独立着色参数")
	camera.position.z = 60.0
	part._physics_process(step)
	_check(not part._started and part._swing == Vector4.ZERO and part._skip >= 5, "远处停止")
	camera.position.z = 4.0
	for j in 11:
		part._physics_process(step)
	_check(part._sampled, "回到近景启用")
	horse.hide()
	part._physics_process(step)
	_check(not part._started, "隐藏停摆")
	horse.show()
	part._physics_process(step)
	ap.pause()
	part._physics_process(step)
	_check(not part._started, "暂停停摆")
	_check(Barding.attach(rig, "") == null and rig.get_child_count() == count, "卸甲清理")
	_check(Barding.attach(rig, "no_such_item") == null and rig.get_child_count() == count, "无效物品无残留")
	print("[马甲摆动] 六件 / ", _checks, " 项，后帘最大摆角 %.1f°，最大让腿 %.1f°，左右差 %.1f°，失败 %d" % [rad_to_deg(highest), rad_to_deg(opening), rad_to_deg(unequal), _errors])
	print("[马甲摆动] ", "PASS" if not _errors else "FAIL")
	quit(1 if _errors else 0)
