extends RefCounted
## 发布版的图集随外部 data 发放，不能在 tscn 写死导入路径。
const Paths := preload("res://scripts/core/game_paths.gd")
const STONE := preload("res://scenes/showcase/qin_stone.gdshader")
static var _atlas := {}

static func _tile(key: String) -> Texture2D:
	var ref := _atlas.get(key) as WeakRef
	if ref and ref.get_ref():
		return ref.get_ref()
	var file := "ground_atlas.png" if key == "strata" else "ground_normal.png"
	var path := Paths.d("textures/"+file)
	var raw := Image.load_from_file(ProjectSettings.globalize_path(path))
	if raw == null:
		return null
	raw.generate_mipmaps()
	var tex := ImageTexture.create_from_image(raw)
	_atlas[key] = weakref(tex)
	return tex


static func dress(branches: Array) -> void:
	var painted := {}
	for branch in branches:
		for obj in branch.get_children():
			if not obj is MeshInstance3D or not obj.mesh is PrimitiveMesh:
				continue
			var source := obj.mesh.material as ShaderMaterial
			if not source or source.shader != STONE:
				continue
			if not painted.has(source):
				var local := source.duplicate() as ShaderMaterial
				for key in ["strata","grain"]:
					local.set_shader_parameter(key,_tile(key))
				painted[source] = local
			obj.material_override = painted[source]
