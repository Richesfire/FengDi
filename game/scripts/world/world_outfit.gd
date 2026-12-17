extends RefCounted
## 主世界换装只替换当前实例的显示网格。物理、动画树和挂点仍由动作系统管理。
const BASE := preload("res://action/assets/models/character.glb")
const Actor := preload("res://scripts/world/recruit_actor.gd")
const SLOTS := ["头", "身", "手", "腿", "内衬"]
static var _bases := {}
static var _original: Mesh
static var _pieces := {}


static func apply(model: Node3D, worn: Dictionary) -> void:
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
