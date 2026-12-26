@tool
extends RefCounted
## 只在装配显示层时绑定。所有近景共用原图集和缓存的材质，不改模型库、形态键或骨骼。
const FIBRE := preload("res://assets/actors/fibre.res")
const COAT := preload("res://shaders/horse_coat.gdshader")
const MANE := preload("res://assets/actors/mane.res")
const HAIR := preload("res://shaders/horse_mane.gdshader")
const TACK := preload("res://shaders/saddle_weave.gdshader")
const LINEN := preload("res://shaders/linen_skin.gdshader")
static var _coats := {}
static var _tack := {}
static var _cloth := {}
static var _strands: ShaderMaterial


static func _base(source: StandardMaterial3D, shader: Shader) -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = shader
	result.set_shader_parameter("pigment",source.albedo_texture)
	result.set_shader_parameter("surface_normal",source.normal_texture)
	result.set_shader_parameter("fibre",FIBRE)
	result.set_shader_parameter("mottle",preload("res://assets/weather/weather.res"))
	return result


## 每档只读取一次蒙皮前的顶点，在着色器中按原索引还原米制坐标。
static func _positions(mesh: Mesh) -> ImageTexture:
	var rest: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var rows := ceili(float(rest.size())/256.)
	rest.resize(rows*256)
	var data := Image.create_from_data(256,rows,false,Image.FORMAT_RGBF,rest.to_byte_array())
	return ImageTexture.create_from_image(data)


static func tack(part: MeshInstance3D) -> void:
	var mesh := part.mesh
	if not mesh or mesh.get_surface_count()!=1:
		return
	if not _tack.has(mesh):
		var cloth := ShaderMaterial.new()
		cloth.shader = TACK
		cloth.set_shader_parameter("rest_shape",_positions(mesh))
		cloth.set_shader_parameter("fibre",FIBRE)
		_tack[mesh] = cloth
	part.set_surface_override_material(0,_tack[mesh])


static func mane(rig: Skeleton3D,body: MeshInstance3D) -> void:
	if not body.skin or rig.has_node(^"ManeTips"):
		return
	if not _strands:
		_strands = ShaderMaterial.new()
		_strands.shader = HAIR
		_strands.set_shader_parameter("fibre",FIBRE)
	var hair := MeshInstance3D.new()
	hair.name = "ManeTips"
	hair.mesh = MANE
	hair.skin = body.skin
	hair.skeleton = ^".."
	hair.custom_aabb = body.custom_aabb
	hair.visibility_range_end = 18.
	hair.material_override = _strands
	hair.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rig.add_child(hair)


static func horse(part: MeshInstance3D) -> void:
	var mesh := part.mesh
	if not mesh or mesh.get_surface_count() != 1:
		return
	if not _coats.has(mesh):
		var source := mesh.surface_get_material(0) as StandardMaterial3D
		if not source or not source.albedo_texture or not source.normal_texture:
			return
		var coat := _base(source,COAT)
		coat.set_shader_parameter("rest_shape",_positions(mesh))
		_coats[mesh] = coat
	part.set_surface_override_material(0,_coats[mesh])


static func linen(part: MeshInstance3D, under_armor := false) -> void:
	if part == null or not part.mesh or part.mesh.get_surface_count() != 1:
		return
	var source := part.mesh.surface_get_material(0) as StandardMaterial3D
	if not source or not source.roughness_texture or not source.normal_texture or not source.albedo_texture:
		return
	var dye := under_armor or source.vertex_color_use_as_albedo
	# 捏脸只改变网格和顶点色。按图集和染色开关复用，避免把每次预览的网格留在缓存。
	var key := [source.albedo_texture,dye]
	if not _cloth.has(key):
		var cloth := _base(source,LINEN)
		cloth.set_shader_parameter("response",source.roughness_texture)
		cloth.set_shader_parameter("dyed",dye)
		_cloth[key] = cloth
	part.set_surface_override_material(0,_cloth[key])
	part.material_override = _cloth[key] if under_armor else null
