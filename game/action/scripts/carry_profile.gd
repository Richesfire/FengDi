extends RefCounted
const Keys := preload("res://scripts/input/bindings.gd")
## 唯一数据源是 config/物品配置表.xlsx。换模型、配盾与招式不依赖物品编号前缀。
const Paths := preload("res://scripts/core/game_paths.gd")
const REACH := {"side":"switch_left", "back":"switch_up", "bow":"switch_up", "pole":"switch_up",
		"throw":"switch_up", "crossbow":"switch_up", "waist":"switch_down", "rear":"switch_down"}
const DESC := {
	"side":"单手剑　四向劈刺", "back":"双手剑　四向劈刺",
	"bow":"弓　配箭后按住左键，松开发射，右键取消",
	"crossbow":"弩　左键装填，再按左键瞄准，松开发射",
	"throw":"投掷　按住左键准备，松开投出，右键取消",
	"pole":"单手长杆　上刺、下刺", "lance":"双手长枪　上刺、下刺",
	"polearm":"双手长杆　下刺、上劈、左劈、右劈",
}
static var _rows := {}
static var _names := {}
const PREFIX := {"side":"dsj_", "back":"s_", "pole":"fd_pole_", "lance":"fd_lance_",
	"polearm":"fd_polearm_", "bow":"fd_bow_", "crossbow":"fd_crossbow_", "throw":"fd_throw_", "empty":"fd_fist_"}


static func spec(id: String) -> Dictionary:
	if id == "":
		return {}
	if _rows.is_empty():
		var path := Paths.d("generated/equipment.json")
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not data is Dictionary:
			push_error("找不到装备配置 " + path)
			return {}
		for item: Dictionary in data.get("items", []):
			if item.has("combat"):
				_rows[item.id] = item.combat
				_names[item.id] = item.name
	return _rows.get(id, {})


static func style(id: String, with_shield := false) -> String:
	var row := spec(id)
	if with_shield and row.get("shield_style", "") != "":
		return row.shield_style
	return row.get("style", "")


static func kind(id: String) -> String:
	var hand := style(id)
	return "pole" if hand in ["pole", "lance", "polearm"] else hand


## 士卒和陪练优先使用指定行，再尝试表内其他合用的近战兵器。没有合用的才空手。
static func melee_choice(candidates: Array, riding := false) -> String:
	if _rows.is_empty():
		spec("_init")
	for group: Array in [candidates, _rows.keys()]:
		for id: String in group:
			if kind(id) in ["side", "back", "pole"] and (not riding or mounted(id)):
				return id
	return ""


## 统一动作名。左右防守始终保留，纯刺兵器只替换横向进攻及其连招两端。
static func clip(id: String, shield: bool, state: String) -> String:
	if shield and state.begins_with("block_"):
		return "dun_" + state
	var hand := style(id, shield) if id != "" else "empty"
	if hand == "empty" and state.begins_with("block_"):
		return "fd_fist_block_recover" if state.ends_with("_recover") else "fd_fist_block"
	if state.begins_with("attack_") and thrust_only(id, shield):
		state = state.replace("_left", "_thrust").replace("_right", "_thrust")
	return PREFIX.get(hand, "fd_fist_") + state


static func using_style(name: String) -> Array[String]:
	var out: Array[String] = []
	if _rows.is_empty():
		spec("_init")
	for id: String in _rows:
		if style(id) == name:
			out.append(id)
	return out


static func catalog(query := "") -> Array[String]:
	if _rows.is_empty():
		spec("_init")
	var result: Array[String] = []
	var exact := query.strip_edges().to_lower()
	for id: String in _rows:
		if id == exact or title(id).to_lower() == exact:
			result.push_front(id)
		elif matches(id, query):
			result.append(id)
	return result


static func pair_with(extra: String, preferred := "") -> String:
	var off := kind(extra)
	for group: Array in [[preferred], catalog()]:
		for id: String in group:
			if off == "shield" and accepts_shield(id):
				return id
			if off == "arrows" and kind(id) in ["bow", "crossbow"]:
				return id
	return ""


static func first(style_name: String, preferred := "") -> String:
	if preferred != "" and style(preferred) == style_name:
		return preferred
	var ids := using_style(style_name)
	return "" if ids.is_empty() else ids[0]


static func title(id: String) -> String:
	spec(id)
	return _names.get(id, "")


static func matches(id: String, query: String) -> bool:
	var text := query.strip_edges().replace("　"," ").replace("\t"," ")
	if text.is_empty():
		return true
	var search := "%s %s %s %s" % [title(id), id, description(id), model(id)]
	if kind(id) == "throw":
		search += " 标枪 标枪袋"
	if thrust_only(id):
		search += " 上下刺"
	if primary(id):
		search += " 可骑乘" if mounted(id) else " 限步战"
		if accepts_shield(id):
			search += " 可配盾"
		if style(id) == "polearm":
			search += " 四向劈刺"
	for token in text.split(" ", false):
		if token in ["可配盾", "不可配盾"]:
			if not primary(id) or accepts_shield(id) != (token == "可配盾"):
				return false
			continue
		if search.findn(token) < 0:
			return false
	return true


static func model(id: String) -> String:
	return spec(id).get("model", id)


static func primary(id: String) -> bool:
	return kind(id) in REACH and kind(id) not in ["waist", "rear"]


static func capacity(id: String) -> int:
	return int(spec(id).get("capacity", 0))


static func accepts_shield(id: String) -> bool:
	return spec(id).get("shield_style", "") != ""


static func pole_style(id: String, with_shield := false) -> String:
	var hand := style(id, with_shield)
	return hand if hand in ["pole", "lance", "polearm"] else ""


static func thrust_only(id: String, with_shield := false) -> bool:
	if with_shield and accepts_shield(id):
		return style(id, true) == "pole"
	return spec(id).get("thrust", false)


static func mounted(id: String) -> bool:
	return id.is_empty() or spec(id).get("ride", false)


static func rate(id: String) -> float:
	return float(spec(id).get("rate", 1.0))


static func power(id: String) -> float:
	return float(spec(id).get("power", 1.0))


static func tags(id: String) -> PackedStringArray:
	var row := spec(id)
	var out := PackedStringArray()
	if row.is_empty():
		return out
	if primary(id):
		if accepts_shield(id):
			out.append("可配盾" if style(id) == style(id, true) else "配盾换单手")
		if not mounted(id):
			out.append("限步战")
		if row.brace:
			out.append("架矛")
		if row.couch:
			out.append("骑枪冲刺")
	for label: String in row.tags:
		if not out.has(label):
			out.append(label)
	return out


static func description(id: String) -> String:
	var motion := style(id)
	var body: String = DESC.get(motion, "")
	if motion == "shield":
		body = "下滚轮切盾　格挡时按 %s 盾击" % Keys.caption("kick")
	elif motion == "arrows":
		body = "%s 切换腰侧和后腰" % Keys.caption("arrows")
	if capacity(id) > 0:
		body = "每袋 %d 支　" % capacity(id) + body
	if accepts_shield(id) and style(id) != style(id, true):
		body += "　配盾" + ("上下刺" if style(id, true) == "pole" else "单手剑")
	if primary(id) and (not is_equal_approx(rate(id), 1.0) or not is_equal_approx(power(id), 1.0)):
		body += "　速度 %d%%　伤害 %d%%" % [roundi(rate(id) * 100.0), roundi(power(id) * 100.0)]
	var labels := tags(id)
	return body if labels.is_empty() else body + "　" + "、".join(labels)
