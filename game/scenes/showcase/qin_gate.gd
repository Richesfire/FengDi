extends Node3D
## 预览镜头只在此场景内运作。按 F6 直接查看，左侧为菜单预留。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
@export var drift := true
@export_range(.0,1.) var parallax := .29
@onready var lens: Camera3D = $Lens
var _origin: Vector3
var _time := 0.0
var _aim := 0.0
var _lanes: Array[MultiMeshInstance3D] = []

func _ready() -> void:
	_origin=lens.position
	# 经纬一致的方形纹理采样。原地貌图集不带 mip，不改战役导入设置。
	var textures := {}
	for branch in [$Parapet,$River,$Capital,$SouthMarket]:
		for obj in branch.get_children():
			if not obj is MeshInstance3D or not obj.mesh is BoxMesh: continue
			var source := obj.mesh.material as ShaderMaterial
			if not source:continue
			var local := source.duplicate()
			for key in ["strata","grain"]:
				if not textures.has(key):
					var im: Image = source.get_shader_parameter(key).get_image()
					if im.is_compressed():im.decompress()
					im.generate_mipmaps()
					textures[key]=ImageTexture.create_from_image(im)
				local.set_shader_parameter(key,textures[key])
			obj.material_override=local
	lens.look_at($Focus.position)
	for child in $Market.get_children():
		if child is MultiMeshInstance3D:
			_lanes.append(child)
			var people: MultiMesh = child.multimesh.duplicate()
			child.multimesh = people
			people.instance_count=13
			var rng := RandomNumberGenerator.new()
			rng.seed=1567+child.get_index()
			for n in people.instance_count:
				var x := rng.randf_range(-3.4,3.4)
				x=signf(x)*rng.randf_range(2.3,4.5)
				var pos := Vector3(1+x,.065,rng.randf_range(-55.,-34.2))
				people.set_instance_transform(n,Transform3D(Basis(Vector3.UP,rng.randf_range(-PI,PI)).scaled(Vector3.ONE*rng.randf_range(.92,1.05)),pos))
				people.set_instance_custom_data(n,Color(rng.randf(),rng.randf(),rng.randf(),.25 if n<5 else 0.))
			child.material_override = child.material_override.duplicate()
			child.material_override.set_shader_parameter("poses",preload("res://assets/march/poses.res"))

func _process(delta: float) -> void:
	_time+=delta
	if drift and not Ink.reduced_motion:
		var mouse := get_viewport().get_mouse_position()
		var ratio := mouse.x/maxf(1,get_viewport().get_visible_rect().size.x)
		_aim=lerpf(_aim,smoothstep(.61,1.,ratio),1.-exp(-delta*4.0))
		lens.position=_origin+Vector3(_aim*parallax+sin(_time*.14)*.044,sin(_time*.22)*.012,0.)
		lens.look_at($Focus.position)
	for child in _lanes:
		child.material_override.set_shader_parameter("phase",Vector2(_time*.15,_time*.8))
		# 两条行人道各自绕摊位一圈，使用项目已有的步行蒙皮。
		for n in 5:
			var j := n*3+child.get_index()
			var phase := fposmod(float(j)/15.*TAU+_time*.073,TAU)
			var c := cos(phase)
			var s := sin(phase)
			var delta_z := -15.5*s
			var delta_x := 1.7*c
			var loc := Vector3(1.+1.7*s,.066,-50.+15.5*c)
			var facing := Basis(Vector3.UP,atan2(delta_x,delta_z))
			child.multimesh.set_instance_transform(n,Transform3D(facing,loc))
