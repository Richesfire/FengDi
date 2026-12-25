extends Node3D
## 主页和独立预览共用场景。按 F6 直接查看，左侧为菜单预留。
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
	preload("res://scenes/showcase/vista_ground.gd").dress([$Parapet,$River,$Capital,$SouthMarket])
	lens.look_at($Focus.position)
	for child in $Market.get_children():
		if child is MultiMeshInstance3D:
			_lanes.append(child)
			var people: MultiMesh = child.multimesh.duplicate()
			child.multimesh = people
			people.instance_count=12
			var rng := RandomNumberGenerator.new()
			rng.seed=1567+child.get_index()
			for n in people.instance_count:
				var x := rng.randf_range(-3.4,3.4)
				x=signf(x)*rng.randf_range(2.7,4.3)
				var pos := Vector3(1+x,.065,rng.randf_range(-55.,-34.2))
				people.set_instance_transform(n,Transform3D(Basis(Vector3.UP,rng.randf_range(-PI,PI)).scaled(Vector3.ONE*rng.randf_range(.92,1.05)),pos))
				people.set_instance_custom_data(n,Color(rng.randf(),rng.randf(),rng.randf(),.25 if n<6 else 0.))
			child.material_override = child.material_override.duplicate()
			child.material_override.set_shader_parameter("poses",preload("res://assets/march/poses.res"))

func _process(delta: float) -> void:
	_time+=delta
	if drift and not Ink.reduced_motion:
		var mouse := get_viewport().get_mouse_position()
		var ratio := mouse.x/maxf(1,get_viewport().get_visible_rect().size.x)
		_aim=lerpf(_aim,smoothstep(.61,1.,ratio),1.-exp(-delta*4.0))
		pan(_aim,get_viewport().get_visible_rect().size.aspect())
	# 各道独立步频，同一道内保留不等间距。衔接点在近处垛墙下和远处门楼后。
	for lane in _lanes.size():
		var child := _lanes[lane]
		var speed := 1.06 + lane*.13
		child.material_override.set_shader_parameter("phase",Vector2(_time*.15,_time*speed/1.52))
		for n in 6:
			var side := -1. if n%2==0 else 1.
			var start := float([4,13,25,31,55,62][n])+lane*8.3+sin(3.1*n+lane)*3.
			var travel := fposmod(start+_time*speed,78.)
			var z := -6.-travel if side<0. else -84.+travel
			var walk := .48+lane*.68
			var x := 1.+side*walk+.105*sin(z*.19+n+lane)
			var bridge := 1.-smoothstep(6.35,7.32,absf(z+26.3))
			var height := lerpf(.065,.45,bridge)
			var facing := Basis(Vector3.UP,atan2(.02*side*cos(z*.19+n+lane),side))
			child.multimesh.set_instance_transform(n,Transform3D(facing,Vector3(x,height,z)))


func pan(amount:float,aspect:float) -> void:
	var offset := maxf(0.,1.778/maxf(.6,aspect)-1.)
	lens.position = _origin + Vector3(amount*parallax*1.32,0.,offset*3.75)
	lens.look_at($Focus.position+Vector3(1.9*amount,0.,0.))
