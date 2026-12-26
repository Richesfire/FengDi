extends "res://tests/gameplay/loadout_test.gd"
## 直接读玩家物品表，核查秦地新增兵器的实物、弦端、飞矢、收拔与刃尖。
## godot --headless --path game --script res://tests/gameplay/qin_weapons_test.gd -- --fresh
const Rig := preload("res://action/scripts/carry_rig.gd")
const Profile := preload("res://action/scripts/carry_profile.gd")
const Art := preload("res://scripts/ui/common/equipment_art.gd")
const Ground := preload("res://scripts/items/ground_props.gd")
const Drill := preload("res://scripts/ui/character/practice_model.gd")
const Flight := preload("res://action/scripts/carry_flight.gd")
var _seen := {}
var _geometry := {}
var _tips := 0.0
var _links := 0.0
var _count := 0
var _all := {}


func _asset(id: String) -> void:
	var source := Profile.model(id)
	var model := Rig.mesh_for(id)
	var digest: String = model.get_meta(&"source_sha256", "")
	var icon := Art.texture(id)
	_check(model.resource_name == source and model.get_surface_count() == 1 and model.get_aabb().has_volume(), id + " 实体模型")
	_check(model.surface_get_array_index_len(0) > 0 and model.surface_get_array_index_len(0) < 30000, id + " 绘制面预算")
	_check(icon != null and icon.get_width() >= 128 and icon.get_meta(&"source_sha256", "") == digest, id + " 同源图标")
	_check(digest.length() == 64 and _seen.get(digest, source) == source, id + " 网格摘要与图标对应")
	_seen[digest] = source
	var hash_context := HashingContext.new()
	hash_context.start(HashingContext.HASH_SHA256)
	var verts: PackedVector3Array = model.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	hash_context.update(verts.to_byte_array())
	var points := hash_context.finish().hex_encode()
	_check(_geometry.get(points, source) == source, id + " 独立顶点位置")
	_geometry[points] = source
	var ground := Ground._make(id, 3)
	_check(ground != null and ground.get_child_count() == 1, id + " 可作地面实物")
	if ground:
		var visible := ground.get_child(0) as MeshInstance3D
		if Profile.kind(id) == "throw":
			var reserve := visible.get_node("Reserve") as MultiMeshInstance3D
			_check(reserve.multimesh.mesh == model and reserve.multimesh.visible_instance_count == 3, id + " 落地投矛只装三支余量")
		else:
			_check(visible.mesh == model, id + " 落地与手中模型一致")
		ground.free()


func _missile(id: String, order: int) -> void:
	var rig := _kit.rig
	var kind := Profile.kind(id)
	var arrows: Array = _all.arrows
	var ammo: String = arrows[order % arrows.size()]
	var arrow := Rig.missile_for(ammo)
	if kind == "arrows":
		arrow = Rig.missile_for(id)
		_check(arrow != Rig.ARROW and absf(arrow.get_aabb().position.x) < .001 and Profile.capacity(id) == 30, id + " 独立箭镞与箭尾")
		_check(absf(arrow.get_aabb().size.x * Flight.length_scale(arrow, "crossbow") - .515) < .0001, id + " 弩矢归一")
		var bow: String = _all.bow[order % _all.bow.size()]
		_kit.equip([bow, "w_arrow_t1", id], bow, "", id, "rear", false)
		_check(rig.fetched.mesh == arrow and rig.socket_for(id) == "Hips", id + " 选择第二袋时按所选箭袋取箭")
		_kit.equip([bow, "w_arrow_t1", id], bow, "", "w_arrow_t1", "waist", false)
		_check(rig.fetched.mesh == Rig.ARROW, id + " 可切回旧箭")
		return
	if kind == "throw":
		_kit.equip([id, id], id, "", "", "waist", false, [{"id":id, "left":5}, {"id":id, "left":3}])
		_check(rig.cases.size() == 2 and rig.socket_for(id) == "RightHand" and Profile.capacity(id) == 5, id + " 双袋投矛")
		return
	_kit.equip([id, ammo], id, "", ammo, "waist", false)
	var hand := "LeftHand" if kind == "bow" else "RightHand"
	var source := Rig.mesh_for(id)
	var prop := rig.parts[id] as MeshInstance3D
	var hooks: PackedVector3Array = source.get_meta(&"nocks")
	_check(rig.socket_for(id) == hand and hooks.size() == 2, id + " 弓弩握位与双弭")
	if kind == "bow":
		rig.fetched.visible = true
		rig.draw_string(id, 1.0)
	else:
		rig.crossbow(id, true)
		var bolt := prop.get_child(2) as MeshInstance3D
		_check(bolt.visible and bolt.mesh == arrow and bolt.position.is_equal_approx(Flight.bolt_offset(arrow)), id + " 弩床实矢")
	_check(prop.mesh == source.get_meta(&"frame") and rig.fetched.mesh == arrow, id + " 弦与弩床分离")
	var sk: Skeleton3D = _hero.skeleton
	var palm := sk.get_bone_global_pose(sk.find_bone("RightHand")).origin
	var at := sk.get_bone_global_pose(sk.find_bone(hand)) * prop.transform
	for side in 2:
		var line := prop.get_child(side) as MeshInstance3D
		var target := at.affine_inverse() * palm if kind == "bow" else Vector3(.008, 0, .099)
		var error := (line.transform * Vector3.RIGHT).distance_to(target)
		_links = maxf(_links, error)
		_check(error < .0001 and line.position.distance_to(hooks[side]) < .0001, id + " 两股弦正确就位")
	if kind == "bow":
		var right := sk.get_bone_global_pose(sk.find_bone("RightHand")) * rig.fetched.transform
		var through := at * Rig.ARROW_PASS
		var cast := right.basis.x.normalized()
		var hit := right.origin + cast * cast.dot(through - right.origin)
		_check(hit.distance_to(through) < .0001 and absf((at.affine_inverse() * hit).z) > .023, id + " 箭杆从弓把侧面通过")
		rig.draw_string(id, 0.0)
		_check(prop.mesh == source and not prop.get_child(0).visible, id + " 还原静置弦")
	else:
		rig.crossbow(id, false)
		_check(not prop.get_child(2).visible, id + " 弩机放空")


