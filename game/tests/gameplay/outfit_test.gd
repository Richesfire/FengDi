extends SceneTree
const Outfit := preload("res://scripts/world/world_outfit.gd")
const Gear := preload("res://scripts/world/world_gear.gd")
const Drops := preload("res://scripts/items/ground_props.gd")
const Money := preload("res://scripts/items/economy.gd")
const Carry := preload("res://action/scripts/carry_rig.gd")
const Icons := preload("res://assets/actors/armor_icons.res")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, note: String) -> void:
	if not condition:
		failures += 1
		print("[衣装] FAIL ", note)


# 这副骨架的 UpperArm 起于肘，LowerArm 起于腕。按照骨点连线检查实际导出的截面。
func _check_cuffs(sk: Skeleton3D, skin: Skin, tier: int) -> void:
	var mesh := Outfit._fitted_piece("qin_arm_t%d" % tier)
	var data := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var joints: PackedInt32Array = data[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
	for side: String in ["Left", "Right"]:
		var bone := side + "UpperArm"
		var elbow := sk.get_bone_global_rest(sk.find_bone(bone)).origin
		var wrist := sk.get_bone_global_rest(sk.find_bone(side + "LowerArm")).origin
		var axis := wrist.direction_to(elbow)
		var along := axis.cross(Vector3.FORWARD).normalized()
		var across := axis.cross(along)
		var lo := INF
		var hi := -INF
		var bound := true
		var label := "%d 阶 %s 护腕" % [tier, side]
		for i in points.size():
			if points[i].x * wrist.x <= 0.0:
				continue
			var d := (points[i] - wrist).dot(axis)
			lo = minf(lo, d)
			hi = maxf(hi, d)
			for j in 4:
				var k := i * 4 + j
				if weights[k] > 0.001 and skin.get_bind_name(joints[k]) != bone:
					bound = false
		_check(bound, label + "转掌时不能跟着手移动")
		_check(lo >= 0.0 and hi < elbow.distance_to(wrist) and hi - lo > 0.06, label + "位于腕肘之间")
		# 在两端各找出一个完整的环。斜切的圆筒只能在极值附近找到一小段弧。
		for d: float in [lo, hi]:
			var sectors := 0
			var bounds := Rect2()
			for point in points:
				var delta := point - wrist
				if point.x * wrist.x <= 0.0 or absf(delta.dot(axis) - d) > 0.0005:
					continue
				var p := Vector2(delta.dot(along), delta.dot(across))
				sectors |= 1 << floori(fposmod(p.angle(), TAU) / TAU * 8.0)
				bounds = bounds.expand(p)
			_check(sectors == 255 and bounds.get_center().length() < 0.002, label + "两端垂直于前臂且居中")


func _check_lapels(tier: int) -> void:
	# 共享图集里 0–14 是札片，26 和 28 是领布与朱缘。分开检查，避免衣襟和胸甲相互遮挡缺口。
	var data := Outfit._fitted_piece("qin_body_t%d" % tier).surface_get_arrays(0)
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var faces := PackedVector3Array()
	var top := Vector3.ZERO
	var crossing := 0.0
	var belt_top := 0.0
	var belt_bottom := INF
	for i in vertices.size():
		var p := vertices[i]
		if p.z < 0.018:
			continue
		var tile := floori(uv[i].x * 8) + 8 * floori(uv[i].y * 4)
		if tile == 27 and absf(p.x) < 0.12 and p.z > 0.10:
			belt_top = maxf(belt_top, p.y)
			belt_bottom = minf(belt_bottom, p.y)
		if p.y < 1.40:
			continue
		if tile == 28 and absf(p.x) < 0.005:
			crossing = maxf(crossing, p.y)
		if tile < 15 and absf(p.x) < 0.095:
			if absf(p.x) < 0.025:
				top.y = maxf(top.y, p.y)
			elif absf(p.x) > 0.05:
				if p.x < 0:
					top.x = maxf(top.x, p.y)
				else:
					top.z = maxf(top.z, p.y)
	# 单验领口会放过整片向下拉长的胸甲。腰线和露在腰封外的甲长各自限制。
	_check(belt_top > 1.12 and belt_top < 1.16 and belt_bottom > 1.04 and belt_bottom < 1.085,
			"%d 阶腰封留在腰间" % tier)
	_check(top.y - belt_top > 0.345 and top.y - belt_top < 0.395,
			"%d 阶胸甲长度应和腰封配套，避免为遮颈拉长整件" % tier)
	_check(crossing > 1.53 and crossing - top.y > 0.012 and crossing - top.y < 0.055,
			"%d 阶胸甲应贴近交领并保留交叉处" % tier)
	_check(minf(top.x, top.z) >= top.y - 0.005 and minf(top.x, top.z) > 1.495,
			"%d 阶胸甲两侧应接到肩带" % tier)
	for i in range(0, indices.size(), 3):
		var coord := uv[indices[i]]
		var tile := floori(coord.x * 8) + 8 * floori(coord.y * 4)
		if tile == 26 or tile == 28 or tile == 21:
			for j in 3:
				faces.append(vertices[indices[i + j]])
	for y: float in [1.49, 1.51, 1.53]:
		for x: float in [-0.02, 0.0, 0.02]:
			var covered := false
			for i in range(0, faces.size(), 3):
				if Geometry3D.segment_intersects_triangle(Vector3(x, y, 0.18), Vector3(x, y, 0.018),
						faces[i], faces[i + 1], faces[i + 2]) != null:
					covered = true
					break
			_check(covered, "%d 阶交领在锁骨下方应闭合 (%s, %s)" % [tier, x, y])


func _run() -> void:
	var wallet := Money.new()
	var gear := Gear.new()
	_check(wallet.load_prices() and gear.setup(wallet), "读表")
	_check(Icons.get_meta("outfit_sha256", "") == FileAccess.get_sha256("res://assets/actors/ren_outfit.res"), "换装库和图标须同批导出")
	_check(Icons.get_meta("barding_sha256", "") == FileAccess.get_sha256("res://assets/actors/ma_barding.res"), "马甲图标与本次网格同源")
	for id: String in gear.ids:
		if id.begins_with("qin_") or id.begins_with("ma_bard_"):
			_check(Icons.has_animation(id) and Icons.get_frame_texture(id, 0) != null, "衣甲图标 " + id)
		if id.begins_with("ma_bard_"):
			var drop := Drops._make(id)
			_check(drop != null and drop.get_child_count() == 1, "落地马甲 " + id)
			if drop:
				var part := drop.get_child(0) as MeshInstance3D
				var bounds := part.transform * part.get_aabb()
				_check(bounds.has_volume() and absf(bounds.position.y) < .001 and bounds.size.y <= minf(bounds.size.x,bounds.size.z) + .001,
						"马甲以最低点落地 " + id)
				drop.free()
	wallet.gold = 800000
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.position = Vector3(0, 1.4, 6.8)
	cam.look_at(Vector3(0, 1.03, 0))
	cam.fov = 31.0
	var light := DirectionalLight3D.new()
	root.add_child(light)
	light.rotation_degrees = Vector3(-40, -24, 0)
	light.light_energy = 1.35
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("77756e")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.6
	cam.environment = env
	var shared_armor: StandardMaterial3D
	var hem_levels := {}
	for i in range(0, 7):
		var model := Outfit.BASE.instantiate() as Node3D
		root.add_child(model)
		model.position.x = (i - 3) * 0.90
		if i > 0:
			for prefix in ["helm", "body", "arm", "boot", "cloth"]:
				var id := "qin_%s_t%d" % [prefix, i]
				_check(gear.buy(id) and gear.put_on(id) and gear.worn(id) and gear.bag.count(id) == 0, "换上 " + id)
		if i >= 4:
			var shoulder := "qin_shoulder_t%d" % i
			_check(gear.buy(shoulder) and gear.put_on(shoulder) and gear.worn(shoulder), "独立肩位 " + shoulder)
		var worn := gear.bag.equipped_by("player")
		Outfit.apply(model, worn)
		Outfit.apply(model, worn)
		var sk := model.get_node("ren/Skeleton3D") as Skeleton3D
		var body := sk.get_node("Body") as MeshInstance3D
		_check(body.mesh.resource_name == "RenBody" and sk.get_bone_count() == 20, "主角沿用动作骨架")
		if i > 0:
			_check_cuffs(sk, body.skin, i)
		if i >= 2:
			_check_lapels(i)
		var wrap := body.find_blend_shape_by_name("UnderWrap")
		_check(wrap >= 0 and body.get_blend_shape_value(wrap) == float(i >= 2), "只有束腿靴会压裤脚")
		_check((body.material_override != null) == (i >= 2), "内衫随身甲穿脱")
		if i >= 2:
			var dress := Outfit.uniform(i)
			_check((i >= 4) == dress.has("肩"), "军服独立披膊")
			for item: String in dress.values():
				_check(gear.ids.has(item), "军服编号有效 " + item)
				var sample := Outfit._fitted_piece(item)
				_check(sample != null and sample.get_surface_count() == 1, "单绘制面 " + item)
				if sample == null:
					continue
				var atlas := sample.surface_get_material(0) as StandardMaterial3D
				if not shared_armor:
					shared_armor = atlas
				_check(atlas == shared_armor and atlas.albedo_texture and atlas.normal_texture and atlas.roughness_texture and atlas.metallic_texture, "共享漆甲图集 " + item)
				_check(atlas.albedo_texture.get_image().has_mipmaps(), "有远距离纹理 " + item)
			hem_levels[i] = Outfit._fitted_piece("qin_body_t%d_skirt" % i).get_aabb().position.y
			Outfit.apply(model, {"腿": dress["腿"]})
			_check(body.material_override == null and body.get_blend_shape_value(wrap) == 1.0, "卸甲不影响行縢")
			Outfit.apply(model, {"身": dress["身"]})
			_check(body.material_override != null and body.get_blend_shape_value(wrap) == 0.0, "脱靴恢复裤脚")
			Outfit.apply(model, worn)
		for key in ["RenKnot", "RenFeet"]:
			var exposed := sk.get_node_or_null(NodePath(key)) as MeshInstance3D
			_check((exposed != null and exposed.visible) == (i == 0), "帽靴遮挡 " + key)
		if i == 1:
			var rig := Carry.new()
			rig.setup(sk)
			var left := body.find_blend_shape_by_name("GripLeft")
			var right := body.find_blend_shape_by_name("GripRight")
			_check(left >= 0 and right >= 0 and left != right, "左右手独立")
			if left >= 0 and right >= 0:
				for item in [["w_spear_t1", "", 0, 1], ["w_spear_t1", "w_shield_t1", 1, 1],
					["w_polearm_t1", "", 1, 1], ["w_lance_t1", "", 1, 1], ["w_bow_t1", "", 1, 0],
					["w_greatsword_t1", "", 1, 1], ["w_javelin_t1", "", 0, 1], ["", "", 0, 0]]:
					var rack: Array = [item[0], item[1]].filter(func(id): return id != "")
					rig.present(rack, item[0], item[1], "waist")
					Outfit.apply(model, worn)
					_check(body.get_blend_shape_value(left) == item[2] and body.get_blend_shape_value(right) == item[3], "换装保持握姿 " + item[0])
			Outfit.apply(model, {})
			_check(sk.get_node("RenKnot").visible and sk.get_node("RenFeet").visible, "卸下帽靴恢复发髻和双足")
			for slot in Outfit.SLOTS:
				_check(not sk.get_node("Wear_" + slot).visible, "卸下 " + slot)
			Outfit.apply(model, worn)
		var animation := model.get_node("AnimationPlayer") as AnimationPlayer
		var library := AnimationLibrary.new()
		library.add_animation("idle", preload("res://action/animations/ias_refined.res").get_animation("idle_empty"))
		animation.add_animation_library("pose", library)
		animation.play("pose/idle")
		animation.seek(0.3, true)
		_check(model.find_children("Wear_*", "MeshInstance3D", true, false).size() == worn.size() - int(worn.has("肩")), "躯干槽只绑一个实例")
	_check(hem_levels[3] > hem_levels[4] and hem_levels[4] > hem_levels[6], "步卒、军吏和将帅的下摆逐级加长")
	var shoulder_cost := gear.incoming()
	_check(gear.remove("qin_shoulder_t6") and gear.worn("qin_body_t6") and gear.incoming() > shoulder_cost, "只卸披膊，身甲保留，防护减少")
	_check(gear.put_on("qin_shoulder_t6") and is_equal_approx(gear.incoming(), shoulder_cost), "重穿肩甲恢复防护")
	var cost := gear.incoming()
	var last := "qin_body_t6"
	_check(gear.remove(last) and gear.add(last) and gear.bag.count(last) == 2, "同款散件合并计数")
	_check(gear.put_on(last) and gear.bag.count(last) == 1 and is_equal_approx(cost, gear.incoming()), "取出一件后保留同款备用件")
	var original := gear.snapshot()
	var data: Dictionary = JSON.parse_string(JSON.stringify(original, "", true, true))
	_check(gear.restore(data), "存档解析")
	_check(gear.snapshot() == original, "恢复后库存与装备位")
	_check(is_equal_approx(cost, gear.incoming()), "恢复后防护")
	_check(gear.sell(last, 2) and not gear.sell(last, 2) and gear.worn(last), "不出售身上装备")
	_check(gear.movement() == 0.9 and gear.incoming() < 1.0 and gear.weight() > 25.0, "负重、力量和防护")
	data.equipped["身"] = "qin_helm_t1"
	_check(not gear.restore(data) and gear.worn(last), "拒绝串槽坏档")
	var final_weight := gear.weight()
	var legacy := Gear.empty_snapshot()
	legacy.v = 2
	legacy.stock = {"qin_body_t4":2}
	legacy.used = {"qin_body_t4":[62]}
	legacy.equipped = {"身":"qin_body_t5"}
	legacy.dur = {"qin_body_t5":71}
	_check(gear.restore(legacy) and gear.worn("qin_shoulder_t5") and not gear.snapshot().has("dur"), "旧档已穿披膊保留并移除旧字段")
	_check(gear.bag.count("qin_shoulder_t4") == 2 and not gear.snapshot().has("used"), "散件成对拆分")
	var split := gear.snapshot()
	_check(gear.restore(split) and gear.snapshot() == split and legacy.stock.size() == 1, "二次读档不增发，不改入参")
	var train := preload("res://scripts/army/wagon_train.gd").new()
	var cargo := {"gear":legacy,"v":2,"carts":2,"food":[],"cargo":{"2":{"qin_body_t6":[93, 35]}}}
	_check(train.restore(cargo, gear, []) and train.quantity(2, "qin_body_t6") == 2 and train.quantity(2, "qin_shoulder_t6") == 2 and is_equal_approx(train.weight(), 10.64), "按原车和件数拆分，重量守恒")
	cargo.gear = split
	cargo.cargo = train.manifest()
	_check(train.restore(cargo, gear, []) and train.manifest() == cargo.cargo, "再次读取车上散件不重复拆分")
	for i in 4:
		await process_frame
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--look=") and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			_check(root.get_texture().get_image().save_png(arg.trim_prefix("--look=")) == OK, "截图")
	print("[衣装] ", "PASS" if failures == 0 else "FAIL", " 衣甲图标 ",Icons.get_animation_names().size()," 件，防护后倍率=", cost, " 负重=", final_weight)
	quit(0 if failures == 0 else 1)
