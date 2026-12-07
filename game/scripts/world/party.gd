extends RefCounted
## 兵 —— 部队 / 士兵 数据层（T1「数据层骨架」，不接 UI）。
##
## 合同见 C:\\Brain\\兵\\事实.md §接口合同。崔的 main.gd 只准调这 8 个函数：
##     load_table / add_soldier / remove_soldier / count / avg_morale / get_soldier / to_dict / from_dict
## 其余 public 成员是**扩展**（max_size / morale_band / flee_chance 等），崔可以不调，
## 但调了也不会越界——它们只碰本类自己的数据，不摸 main.gd、不摸场景节点。
##
## 规格来源：Desktop\\文工作区\\机制\\01_部队与辎重_V0.1.md
## 数据来源：res://data/generated/troops.json（tools/test/gen_troops.py 从兵种表生成，别手改）
##
## 一组士兵 = Array[Dictionary]，每项：
##     {id, name, age, tier, morale, skills:{}, equip:{}, template, exp, origin, known}
## 合同里列了前 7 个；后 4 个是 01 §2 的字段（模板/经验/籍贯/是否进 known_people）。

## 01 §1：带兵上限 = 10 + 统御×3 + 英雄数×5
const BASE_CAP := 10
const CAP_PER_COMMAND := 3
const CAP_PER_HERO := 5
## 01 §1：英雄上限 ★6
const HERO_CAP := 6
## 01 §3：新兵 16–25 岁；01 §7：70 岁必走
const AGE_MIN := 16
const AGE_RECRUIT_MAX := 25
const AGE_MAX := 70

var soldiers: Array[Dictionary] = []
var heroes: Array = []
var food: Array = []
var gold: int = 0          # 招兵从这里扣钱；由 economy/main 负责同步
var command: int = 0       # 玩家「统御」，决定带兵上限
var rng := RandomNumberGenerator.new()

var _templates: Dictionary = {}   # id -> template dict
var _next_id: int = 1

const SURNAMES := ["王", "李", "张", "刘", "陈", "赵", "魏", "韩", "田", "项",
	"灌", "曹", "周", "吴", "孙", "马", "郑", "冯", "何", "秦"]
const GIVENS := ["大", "二", "三", "小", "石", "山", "河", "虎", "豹", "勇",
	"敢", "安", "定", "平", "强", "壮", "利", "武", "成", "猛"]


# ---------------------------------------------------------------- 合同（8 个）

## 读兵种表。成功 true；失败 false 并打印原因（不抛错，不动已有的表）。
## path 可以是 "res://data/generated/troops.json"，也可以只给 "generated/troops.json"。
func load_table(path: String) -> bool:
	if path.strip_edges() == "":
		printerr("[party] load_table: 路径为空")
		return false
	var p := _resolve(path)
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		printerr("[party] load_table: 打不开 %s（错误码 %d）" % [p, FileAccess.get_open_error()])
		return false
	var txt := f.get_as_text()
	f.close()
	var js: Variant = JSON.parse_string(txt)
	if js == null:
		printerr("[party] load_table: %s 不是合法 JSON" % p)
		return false

	var rows: Array = []
	if typeof(js) == TYPE_DICTIONARY and typeof(js["troops"]) == TYPE_ARRAY:
		rows = js["troops"]
	elif typeof(js) == TYPE_ARRAY:
		rows = js
	else:
		printerr("[party] load_table: %s 里没有 troops 数组" % p)
		return false

	var table := {}
	var bad := 0
	for r in rows:
		if typeof(r) != TYPE_DICTIONARY:
			bad += 1
			continue
		var id := str(r.get("id", ""))
		var nm := str(r.get("name", ""))
		var tier := int(r.get("tier", 0))
		if id == "" or nm == "" or tier < 1 or tier > 6:
			printerr("[party] load_table: 表项不合法 %s" % str(r))
			bad += 1
			continue
		table[id] = {
			"id": id,
			"name": nm,
			"tier": tier,
			"faction": str(r.get("faction", "")),
			"up_from": str(r.get("up_from", "")),
			"cost": maxi(0, int(r.get("cost", 0))),
			"morale": clampi(int(r.get("morale", 60)), 0, 100),
		}
	if bad > 0:
		printerr("[party] load_table: %d 行不合法，整表拒收（保持旧表）" % bad)
		return false
	if table.is_empty():
		printerr("[party] load_table: %s 里一个兵种都没有" % p)
		return false

	_templates = table
	print("[party] 兵种表 %s：%d 个兵种" % [p, _templates.size()])
	return true


## 招一个兵。返回队伍里那一份 dict（可直接改）；模板不存在 / 钱不够 / 年龄越界返回 {}。
## 年龄由调用方给：随机招兵请先调 roll_age()（16–25）。
func add_soldier(template_id: String, age: int) -> Dictionary:
	if not _templates.has(template_id):
		printerr("[party] add_soldier: 没有兵种 %s" % template_id)
		return {}
	if age < AGE_MIN or age > AGE_MAX:
		printerr("[party] add_soldier: 年龄 %d 不在 %d–%d" % [age, AGE_MIN, AGE_MAX])
		return {}
	var t: Dictionary = _templates[template_id]
	if gold < int(t["cost"]):
		printerr("[party] add_soldier: 钱不够（要 %d，有 %d）" % [int(t["cost"]), gold])
		return {}
	if is_full():
		printerr("[party] add_soldier: 队伍已满（%d 人）" % max_size())
		return {}

	gold -= int(t["cost"])
	var s := {
		"id": "s_%04d" % _next_id,
		"name": _make_name(),
		"age": age,
		"tier": int(t["tier"]),
		"morale": int(t["morale"]),
		"skills": {},
		"equip": {},
		"template": template_id,
		"exp": 0,
		"origin": "",
		"known": false,
	}
	_next_id += 1
	soldiers.append(s)
	return s


