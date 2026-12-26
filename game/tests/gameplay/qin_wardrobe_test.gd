extends SceneTree
## 回读装备表、按件网格和缩略图。整套混搭后取实际动作骨姿，防止仅有表格和贴图。
const Outfit := preload("res://scripts/world/world_outfit.gd")
const Hem := preload("res://scripts/items/armor_hem.gd")
const Icons := preload("res://assets/actors/armor_icons.res")
const DATA := "res://data/generated/equipment.json"
const COUNTS := {"头":36, "身":42, "肩":24, "手":24, "腿":24, "内衬":18}
const SLOTS := {"helm":"头", "body":"身", "shoulder":"肩", "arm":"手", "boot":"腿", "cloth":"内衬"}
var failures := 0
var checks := 0
var surfaces := {}
var materials := {}
var hashes: Dictionary = Icons.get_meta("attire_sha256", {})


func _initialize() -> void:
	_run.call_deferred()


func _check(valid: bool, message: String) -> void:
	checks += 1
	if not valid:
		failures += 1
		if failures < 18:
			print("[秦地衣甲] FAIL ", message)


func _piece(id: String) -> void:
	var path := Outfit.QIN_ATTIRE + id + ".res"
	_check(hashes.get(id, "-") == FileAccess.get_sha256(path), "图标与实装分件同源 " + id)
	var mesh := Outfit._fitted_piece(id)
	_check(mesh != null and mesh.get_surface_count() == 1, "每件一个绘制面 " + id)
	if not mesh or mesh.get_surface_count() != 1:
		return
	_check(mesh.resource_name == id and mesh.get_aabb().has_volume(), "资源名和尺寸 " + id)
	var mat := mesh.surface_get_material(0) as StandardMaterial3D
	_check(mat and mat.albedo_texture and mat.normal_texture and mat.roughness_texture and mat.metallic_texture,
			"共用图集和法线 " + id)
	if mat:
		materials[mat] = true
		_check(mat.vertex_color_use_as_albedo == bool(mesh.get_meta("dyed", false)), "仅布料染色 " + id)
	var arrays := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var fingerprint := hash(points)
	_check(not surfaces.has(fingerprint), "独立造型 %s 和 %s" % [id, surfaces.get(fingerprint, "")])
	surfaces[fingerprint] = id
	_check(uv.size() == points.size() and bones.size() == 4 * points.size() and weights.size() == bones.size(), "蒙皮与 UV " + id)
	var skirt := id.ends_with("_skirt")
	var shoulder := id.begins_with("qin_shoulder_")
	var count := 8 if skirt else 15 if shoulder else 20
	var used := 0
	var valid := true
	for i in points.size():
		var total := 0.0
		for j in 4:
			var idx := 4 * i + j
			if weights[idx] > .0001:
				valid = valid and bones[idx] >= 0 and bones[idx] < count
				used |= 1 << bones[idx]
			total += weights[idx]
		valid = valid and absf(total - 1.0) < .001 and points[i].is_finite() and uv[i].is_finite()
	_check(valid, "骨号、坐标和总权重 " + id)
	if skirt:
		_check(used == 255 and mesh.get_meta("hinges", []).size() == 8 and mesh.has_meta("stiffness"), "八幅裙片和回弹 " + id)
	elif shoulder:
		_check(used == 32512, "左右肩系和三对活动排 " + id)
	if not skirt:
		var tex := Icons.get_frame_texture(id, 0) if Icons.has_animation(id) else null
		_check(tex and tex.get_width() == 96 and tex.get_height() == 96, "行囊图标 " + id)
		if tex and DisplayServer.get_name() != "headless":
			var outline := tex.get_image().get_used_rect()
			_check(outline.size.x >= 18 and outline.size.y >= 18 and outline.size.x < 96 and outline.size.y < 96, "图标轮廓 " + id)


