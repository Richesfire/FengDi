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
static var _notes := {}
static var _tiers := {}
static var _origins := {}
static var _uniforms := {}
static var _protection := {}
const CLASSES := {"side":"单手剑","back":"双手剑","pole":"单手长杆","lance":"双手长枪","polearm":"双手长杆",
		"bow":"弓","crossbow":"弩","throw":"投掷","shield":"盾","arrows":"箭袋"}
const TIERS := ["","一阶","二阶","三阶","四阶","五阶","六阶"]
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
		_uniforms = data.get("uniforms", {})
		for item: Dictionary in data.get("items", []):
			if item.has("combat"):
				_rows[item.id] = item.combat
				_names[item.id] = item.name
				_notes[item.id] = item.get("description", "")
				_tiers[item.id] = int(item.tier)
				_origins[item.id] = item.get("origin", "通用")
			elif item.get("kind") == "armor" and item.get("slot") != "马甲":
				_protection[item.id] = .2 * item.head + .6 * item.body + .2 * item.leg
	return _rows.get(id, {})


## 名册、野战、掉落和打造取同一行。配发顺序只与兵种编号和本队序号有关。
static func issue_for(unit: String, serial: int) -> Dictionary:
	if unit.is_empty():
		return {}
	if _rows.is_empty():
		spec("_init")
	var options: Array = _uniforms.get(unit, [])
	return {} if options.is_empty() else options[posmod(serial, options.size())].duplicate(true)


static func armor_total(wear: Dictionary) -> float:
	if _rows.is_empty():
		spec("_init")
	var total := 0.0
	for id: String in wear.values():
		total += float(_protection.get(id, 0.0))
	return total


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


static func tier(id: String) -> String:
	spec(id)
	return TIERS[_tiers.get(id,0)]


static func note(id: String) -> String:
	spec(id)
	return _notes.get(id,"")


## 在狭窄的行囊与试装栏先列出直接可比较的数值。完整说明保留操作、佩挂与工艺。
static func summary(id: String) -> String:
	var motion := style(id)
	var label: String = CLASSES.get(motion,"")
	if motion == "shield":
		return "盾　·　格挡时按 %s 盾击" % Keys.caption("kick")
	if motion == "arrows":
		return "箭伤 %d%%　初速 %d%%" % [roundi(power(id)*100),roundi(velocity(id)*100)]
	var text := "%s　速度 %d%%　伤害 %d%%" % [label,roundi(rate(id)*100),roundi(power(id)*100)]
	if motion in ["bow","crossbow","throw"]:
		text += "　初速 %d%%" % roundi(velocity(id)*100)
	return text


static func matches(id: String, query: String) -> bool:
	var text := query.strip_edges().replace("　"," ").replace("\t"," ")
	if text.is_empty():
		return true
	var search := "%s %s %s %s %s %s %s %s T%d" % [title(id), id, description(id), model(id), note(id),
			CLASSES.get(style(id),""), tier(id), _origins.get(id,""),_tiers.get(id,0)]
	if kind(id) == "throw":
		search += " 标枪 标枪袋"
	if kind(id) == "arrows":
		search += " 箭袋 箭矢 矢箙"
	if kind(id) == "shield":
		search += " 盾牌"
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
		if token in ["可骑乘","限步战","架矛","骑枪冲刺"]:
			if not primary(id):
				return false
			if token in ["可骑乘","限步战"] and mounted(id) != (token == "可骑乘"):
				return false
			if token == "架矛" and not spec(id).brace or token == "骑枪冲刺" and not spec(id).couch:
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


static func velocity(id: String) -> float:
	return float(spec(id).get("velocity", 1.0))


## 箭袋与弓弩各调一次。投矛不读取同一携行栏里的备用箭袋。
static func shot_speed(weapon: String, quiver: String) -> float:
	return velocity(weapon) * (velocity(quiver) if kind(weapon) in ["bow", "crossbow"] else 1.0)


static func ammo_power(weapon: String, quiver: String) -> float:
	return power(quiver) if kind(weapon) in ["bow", "crossbow"] else 1.0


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
	if motion == "arrows" and not is_equal_approx(power(id), 1.0):
		body += "　箭伤 %d%%" % roundi(power(id)*100.0)
	if not is_equal_approx(velocity(id), 1.0):
		body += "　初速 %d%%" % roundi(velocity(id)*100.0)
	var labels := tags(id)
	return body if labels.is_empty() else body + "　" + "、".join(labels)