## 走一个人（退役 / 阵亡）。返回是否真的走掉了。
func remove_soldier(id: String) -> bool:
	for i in soldiers.size():
		if str(soldiers[i].get("id", "")) == id:
			soldiers.remove_at(i)
			return true
	return false


func count() -> int:
	return soldiers.size()


## 01 §4：部队士气按人数加权 = 个人士气的平均值。空队伍 0.0。
func avg_morale() -> float:
	if soldiers.is_empty():
		return 0.0
	var total := 0.0
	for s in soldiers:
		total += float(int(s.get("morale", 0)))
	return total / float(soldiers.size())


## 返回队伍里那一份（不是副本）——equipment.equip(soldier, ...) 靠它改到真身。
## 别把它存成长期引用；按 id 每次取。没有返回 {}。
func get_soldier(id: String) -> Dictionary:
	for s in soldiers:
		if str(s.get("id", "")) == id:
			return s
	return {}


## 存档用，纯数据（JSON.stringify 能直接吃）。
func to_dict() -> Dictionary:
	return {
		"v": 1,
		"soldiers": soldiers.duplicate(true),
		"heroes": heroes.duplicate(),
		"food": food.duplicate(),
		"gold": gold,
		"command": command,
		"next_id": _next_id,
	}


## 从存档恢复。容忍缺字段（旧档 / 空档 {}）。
func from_dict(d: Dictionary) -> void:
	soldiers.clear()
	heroes.clear()
	food.clear()
	gold = int(d.get("gold", 0))
	command = int(d.get("command", 0))
	_next_id = maxi(1, int(d.get("next_id", 1)))

	var raw: Variant = d.get("soldiers", [])
	if typeof(raw) == TYPE_ARRAY:
		for r in raw:
			if typeof(r) != TYPE_DICTIONARY:
				continue
			var sk: Dictionary = {}
			if typeof(r.get("skills", null)) == TYPE_DICTIONARY:
				sk = r["skills"]
			var eq: Dictionary = {}
			if typeof(r.get("equip", null)) == TYPE_DICTIONARY:
				eq = r["equip"]
			var s := {
				"id": str(r.get("id", "")),
				"name": str(r.get("name", "")),
				"age": clampi(int(r.get("age", AGE_MIN)), AGE_MIN, AGE_MAX),
				"tier": clampi(int(r.get("tier", 1)), 1, 6),
				"morale": clampi(int(r.get("morale", 60)), 0, 100),
				"skills": sk,
				"equip": eq,
				"template": str(r.get("template", "")),
				"exp": int(r.get("exp", 0)),
				"origin": str(r.get("origin", "")),
				"known": bool(r.get("known", false)),
			}
			if s["id"] == "":
				s["id"] = "s_%04d" % _next_id
				_next_id += 1
			soldiers.append(s)

	var raw_h: Variant = d.get("heroes", [])
	if typeof(raw_h) == TYPE_ARRAY:
		for h in raw_h:
			heroes.append(str(h))
	var raw_f: Variant = d.get("food", [])
	if typeof(raw_f) == TYPE_ARRAY:
		for x in raw_f:
			food.append(str(x))


# ---------------------------------------------------------------- 扩展（可选）

## 01 §1：带兵上限。英雄数按上限 6 计，多了不涨。
func max_size() -> int:
	return BASE_CAP + command * CAP_PER_COMMAND + mini(heroes.size(), HERO_CAP) * CAP_PER_HERO


func is_full() -> bool:
	return soldiers.size() >= max_size()


## 01 §4 士气区间 → 行军速度 / 逃兵。给 UI 和行军用。
func morale_band() -> Dictionary:
	var m := avg_morale()
	if m >= 80.0:
		return {"key": "high", "label": "80–100", "speed_mult": 1.05, "deserters": false}
	if m >= 40.0:
		return {"key": "normal", "label": "40–79", "speed_mult": 1.0, "deserters": false}
	if m >= 15.0:
		return {"key": "low", "label": "15–39", "speed_mult": 0.85, "deserters": true}
	return {"key": "rout", "label": "0–14", "speed_mult": 1.0, "deserters": true}


## 01 §4.2 逃跑概率（0–1）。m ≥ 80 绝对不跑；m < 10 无条件跑。
## p = clamp(20 × (59/m)^3.6 / 100)；三个给定点：59→20%、39→88.7%、29→100%。
func flee_chance(morale: int) -> float:
	if morale >= 80:
		return 0.0
	if morale < 10:
		return 1.0
	var p := 20.0 * pow(59.0 / float(morale), 3.6) / 100.0
	return clampf(p, 0.0, 1.0)


## 01 §3：征兵年龄 16–25 随机。
func roll_age() -> int:
	return rng.randi_range(AGE_MIN, AGE_RECRUIT_MAX)


func get_template(template_id: String) -> Dictionary:
	return _templates.get(template_id, {})


func template_ids() -> Array[String]:
	var out: Array[String] = []
	for k in _templates.keys():
		out.append(str(k))
	return out


func has_template(template_id: String) -> bool:
	return _templates.has(template_id)


## 固定随机种子（自检/复现用）。
func seed_rng(n: int) -> void:
	rng.seed = n


# ---------------------------------------------------------------- 内部

func _resolve(path: String) -> String:
	var p := path.strip_edges().replace("\\", "/")
	if p.begins_with("res://") or p.begins_with("user://"):
		return p
	if p.begins_with("data/"):
		p = p.substr(5)
	return "res://data".path_join(p)


func _make_name() -> String:
	return SURNAMES[rng.randi_range(0, SURNAMES.size() - 1)] + GIVENS[rng.randi_range(0, GIVENS.size() - 1)]
