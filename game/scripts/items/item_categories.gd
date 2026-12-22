extends RefCounted
## 浏览分类与穿戴槽、保管位置分开。集市和行囊使用同一份顺序。
const Gear := preload("res://scripts/world/world_gear.gd")
const NAMES := {"":"全部", "melee":"近战武器", "ranged":"远程武器", "armor":"防具",
	"lining":"内衬和盾牌", "mount":"车马鞍具", "food":"粮食", "material":"材料",
	"books":"行囊和书籍", "misc":"杂货"}


static func of(gear: Gear, id: String) -> String:
	if id in ["cart", "pack"]:
		return "mount"
	if not gear.table.has_item(id):
		return "food"
	match Gear.Profile.kind(id):
		"side", "back", "pole": return "melee"
		"bow", "crossbow", "throw", "arrows": return "ranged"
		"shield": return "lining"
	var slot := gear.slot(id)
	if slot == Gear.Equip.MOUNT_SLOT:
		return "mount"
	if slot == "内衬":
		return "lining"
	if slot != "杂":
		return "armor"
	var row: Dictionary = gear.table.get_item(id)
	var category := str(row.get("category", ""))
	if category in NAMES and category != "":
		return category
	var title := gear.display_name(id)
	if title in ["麻布", "铁料", "皮革", "木材", "生铁"]:
		return "material"
	for token in ["行囊", "背囊", "书", "典籍", "竹简"]:
		if token in title:
			return "books"
	return "misc"
