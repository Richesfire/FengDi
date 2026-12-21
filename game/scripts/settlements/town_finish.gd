extends RefCounted
## 全城共用一套细节材质。只处理旧城建图集中已经有明确材质分区的网格。
const Finish := preload("res://shaders/town_finish.gdshader")
static var _finish: ShaderMaterial


static func dress(node: GeometryInstance3D, key: String, mesh: Mesh) -> void:
	if not key.begins_with("cn_") or key.begins_with("cn_tree") or key.begins_with("cn_rock"):
		return
	if mesh == null or mesh.get_surface_count() == 0:
		return
	var source := mesh.surface_get_material(0) as StandardMaterial3D
	if source == null or source.albedo_texture == null:
		return
	if _finish == null:
		var noise := FastNoiseLite.new()
		noise.seed = 3302
		noise.frequency = .046
		noise.fractal_octaves = 5
		var tex := NoiseTexture2D.new()
		tex.width = 512
		tex.height = 512
		tex.noise = noise
		tex.seamless = true
		_finish = ShaderMaterial.new()
		_finish.shader = Finish
		_finish.set_shader_parameter("grain",tex)
		_finish.set_shader_parameter("original",source.albedo_texture)
	node.material_override = _finish
