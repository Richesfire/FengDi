extends RefCounted
## 全城共用一套建材。近景檐梁并回原表面，远景仍由街区原有的低模接管。
const Finish := preload("res://shaders/town_finish.gdshader")
const Joinery := preload("res://scripts/settlements/town_joinery.gd")
const Leaves := preload("res://shaders/stream_foliage.gdshader")
const TREES := {"cn_tree_city_huai":"locust_a","cn_tree_city_liu":"willow_a"}
static var _finish: ShaderMaterial
static var _models := {}
static var _foliage := {}


static func model(key: String, source: Mesh, distant := false) -> Mesh:
	if source==null:
		return null
	if key in TREES:
		if not distant:
			var near := preload("res://scripts/terrain/terrain.gd").crown(TREES[key])
			if near:
				return near
		var path := "res://assets/trees/%s%s.glb"%[TREES[key],"_lod1" if distant else ""]
		if not _models.has(path):
			var scene := load(path) as PackedScene
			var root := scene.instantiate()
			var tree := root as MeshInstance3D
			if tree==null:
				tree = root.find_children("*","MeshInstance3D",true,false).front()
			_models[path] = tree.mesh
			root.free()
		return _models[path]
	if distant or not Joinery.supported(key):
		return source
	if not _models.has(key):
		_models[key] = Joinery.new().build(key,source)
	return _models[key]


static func batch(key: String, mesh: Mesh, poses: Array) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	var trees := key in TREES
	mm.use_custom_data = trees
	mm.instance_count = poses.size()
	for i in poses.size():
		var pose: Transform3D = poses[i]
		if trees:
			# 行道树原有树根和树穴保留。树冠朝向、尺寸与色差独立，换档时也保持一致。
			var turn := fposmod(i*.61803399+.357,1.)
			var scale := (.74 if key=="cn_tree_city_huai" else .76)+.15*turn
			pose.basis = pose.basis.rotated(Vector3.UP,turn*TAU).scaled(Vector3.ONE*scale)
			mm.set_instance_custom_data(i,Color(.90+.23*turn,.95+.12*turn,1.03-.09*turn,1.))
		mm.set_instance_transform(i,pose)
	return mm


static func dress(node: GeometryInstance3D, key: String, mesh: Mesh) -> void:
	if key in TREES:
		if not _foliage.has(key):
			var leaf := ShaderMaterial.new()
			leaf.shader = Leaves
			leaf.set_shader_parameter("leaf_tex",preload("res://scripts/terrain/terrain.gd").tree_texture())
			leaf.set_shader_parameter("species",6 if key=="cn_tree_city_huai" else 7)
			_foliage[key] = leaf
		node.material_override = _foliage[key]
		return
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
