extends Node3D
## 每景可直接 F6 试镜；嵌入菜单后只由主页传入水平视差。
const Ink := preload("res://scripts/ui/common/palace_ui.gd")
@export var drift := true
@export var travel := .55
@export var look := 1.2
@export var retreat := 4.
@onready var lens: Camera3D = $Lens
var _origin: Vector3
var _aim := 0.
var _time := 0.
var _boats: Array[Node3D] = []

func _ready() -> void:
	_origin = lens.position
	preload("res://scenes/showcase/vista_ground.gd").dress([$Terrain])
	# 岩石是导入场景，只有前景实例使用本景的石材。
	if has_node("Near"):
		for piece in $Near.get_children():
			if piece.has_meta("surface"):
				for part in piece.find_children("*","MeshInstance3D",true,false):
					part.material_override = piece.get_meta("surface")
	if has_node("Fleet"):
		for boat in $Fleet.get_children():
			boat.set_meta("origin",boat.position)
			_boats.append(boat)
	pan(0.,get_viewport().get_visible_rect().size.aspect())


func pan(amount: float, aspect: float) -> void:
	var offset := maxf(0.,1.778/maxf(.6,aspect)-1.)
	lens.position = _origin + Vector3(travel*amount,0.,retreat*offset)
	lens.look_at($Focus.position+Vector3(look*amount,0.,0.))


func _process(delta: float) -> void:
	_time += delta
	if drift and not Ink.reduced_motion:
		var vp := get_viewport()
		var ratio := vp.get_mouse_position().x/maxf(1.,vp.get_visible_rect().size.x)
		_aim = lerpf(_aim,smoothstep(.61,1.,ratio),1.-exp(-delta*6.))
		pan(_aim,vp.get_visible_rect().size.aspect())
	for boat in _boats:
		var t := _time+boat.get_index()*5.89
		var anchor: Vector3 = boat.get_meta("origin")
		boat.position = anchor+Vector3(4.5*sin(t*.092),.056*sin(1.68*t),.35*cos(.61*t))
		boat.rotation.z = .032*sin(1.4*t)
		boat.rotation.x = .018*cos(1.69*t)
