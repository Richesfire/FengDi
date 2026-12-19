@tool
extends Node3D
## 只装配显示层。原场景的骨骼、动画、武器挂点和骑乘点继续使用动作源的节点路径。
const Outfit := preload("res://scripts/world/world_outfit.gd")
const CHESTNUT := preload("res://assets/actors/ma_chestnut.scn")


func _ready() -> void:
	var horse := get_node_or_null("ma/Skeleton3D") as Skeleton3D
	if horse:
		if not horse.has_node("Chestnut"):
			horse.add_child(CHESTNUT.instantiate())
		horse.get_node("马").hide()
		return
	# 基础外观不预穿任何装备。开局与读档时再由角色的实际装备覆盖。
	var human := get_node_or_null("ren/Skeleton3D") as Skeleton3D
	if human and not human.has_node("RenKnot"):
		Outfit.apply(self, {}, false)
