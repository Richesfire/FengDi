extends RefCounted
## 主世界换装只替换当前实例的显示网格。物理、动画树和挂点仍由动作系统管理。
const Visage := preload("res://scripts/world/player_visage.gd")
const Surface := preload("res://scripts/world/actor_surface.gd")
const Kit := preload("res://scripts/army/unit_kit.gd")
const Hem := preload("res://scripts/items/armor_hem.gd")
const BASE := preload("res://action/assets/models/character.glb")
const Actor := preload("res://scripts/settlements/recruit_actor.gd")
const SLOTS := ["头", "身", "手", "腿", "内衬"]
static var _bases := {}
static var _original: Mesh
static var _pieces := {}
static var _wardrobe: MeshLibrary
static var _dyed: StandardMaterial3D
const QIN_ATTIRE := "res://assets/attire/qin/"
const Equipment := preload("res://scripts/items/equipment.gd")
static var _march_table: Equipment


## 供近景秦军和校场陈列使用。只生成外观槽，不增发物品，也不替代出生与部队的数值。
static func uniform(rank: int) -> Dictionary:
	return Kit.uniform(rank)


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
	if not id.is_valid_identifier():
		return null
	# 秦地衣甲按件加载。已装配的角色由 Godot 共享同一个资源，无需预载整个衣库。
	var file := QIN_ATTIRE + id + ".res"
	if id.begins_with("qin_") and ResourceLoader.exists(file):
		var piece := load(file) as Mesh
		if piece and not piece.surface_get_material(0):
			var lacquer := _wardrobe.get_item_mesh(_wardrobe.find_item_by_name("qin_body_t4")).surface_get_material(0)
			if piece.get_meta("dyed", false):
				if not _dyed:
					_dyed = lacquer.duplicate() as StandardMaterial3D
					_dyed.vertex_color_use_as_albedo = true
					_dyed.vertex_color_is_srgb = false
				lacquer = _dyed
			piece.surface_set_material(0, lacquer)
		return piece
	file = "res://assets/attire/" + id + ".res"
	return load(file) as Mesh if ResourceLoader.exists(file) else null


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
	var coat: String = worn.get("身", "")
	var chest := _fitted_piece(coat)
	_show_piece(sk, "Wear_头", helmet, body.skin)
	_show_piece(sk, "Wear_身", chest, body.skin)
	_show_piece(sk, "Wear_腿", boots, body.skin)
	for slot: String in ["手", "内衬"]:
		_show_piece(sk, "Wear_" + slot, _fitted_piece(worn.get(slot, "")), body.skin)
	var leaves := _fitted_piece(coat + "_skirt") if not coat.is_empty() else null
	var guards := _fitted_piece(worn.get("肩", ""))
	# 身甲压平胸背布褶，披膊另压肩袖。卸下各自恢复，不触碰左右手握姿。
	var hard := coat in ["qin_body_t2", "qin_body_t3", "qin_body_t4", "qin_body_t5", "qin_body_t6"]
	hard = hard or (chest != null and bool(chest.get_meta("under_vest", false)))
	var vest := body.find_blend_shape_by_name("UnderVest")
	if vest >= 0:
		body.set_blend_shape_value(vest, 1.0 if hard else 0.0)
	var wrap := body.find_blend_shape_by_name("UnderWrap")
	if wrap >= 0:
		var greave: String = worn.get("腿", "")
		var wrapped := greave in ["qin_boot_t2", "qin_boot_t3", "qin_boot_t4", "qin_boot_t5", "qin_boot_t6"]
		wrapped = wrapped or (boots != null and bool(boots.get_meta("under_wrap", false)))
		body.set_blend_shape_value(wrap, 1.0 if boots and wrapped else 0.0)
	var under := body.find_blend_shape_by_name("UnderGuard")
	if under >= 0:
		body.set_blend_shape_value(under, 1.0 if guards else 0.0)
	Visage.dress(model, base, _fitted_piece("RenKnot"), hard, helmet!=null)
	Surface.linen(body,hard and body.mesh == base)
	Surface.linen(sk.get_node_or_null("RenKnot") as MeshInstance3D)
	Surface.linen(sk.get_node_or_null("RenFeet") as MeshInstance3D)
	var hem := sk.get_node_or_null("ArmorHem") as Hem
	if (leaves or guards) and not hem:
		hem = Hem.new()
		hem.setup(sk)
	if hem:
		hem.wear(leaves, guards, simulate)


## 远景只绘制六档顶点色低模。新增衣甲按表中阶位选用对应低模，独立肩甲不参与合批。
static func _march_piece(id: String, slot: String) -> Mesh:
	if id.is_empty() or not id.is_valid_identifier():
		return null
	if _pieces.has(id):
		return _pieces[id]
	var file := "res://assets/attire/" + id + ".res"
	if not ResourceLoader.exists(file) and id.begins_with("qin_"):
		if not _march_table:
			_march_table = Equipment.new()
			if not _march_table.load_tables():
				_march_table = null
				return null
		var item := _march_table.get_item(id)
		if item.get("slot", "") != slot or item.get("kind", "") != "armor":
			return null
		file = "res://assets/attire/qin_%s_t%d.res" % [id.get_slice("_", 1), int(item.tier)]
	if not ResourceLoader.exists(file):
		return null
	_pieces[id] = load(file)
	return _pieces[id]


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
	body.material_override = null
	body.set_surface_override_material(0,null)
	for slot in SLOTS:
		var id: String = worn.get(slot, "")
		_show_piece(skeleton, "Wear_" + slot, _march_piece(id, slot), body.skin)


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
