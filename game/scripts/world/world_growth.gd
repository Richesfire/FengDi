extends RefCounted
## 三垣影响学习速度。四象和技能按实践积累，普通兵不会获得个人成长记录。
const Armies := preload("res://scripts/world/world_armies.gd")
const Mastery := preload("res://action/scripts/weapon_mastery.gd")
var mastery := Mastery.new()
const ROOTS := [
	{"id":"ziwei", "name":"紫微垣", "speed":1.2, "focus":"权术", "skills":["统御","管理","战术","口才"]},
	{"id":"taiwei", "name":"太微垣", "speed":1.0, "focus":"技艺", "skills":["工机","工程","医术","战术","强弓"]},
	{"id":"tianshi", "name":"天市垣", "speed":0.8, "focus":"商旅", "skills":["交易","后勤","供给分配","向导"]},
]
const PERSONAL := ["铁骨","强击","强弓","负重","工机","强掷","识人","武器掌握","骑术","盾防","跑动","骑射","巫术","统御","声乐","口才"]
const PARTY := ["战术","医术","后勤","工程","向导","管理","供给分配","掠夺","交易","烹饪"]
const MIXED := ["教练","俘虏管理"]
const ASPECT := {"统御":"魅", "口才":"魅", "交易":"魅", "骑术":"敏", "跑动":"敏", "向导":"敏",
		"强击":"力","铁骨":"力","负重":"力","武器掌握":"力","盾防":"力"}
const BASE := {"力":5, "智":10, "敏":5, "魅":5}
var root := ""
var attributes := BASE.duplicate()
var effort := {}
var levels := {}
var xp := {}
var revision := 0


func roots() -> Dictionary:
	for entry in ROOTS:
		if entry.id == root:
			return entry
	return ROOTS[1]


func select(id: String) -> bool:
	if root != "" or not ROOTS.any(func(row): return row.id == id):
		return false
	root = id
	revision += 1
	return true


func level(skill: String) -> int:
	return int(levels.get(skill, 0))


func skill_limit() -> int:
	return mini(10, floori(float(attributes["智"]) / 10.0))


func advance_attribute(key: String, progress: float) -> void:
	if not attributes.has(key) or not is_finite(progress) or progress <= 0.0:
		return
	var value := float(effort.get(key, 0.0)) + progress
	while attributes[key] < 100:
		var threshold := 20.0 if attributes[key] < 20 else 100.0
		if value < threshold:
			break
		value -= threshold
		attributes[key] += 1
		revision += 1
	effort[key] = value if attributes[key] < 100 else 0.0


func practice(skill: String, difficulty := 1.0) -> void:
	if root == "" or not is_finite(difficulty) or difficulty <= 0.0:
		return
	if skill not in PERSONAL and skill not in PARTY and skill not in MIXED:
		return
	var talent := roots()
	var gain := difficulty * float(talent.speed) * (1.25 if skill in talent.skills else 1.0)
	advance_attribute(ASPECT.get(skill, "智"), gain)
	var value := float(xp.get(skill, 0.0)) + gain
	var rank := level(skill)
	while rank < skill_limit() and value >= (rank + 1) * 10.0:
		value -= (rank + 1) * 10.0
		rank += 1
		levels[skill] = rank
		revision += 1
	xp[skill] = minf(value, (rank + 1) * 10.0) if rank < 10 else 0.0


func weapon_practice(style: String) -> void:
	if root != "" and mastery.earn(style, 1.0 + Mastery.STUDY * level("武器掌握")):
		revision += 1


func snapshot() -> Dictionary:
	return {"v": 1, "root": root, "attributes": attributes.duplicate(), "effort": effort.duplicate(),
			"levels": levels.duplicate(), "xp": xp.duplicate(), "mastery":mastery.points.duplicate()}


func restore(data: Variant) -> bool:
	if not data is Dictionary or data.get("v") != 1 or not data.get("root") is String:
		return false
	if data.root != "" and not ROOTS.any(func(row): return row.id == data.root):
		return false
	for key in ["attributes", "effort", "levels", "xp"]:
		if not data.get(key) is Dictionary:
			return false
		for id in data[key]:
			if key in ["attributes", "effort"]:
				if not BASE.has(id):
					return false
			elif id not in PERSONAL and id not in PARTY and id not in MIXED:
				return false
			var value: Variant = data[key][id]
			if not (value is float or value is int) or not is_finite(value) or value < 0 or value > 110:
				return false
			if key in ["attributes", "levels"] and (not Armies._whole(value, 0) or value > (10 if key == "levels" else 100)):
				return false
	if data.attributes.size() != BASE.size() or not Mastery.valid(data.get("mastery", {})):
		return false
	mastery.points = data.get("mastery", {}).duplicate()
	root = data.root
	attributes = data.attributes.duplicate()
	levels = data.levels.duplicate()
	effort = data.effort.duplicate()
	xp = data.xp.duplicate()
	for key in attributes:
		attributes[key] = int(attributes[key])
	for key in levels:
		levels[key] = int(levels[key])
	revision += 1
	return true
