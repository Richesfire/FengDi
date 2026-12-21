extends RefCounted
## 主世界换装只替换当前实例的显示网格。物理、动画树和挂点仍由动作系统管理。
const Hem := preload("res://scripts/items/armor_hem.gd")
const BASE := preload("res://action/assets/models/character.glb")
const Actor := preload("res://scripts/settlements/recruit_actor.gd")
const SLOTS := ["头", "身", "手", "腿", "内衬"]
static var _bases := {}
static var _original: Mesh
static var _pieces := {}
static var _wardrobe: MeshLibrary
static var _tunic: StandardMaterial3D


## 供近景秦军和校场陈列使用。只生成外观槽，不增发物品，也不替代出生与部队的数值。
static func uniform(rank: int) -> Dictionary:
	var tier := clampi(rank, 1, 6)
	var set_ := {"身":"qin_body_t%d" % tier, "腿":"qin_boot_t%d" % tier}
	if tier >= 2:
		set_["头"] = "qin_helm_t%d" % tier
		set_["手"] = "qin_arm_t%d" % tier
		set_["内衬"] = "qin_cloth_t%d" % tier
	if tier >= 4:
		set_["肩"] = "qin_shoulder_t%d" % tier
	return set_


static func _fitted_piece(id: String) -> Mesh:
	if id.is_empty():
		return null
	if _wardrobe == null:
		_wardrobe = load("res://assets/actors/ren_outfit.res") as MeshLibrary
	if not _wardrobe:
		return null
	var index := _wardrobe.find_item_by_name(id)
	if index >= 0:
		return _wardrobe.get_item_mesh(index)
	var file := "res://assets/attire/" + id + ".res"
	return load(file) as Mesh if id.is_valid_identifier() and ResourceLoader.exists(file) else null


static func _show_piece(sk: Skeleton3D, tag: String, mesh: Mesh, skin: Skin) -> void:
	var part := sk.get_node_or_null(NodePath(tag)) as MeshInstance3D
	if mesh == null:
		if part:
			part.hide()
		return
	if part == null:
		part = MeshInstance3D.new()
		part.name = tag
		part.skin = skin
		part.skeleton = ^".."
		sk.add_child(part)
	part.mesh = mesh
	part.show()


static func apply(model: Node3D, worn: Dictionary, simulate := true) -> void:
	var sk := model.get_node_or_null("ren/Skeleton3D") as Skeleton3D
	if not sk:
		return
	var body := sk.get_node("Body") as MeshInstance3D
	# 行囊和主角共用一个离线绑定的模型库。体型、挂点和动画在换装时保持一致。
	var base := _fitted_piece("RenBody")
	if base == null:
		apply_march(model, worn)
		return
	if body.mesh != base:
		body.mesh = base
	var helmet := _fitted_piece(worn.get("头", ""))
	var boots := _fitted_piece(worn.get("腿", ""))
	_show_piece(sk, "RenKnot", null if helmet else _fitted_piece("RenKnot"), body.skin)
	_show_piece(sk, "RenFeet", null if boots else _fitted_piece("RenFeet"), body.skin)
	for slot: String in SLOTS:
		var id: String = worn.get(slot, "")
		var piece := _fitted_piece(id)
		_show_piece(sk, "Wear_" + slot, piece, body.skin)
	var coat: String = worn.get("身", "")
	var leaves := _fitted_piece(coat + "_skirt") if not coat.is_empty() else null
	var guards := _fitted_piece(worn.get("肩", ""))
	# 身甲压平胸背布褶，披膊另压肩袖。卸下各自恢复，不触碰左右手握姿。
	var vest := body.find_blend_shape_by_name("UnderVest")
	if vest >= 0:
		var hard := coat in ["qin_body_t2", "qin_body_t3", "qin_body_t4", "qin_body_t5", "qin_body_t6"]
		body.set_blend_shape_value(vest, 1.0 if hard else 0.0)
		# 人物顶点色只控制甲下衣料的染色，脸和手沿用原始肤色。全体共用一个材质。
		if hard and not _tunic:
			_tunic = base.surface_get_material(0).duplicate()
			_tunic.vertex_color_use_as_albedo = true
			_tunic.vertex_color_is_srgb = false
		body.material_override = _tunic if hard else null
	var wrap := body.find_blend_shape_by_name("UnderWrap")
	if wrap >= 0:
		var greave: String = worn.get("腿", "")
		body.set_blend_shape_value(wrap, 1.0 if boots and greave.begins_with("qin_boot_t") and greave != "qin_boot_t1" else 0.0)
	var under := body.find_blend_shape_by_name("UnderGuard")
	if under >= 0:
		body.set_blend_shape_value(under, 1.0 if guards else 0.0)
	var hem := sk.get_node_or_null("ArmorHem") as Hem
	if (leaves or guards) and not hem:
		hem = Hem.new()
		hem.setup(sk)
	if hem:
		hem.wear(leaves, guards, simulate)


## 行军批量绘制只支持顶点色，继续使用轻量的原始衣装。
static func apply_march(model: Node3D, worn: Dictionary) -> void:
	var skeleton := model.get_node_or_null("ren/Skeleton3D") as Skeleton3D
	if not skeleton:
		return
	var body := skeleton.get_node("Body") as MeshInstance3D
	if _original == null:
		var sample := BASE.instantiate()
		_original = sample.get_node("ren/Skeleton3D/Body").mesh
		sample.free()
	var has_hat := not str(worn.get("头", "")).is_empty()
	var has_coat := not str(worn.get("身", "")).is_empty() or not str(worn.get("内衬", "")).is_empty()
	var key := int(has_hat) + int(has_coat) * 2
	if not _bases.has(key):
		_bases[key] = _underlayer(body.skin, has_hat, has_coat)
	body.mesh = _bases[key]
	for slot in SLOTS:
		var id: String = worn.get(slot, "")
		var part := skeleton.get_node_or_null("Wear_" + slot) as MeshInstance3D
		if id == "":
			if part != null:
				part.visible = false
			continue
		if not _pieces.has(id):
			var file := "res://assets/attire/" + id + ".res"
			if not ResourceLoader.exists(file):
				continue
			_pieces[id] = load(file)
		if part == null:
			part = MeshInstance3D.new()
			part.name = "Wear_" + slot
			part.skin = body.skin
			part.skeleton = ^".."
			skeleton.add_child(part)
		part.mesh = _pieces[id]
		part.visible = true


static func _underlayer(skin: Skin, has_hat: bool, has_coat: bool) -> ArrayMesh:
	var base := Actor._dress(_original, skin, 2, 1, has_hat, has_coat)
	var arrays := base.surface_get_arrays(0)
	var points: PackedVector3Array = _original.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	for i in points.size():
		var p := points[i]
		if p.y < 0.94:
			colors[i] = Color("3f3831") if p.y > 0.35 else Color("423224")
		elif p.y < 1.565 and absf(p.x) < 0.38:
			colors[i] = Color("665443")
		if has_coat and p.y > 0.84 and p.y < 1.53 and absf(p.x) < 0.255:
			p.x *= 0.93
			p.z *= 0.93
		if has_coat and p.y < 0.92:
			var axis := 0.135 * signf(p.x)
			p.x = lerpf(axis, p.x, 0.83)
			p.z *= 0.84
		if has_hat and p.y > 1.76:
			p.y = 1.76 + (p.y - 1.76) * 0.83
		points[i] = p
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_COLOR] = colors
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	result.surface_set_material(0, base.surface_get_material(0))
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, base.surface_get_arrays(1))
	result.surface_set_material(1, base.surface_get_material(1))
	return result
