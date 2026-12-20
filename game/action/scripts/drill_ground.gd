extends MeshInstance3D
## 只常驻校场用到的五个小格。每格独立生成 mip，防止斜视时采进相邻纹理。
const Paths := preload("res://scripts/core/game_paths.gd")
const GROUND := preload("res://action/shaders/drill_ground.gdshader")
static var _material: ShaderMaterial


static func _cell(image: Image, columns: int, slot: int, normal := false) -> ImageTexture:
	@warning_ignore("integer_division")
	var side := image.get_width() / columns
	@warning_ignore("integer_division")
	var tile := image.get_region(Rect2i((slot % columns) * side, (slot / columns) * side, side, side))
	tile.generate_mipmaps(normal)
	return ImageTexture.create_from_image(tile)


static func _atlas(file: String) -> Image:
	var source := Paths.d("textures/" + file + ".png")
	if FileAccess.file_exists(source):
		return Image.load_from_file(ProjectSettings.globalize_path(source))
	if ResourceLoader.exists(source):
		var texture := load(source) as Texture2D
		if texture:
			return texture.get_image()
	return null


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _material == null:
		var color := _atlas("ground_atlas")
		var normal := _atlas("ground_normal")
		if not color or not normal or color.is_empty() or normal.is_empty():
			push_warning("校场地表图集缺失，使用场景内置土色")
			return
		_material = ShaderMaterial.new()
		_material.shader = GROUND
		_material.set_shader_parameter("dust", _cell(color, 6, 10))
		_material.set_shader_parameter("earth", _cell(color, 6, 11))
		_material.set_shader_parameter("gravel", _cell(color, 6, 7))
		_material.set_shader_parameter("verge", _cell(color, 6, 3))
		_material.set_shader_parameter("detail", _cell(normal, 4, 7, true))
	material_override = _material
