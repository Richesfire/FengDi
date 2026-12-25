extends MultiMeshInstance3D
## 预制草丛共用战役风场。手调范围和密度，避开跑马道或人物落脚点。
@export var extent := Vector2(32.,22.)
@export var count := 1600
@export var height := .65
@export var species := 0
@export var dry := .56
@export var ring := false
@export var seed_value := 147

func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = preload("res://assets/trees/meadow.res").get_item_mesh(species)
	batch.instance_count = count
	var n := 0
	for i in count:
		var pos := Vector3(rng.randf()-.5,0.,rng.randf()-.5)*Vector3(extent.x,1.,extent.y)
		var distance := pos.length()
		if ring and (absf(distance-8.)<1.15 or distance>15.3):
			continue
		var f := rng.randf_range(.68,1.28)
		var h := height*f*(.8+.22*sin(pos.x*2.)+.16*sin(pos.z*2.4))
		var spread := f*clampf(height*1.41,.58,1.28)
		var rot := Basis(Vector3.UP,rng.randf_range(0.,TAU))
		batch.set_instance_transform(n,Transform3D(rot.scaled(Vector3(spread,h,spread)),pos))
		batch.set_instance_custom_data(n,Color(dry,rng.randf_range(.83,1.43),.88,65.))
		n += 1
	batch.visible_instance_count = n
	multimesh = batch
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/meadow.gdshader")
	material_override = mat