func _melee(id: String, order: int) -> void:
	var rig := _kit.rig
	var style := Profile.style(id)
	var shield: String = _all.shield[order % _all.shield.size()]
	if style == "shield":
		_kit.equip([SWORD, id], SWORD, id, "", "waist", false)
		var prop := rig.parts[id] as MeshInstance3D
		var face := prop.mesh.create_trimesh_shape()
		_check(rig.socket_for(id) == "LeftUpperArm" and face.get_faces().size() >= 3, id + " 实物盾面能拦截")
		return
	_kit.equip([id, shield], id, shield, "", "waist", false)
	_check(rig.socket_for(id) == "RightHand" and _kit.shield == Profile.accepts_shield(id), id + " 盾和持握")
	var mesh := Rig.mesh_for(id)
	var tip := Vector3.RIGHT * mesh.get_aabb().end.x
	var hand := rig.parts[id] as MeshInstance3D
	var area: Area3D = _hero.weapon_area
	var actual := (hand.transform * tip)
	var sensor: Vector3 = area.get_parent().transform * area.transform * (Vector3.BACK * float(area.get("visual_reach")))
	var distance := sensor.distance_to(actual)
	_tips = maxf(_tips, distance)
	_check(distance < .001 and hand.mesh == mesh and _hero.weapon_hitbox.disabled, id + " 刃尖与判定共轴")
	for side in ["thrust", "up", "left", "right"]:
		var attack := _kit.clip_for("attack_" + side + "_swing")
		_check(_kit._ap.has_animation(attack), id + " 攻击片 " + side)
		if side in ["left", "right"]:
			_check(attack.contains("thrust") == (style in ["pole", "lance"]), id + " 按实际握法判方向")


func _run() -> void:
	if not OS.get_cmdline_user_args().has("--fresh"):
		quit(2)
		return
	await _prepare_scene()
	_hero.set_process_input(false)
	_hero.set_process_unhandled_input(false)
	var ids := Profile.catalog()
	for id: String in ids:
		if not Profile.model(id).begins_with("w_qin_"):
			continue
		var style := Profile.style(id)
		if not _all.has(style):
			_all[style] = []
		_all[style].append(id)
	_check(_all.size() == 10, "秦地覆盖十类兵器")
	if _all.size() != 10:
		quit(1)
		return
	for style: String in _all:
		for id: String in _all[style]:
			_asset(id)
			if style in ["bow", "crossbow", "throw", "arrows"]:
				_missile(id, _count)
			else:
				_melee(id, _count)
			_count += 1
			if _count % 12 == 0:
				await _frame(1)
	_check(_count >= 180 and _seen.size() >= 180 and _geometry.size() >= 180, "不少于 180 种可装配的独立外形")
	_check(Rig.missile_for("") == Rig.ARROW and Rig.missile_for("w_arrow_t2") == Rig.ARROW, "旧袋、空袋不变")
	var practice := Drill.new()
	root.add_child(practice)
	_check(practice.prepare(), "50 骨演武角色")
	for i in Drill.SETS.size():
		var family: String = Drill.SETS[i][2]
		if not _all.has(family):
			continue
		var id: String = _all[family].back()
		practice.arrows_id = _all.arrows.back()
		practice.shield_id = _all.shield.back()
		practice.choose(i, true, id)
		practice.plan_action("demo" if family in ["bow", "crossbow", "throw"] else "thrust")
		for t in [0.0, .22, .55, .82, 1.0]:
			practice.seek_seconds(practice.duration * t)
			_check(practice.item == id and practice.carry.parts[id].transform.is_finite(), id + " 演武完整时序")
	practice.free()
	print("[秦地兵器] ", _count, " 件，", _checks, " 项，失败 ", _errors,
			"，刃尖最大误差 %.4f 毫米，弦端最大误差 %.4f 毫米" % [_tips * 1000, _links * 1000])
	print("[秦地兵器] ", "PASS" if _errors == 0 else "FAIL")
	quit(0 if _errors == 0 else 1)