func _try_on(by_slot: Dictionary) -> void:
	var model := Outfit.BASE.instantiate() as Node3D
	root.add_child(model)
	var sk := model.get_node("ren/Skeleton3D") as Skeleton3D
	var ap := model.get_node("AnimationPlayer") as AnimationPlayer
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var torso := sk.get_node("Body") as MeshInstance3D
	Outfit.apply(model, {})
	var vest := torso.find_blend_shape_by_name("UnderVest")
	var wrap := torso.find_blend_shape_by_name("UnderWrap")
	var pad := torso.find_blend_shape_by_name("UnderGuard")
	for i in COUNTS["身"]:
		var wear := {}
		for slot: String in COUNTS:
			wear[slot] = by_slot[slot][i % by_slot[slot].size()]
		Outfit.apply(model, wear)
		var hem := sk.get_node("ArmorHem") as Hem
		_check(sk.get_bone_count() == 20 and hem.get_bone_count() == 15, "人物与衣甲骨架独立")
		_check(not sk.get_node("RenKnot").visible and not sk.get_node("RenFeet").visible, "换帽、换履隐藏发髻与原鞋")
		for slot: String in ["头", "身", "手", "腿", "内衬"]:
			var node := sk.get_node("Wear_" + slot) as MeshInstance3D
			_check(node.visible and node.mesh.resource_name == wear[slot] and node.skin == torso.skin, "混搭 " + wear[slot])
		var boot := sk.get_node("Wear_腿") as MeshInstance3D
		_check(torso.get_blend_shape_value(wrap) == float(boot.mesh.get_meta("under_wrap", false)), "靴筒与裤脚 " + wear["腿"])
		_check(torso.get_blend_shape_value(vest) == 1.0 and torso.get_blend_shape_value(pad) == 1.0, "身肩独立压褶")
		_check(hem._panel.mesh.resource_name == wear["身"] + "_skirt" and hem._pauldrons.mesh.resource_name == wear["肩"], "肩甲与下摆对应")
		_check(hem._stiffness == hem._panel.mesh.get_meta("stiffness"), "按实际衣料选择回弹")
		for clip: String in ["run_forward_empty", "s_attack_up_raise", "ride_gallop"]:
			ap.play(clip)
			for f: float in [.06, .5, .98]:
				ap.seek(ap.current_animation_length * f, true)
				sk.force_update_all_bone_transforms()
				hem.refresh_pose()
				hem._process(1.0 / 60.0)
				var belt := sk.get_bone_global_pose(hem._hips) * hem._hips_inverse
				for j in 8:
					var pin := hem._pivots[j]
					_check((hem.get_bone_pose(j) * pin).distance_to(belt * pin) < .0001
							and hem._angles[j] >= hem._limits[j] - .0001 and hem._angles[j] <= Hem.MAX_ANGLE + .0001,
							"裙片悬点与让位 " + wear["身"] + " / " + clip)
				_check(hem.get_bone_pose(8).is_equal_approx(sk.get_bone_global_pose(hem._chest) * hem._chest_inverse), "肩系随胸背 " + wear["肩"])
	Outfit.apply(model, {})
	_check(sk.get_node("RenKnot").visible and sk.get_node("RenFeet").visible and not sk.get_node("ArmorHem").visible, "卸装恢复")
	_check(torso.get_blend_shape_value(wrap) == 0 and torso.get_blend_shape_value(pad) == 0 and torso.get_blend_shape_value(vest) == 0, "卸装后衣褶复位")
	model.free()


func _run() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var by_slot := {}
	_check(Outfit._fitted_piece("RenBody") != null, "人物试装基准")
	for slot: String in COUNTS:
		by_slot[slot] = []
	var tiers := [0, 0, 0, 0, 0, 0]
	for row: Dictionary in data.items:
		var key := str(row.id)
		if not key.begins_with("qin_") or row.kind != "armor" or not Outfit._wardrobe:
			continue
		if Outfit._wardrobe.find_item_by_name(key) >= 0:
			continue
		_check(row.slot == SLOTS.get(key.get_slice("_", 1)), "部位 " + key)
		by_slot[row.slot].append(key)
		tiers[int(row.tier) - 1] += 1
		_piece(key)
		if row.slot != "肩":
			var proxy := Outfit._march_piece(key, row.slot)
			var expected := "qin_%s_t%d" % [key.get_slice("_", 1), int(row.tier)]
			_check(proxy and proxy.resource_name == expected and proxy.surface_get_arrays(0)[Mesh.ARRAY_COLOR] != null,
					"行军按阶取顶点色低模 " + key)
		if row.slot == "身":
			_piece(key + "_skirt")
	for slot: String in COUNTS:
		_check(by_slot[slot].size() == COUNTS[slot], "部位件数 " + slot)
	_check(tiers == [28, 28, 28, 28, 28, 28], "六阶各 28 件")
	_check(hashes.size() == 210 and surfaces.size() == 210, "168 件与 42 份下摆")
	_check(materials.size() == 2, "全库只用两份共享材质")
	_check(Icons.get_meta("outfit_sha256", "") == FileAccess.get_sha256("res://assets/actors/ren_outfit.res"), "旧衣甲同源")
	_check(Icons.get_meta("barding_sha256", "") == FileAccess.get_sha256("res://assets/actors/ma_barding.res"), "马甲同源")
	if failures == 0:
		_try_on(by_slot)
	print("[秦地衣甲] ", "FAIL" if failures else "PASS", " 168 件 / 210 网格 / ", checks, " 项，失败 ", failures)
	quit(1 if failures else 0)
