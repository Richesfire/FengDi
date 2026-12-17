extends RefCounted
## 每个装备系列只声明一次用途、挂点动作和外形来稿。价格、需求和负重仍读正式装备表。
# 长杆条目末两列分别为占手数和是否只用上下戳刺。系列只声明动作，不会生成商品。
const FAMILIES := {
	"w_sword":      ["side",   "dao",     "左腰佩带　可配盾，四向出招"],
	"w_greatsword": ["back",   "ias",     "背负　使用双手剑动作"],
	"w_shield":     ["shield", "shield",  "下滚轮切盾　可单持或配单手剑、单手长杆"],
	"w_bow":        ["bow",    "bow",     "配箭后按住左键，松开发射，右键取消"],
	"w_arrow":      ["arrows", "quiver",  "每袋 30 支　R 切换背后或腰间取箭"],
	"w_spear":      ["pole",   "spear",   "单手长杆　可配盾，上戳刺、下戳刺", 1, true],
	"w_polearm":    ["pole",   "polearm", "双手长杆　下刺、上劈、左劈、右劈", 2, false],
	"w_lance":      ["pole",   "lance",   "双手长枪　上戳刺、下戳刺", 2, true],
	"w_javelin":    ["throw",  "javelin", "按住左键准备，松开投出，右键取消"],
}
const REACH := {"side":"switch_left", "back":"switch_up", "bow":"switch_up", "pole":"switch_up",
		"throw":"switch_up", "waist":"switch_down"}


static func profile(id: String) -> Array:
	# 特例允许直接用完整装备 ID 覆盖系列配置。
	return FAMILIES.get(id, FAMILIES.get(id.get_slice("_t", 0), []))


static func kind(id: String) -> String:
	var row := profile(id)
	return "" if row.is_empty() else row[0]


static func primary(id: String) -> bool:
	return kind(id) in REACH and kind(id) != "waist"


static func accepts_shield(id: String) -> bool:
	var row := profile(id)
	return not row.is_empty() and (row[0] == "side" or (row[0] == "pole" and row[3] == 1))


## 长杆共用携行位，动作组由占手数和攻击方式共同决定。
## pole 只给单手矛，polearm 为可劈砍的双手杆，lance 为双手刺枪。
static func pole_style(id: String) -> String:
	var row := profile(id)
	if row.is_empty() or row[0] != "pole":
		return ""
	if row[3] == 1:
		return "pole"
	return "lance" if row[4] else "polearm"


static func thrust_only(id: String) -> bool:
	var row := profile(id)
	return not row.is_empty() and row[0] == "pole" and row[4]


static func description(id: String) -> String:
	var row := profile(id)
	return "" if row.is_empty() else row[2]

