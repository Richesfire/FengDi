extends RefCounted
## 《锋镝》裸岩。八组可编辑母版在人工模型源文件 / 锋镝_世界地貌 / 裸岩。
## 每组一个共享网格。前六组碰撞直接取可见三角面，最后两组仅近景点缀。
const SOLID_COUNT := 6
const MESHES := [
	preload("res://assets/rocks/granite_crown.res"),
	preload("res://assets/rocks/granite_split.res"),
	preload("res://assets/rocks/fault_fin.res"),
	preload("res://assets/rocks/fault_wedge.res"),
	preload("res://assets/rocks/shale_shelf.res"),
	preload("res://assets/rocks/shale_dip.res"),
	preload("res://assets/rocks/talus_chips.res"),
	preload("res://assets/rocks/bank_pebbles.res"),
]


static func make(variant: int) -> ArrayMesh:
	return MESHES[variant]
