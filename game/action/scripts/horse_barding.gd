extends RefCounted
## 马身和马甲共用一套骨骼、蒙皮和动作。远处跟随视距降面，不创建第二匹隐藏的马。
const Outfit := preload("res://scripts/world/world_outfit.gd")
const Equipment := preload("res://scripts/items/equipment.gd")
const Paths := preload("res://scripts/core/game_paths.gd")
const Drape := preload("res://action/scripts/barding_motion.gd")
const WARDROBE := "res://assets/actors/ma_barding.res"
static var _library: MeshLibrary
static var _equipment: Equipment


## 接触高度和向前距离都以马蹄之间的地面为原点。只对马体受击应用，不叠加骑手衣甲。
static func incoming(id: String, height: float, forward: float) -> float:
	if id.is_empty():
		return 1.0
	if not _equipment:
		_equipment = Equipment.new()
		if not _equipment.load_tables(Paths.d("generated/equipment.json")):
			_equipment = null
			return 1.0
	var item := _equipment.get_item(id)
	if item.get("slot", "") != Equipment.MOUNT_SLOT:
		return 1.0
	var zone := "body"
	if height < 0.66:
		zone = "leg"
	elif height > 1.31 and forward > 0.58:
		zone = "head"
	return 100.0 / (100.0 + maxf(0.0,float(item[zone])))


static func piece(id: String) -> Mesh:
	if id.is_empty():
		return null
	if not _library:
		_library = load(WARDROBE) as MeshLibrary
	if not _library:
		return null
	var index := _library.find_item_by_name(id)
	return _library.get_item_mesh(index) if index >= 0 else null


static func material() -> Material:
	return Outfit._fitted_piece("qin_body_t4").surface_get_material(0)


static func attach(skeleton: Skeleton3D, id: String) -> MeshInstance3D:
	if not skeleton:
		return null
	var worn := skeleton.get_node_or_null("HorseBarding") as Drape
	if worn and worn.get_meta(&"horse_barding_id", "") == id:
		return worn
	var mesh := piece(id)
	if not mesh:
		if worn:
			skeleton.remove_child(worn)
			worn.queue_free()
		return null
	if not worn:
		var horse := skeleton.get_node("FD_Ma_LOD0") as MeshInstance3D
		worn = Drape.new()
		worn.name = "HorseBarding"
		worn.skin = horse.skin
		worn.skeleton = ^".."
		worn.custom_aabb = horse.custom_aabb
		skeleton.add_child(worn)
	worn.mesh = mesh
	worn.fit(skeleton, material() as StandardMaterial3D, id)
	worn.set_meta(&"horse_barding_id", id)
	return worn
