@tool
extends Node3D
## 只装配显示层。原场景的骨骼、动画、武器挂点和骑乘点继续使用动作源的节点路径。
const Outfit := preload("res://scripts/world/world_outfit.gd")
const Surface := preload("res://scripts/world/actor_surface.gd")
const Contact := preload("res://scripts/world/contact_shade.gd")
const CUTS := [0.0, 24.0, 62.0, 0.0]


func _ready() -> void:
	var horse := get_node_or_null("ma/Skeleton3D") as Skeleton3D
	if horse:
		configure_horse(horse)
		if get_parent() is CharacterBody3D:
			Contact.attach(self,true)
		return
	# 基础外观不预穿任何装备。开局与读档时再由角色的实际装备覆盖。
	var human := get_node_or_null("ren/Skeleton3D") as Skeleton3D
	if human and not human.has_node("RenKnot"):
		Outfit.apply(self, {}, false)
	if human and get_node_or_null(^"../..") is CharacterBody3D:
		Contact.attach(self)


static func configure_horse(horse: Skeleton3D) -> void:
	# 三档都来自同一份无鞍马。统一包围盒使切换距离一致。
	for level in 3:
		var body := horse.get_node("FD_Ma_LOD%d" % level) as MeshInstance3D
		body.custom_aabb = AABB(Vector3(-.9, -.45, -2.15), Vector3(1.8, 3.65, 4.3))
		body.visibility_range_begin = CUTS[level]
		body.visibility_range_end = CUTS[level + 1]
		Surface.horse(body)
		if level==0:
			Surface.mane(horse,body)
