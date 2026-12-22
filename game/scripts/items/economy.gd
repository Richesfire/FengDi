extends RefCounted
## 经济数据层（T12，M1 招兵的钱口袋，不接 UI）。
##
## 规格只认 `05_经济与产业_V0.1.md` **§1–§4**：
##   §1 货币（1 钱 = 1，1000 钱 = 1 负重）
##   §2 钱的出口（招募 30–80、升级 100×n²、买/修装备、买粮 10–40、给钱提士气 20 钱×点×人、置产）
##   §3 钱的入口（战场缴获 300–2000、任务赏金 200–2000、卖战利品）
##   §4 产业（工坊 5000→1500、田庄 3000→900、商号 8000→2200 ±40%）
## **§5 二十等爵是「提案，待确认」，本类一个字没实现**（产业数量上限、爵位折扣都不做）。
##
## 调用示例：
##     var ec = load("res://scripts/items/economy.gd").new()
##     ec.load_prices("res://data/generated/prices.json")
##     ec.gold = party.gold                       # 钱就是同一个数，别两边各存一份
##     var c: int = ec.recruit_cost(1)            # 30
##     var r: Dictionary = ec.buy("qin_helm_t1", 1)   # {ok, paid, ...}
##
## 装备价**不在 prices.json 里**：`price_of()` 直接读 game/data/generated/equipment.json（单一真源）。
## 钱的重量：1000 钱 = 1 负重（05 §1）。

const DATA := "res://data/generated/prices.json"
const EQUIP_DATA := "res://data/generated/equipment.json"

## 05 §1：1000 钱 = 1 负重
const MONEY_PER_WEIGHT := 1000.0

# 仅商户测试档的额外开局资金免负重。普通存档和物品仍按原规则。
const NORMAL_PURSE := 3_500
var test_purse := false
var gold: int = 0
var inventory: Dictionary = {}      # item_id -> 件数

var _cfg: Dictionary = {}
var _food: Dictionary = {}          # id -> price
var _vehicles := {}
var _food_names: Dictionary = {}    # id -> 中文名
var _industry: Dictionary = {}      # id -> {name, cost, income, swing}
var _equip_prices: Dictionary = {}  # 懒加载：item_id -> 价
var _equip_tried := false


# ---------------------------------------------------------------- 合同（10 个）

## 读价格表。成功 true；失败 false 并打印原因（不动已有的表）。
func load_prices(path: String = DATA) -> bool:
	if path.strip_edges() == "":
		printerr("[econ] load_prices: 路径为空")
		return false
	var p := _resolve(path)
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		printerr("[econ] load_prices: 打不开 %s（错误码 %d）" % [p, FileAccess.get_open_error()])
		return false
	var txt := f.get_as_text()
	f.close()
	var js: Variant = JSON.parse_string(txt)
	if typeof(js) != TYPE_DICTIONARY:
		printerr("[econ] load_prices: %s 不是合法 JSON 对象" % p)
		return false

	var cfg: Dictionary = js
	for key in ["currency", "recruit", "upgrade", "gift_morale", "food", "industry"]:
		if not cfg.has(key):
			printerr("[econ] load_prices: 缺 %s 段" % key)
			return false

	var food := {}
	var names := {}
	for row in cfg["food"]:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var id := str(row.get("id", ""))
		var price := int(row.get("price", 0))
		if id == "" or price <= 0:
			printerr("[econ] load_prices: 粮条目不合法 %s" % str(row))
			return false
		food[id] = price
		names[id] = str(row.get("name", id))
	if food.is_empty():
		printerr("[econ] load_prices: 粮食表是空的")
		return false

	var ind := {}
	for row in cfg["industry"]:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var id := str(row.get("id", ""))
		if id == "":
			continue
		ind[id] = {
			"name": str(row.get("name", id)),
			"cost": int(row.get("cost", 0)),
			"income": int(row.get("income", 0)),
			"swing": float(row.get("swing", 0.0)),
		}

	if ind.is_empty():
		printerr("[econ] load_prices: 产业表是空的")
		return false

	var vehicles := {}
	if not cfg.get("vehicles") is Array:
		return false
	for row in cfg.vehicles:
		if not row is Dictionary or row.get("id") not in ["cart","pack"] or vehicles.has(row.id) \
				or not row.get("name") is String or row.name.is_empty() or int(row.get("price",0)) <= 0:
			return false
		vehicles[row.id] = row
	if vehicles.size() != 2:
		return false
	_vehicles = vehicles
	_cfg = cfg
	_food = food
	_food_names = names
	_industry = ind
	print("[econ] 价格表 %s：粮 %d 种 / 产业 %d 类" % [p, _food.size(), _industry.size()])
	return true


## 任何可买的东西的单价：粮 → prices.json；装备 → equipment.json（懒加载）。
## 找不到返回 0 并打印原因（不瞎猜价）。
func price_of(item_id: String) -> int:
	if _cfg.is_empty():
		printerr("[econ] price_of: 还没 load_prices")
		return 0
	if _vehicles.has(item_id):
		return int(_vehicles[item_id].price)
	if _food.has(item_id):
		return int(_food[item_id])
	_ensure_equip()
	if _equip_prices.has(item_id):
		return int(_equip_prices[item_id])
	printerr("[econ] price_of: 不认识的货物 %s（粮/装备都没有）" % item_id)
	return 0


## 招一个人多少钱（05 §2：30–80/人）。按阶位线性：T1=30 … T6=80，和 troops.json 的 cost 同式。
func recruit_cost(tier: int) -> int:
	if not _need_cfg("recruit_cost"): return 0
	var r: Dictionary = _cfg["recruit"]
	var t := clampi(tier, 1, 6)
	var v := int(r.get("base", 30)) + (t - 1) * int(r.get("per_tier", 10))
	return clampi(v, int(r.get("min", 30)), int(r.get("max", 80)))


## 升到 T*n* 要多少钱（05 §2：100 × n²）。
func upgrade_cost(tier: int) -> int:
	if not _need_cfg("upgrade_cost"): return 0
	var u: Dictionary = _cfg["upgrade"]
	var n := clampi(tier, 1, 6)
	return int(u.get("base", 100)) * int(pow(float(n), float(u.get("power", 2))))


## 给钱提士气：05 §2 = 20 钱 × 点数 × 人数（40 人补 20 点 = 16000）。
func morale_gift_cost(points: int, men: int) -> int:
	if not _need_cfg("morale_gift_cost"): return 0
	var g: Dictionary = _cfg["gift_morale"]
	var p := maxi(0, points)
	var m := maxi(0, men)
	return int(g.get("per_point_per_man", 20)) * p * m


## 买：扣钱、进背包。钱不够 / 数量非正 / 不认识的货 → 什么都不改。
## unit 不给就用 price_of()；返回 {ok, paid, unit, gold, ...}。
func buy(item_id: String, qty: int = 1, unit: int = -1) -> Dictionary:
	if qty <= 0:
		return {"ok": false, "reason": "数量必须是正数", "gold": gold}
	var price := unit if unit >= 0 else price_of(item_id)
	if price <= 0:
		return {"ok": false, "reason": "没有价（不认识 %s）" % item_id, "gold": gold}
	var total := price * qty
	if gold < total:
		return {"ok": false, "reason": "钱不够", "unit": price, "need": total,
			"short": total - gold, "gold": gold}
	gold -= total
	inventory[item_id] = int(inventory.get(item_id, 0)) + qty
	return {"ok": true, "paid": total, "unit": price, "gold": gold,
		"have": int(inventory[item_id])}


## 卖：05 §2 卖战利品按 04 §5 的公式（基础价 × 0.5 × (1 + 交易 × 0.03)）。
## 没有那么多件 → 什么都不改，绝不把背包卖成负数。
func sell(item_id: String, qty: int = 1, trade: int = 0) -> Dictionary:
	if qty <= 0:
		return {"ok": false, "reason": "数量必须是正数", "gold": gold}
	var have := int(inventory.get(item_id, 0))
	if have < qty:
		return {"ok": false, "reason": "没那么多（有 %d）" % have, "gold": gold, "have": have}
	var unit := sell_price_of(item_id, trade)
	if unit <= 0:
		return {"ok": false, "reason": "没有价（不认识 %s）" % item_id, "gold": gold}
	gold += unit * qty
	var left := have - qty
	if left <= 0:
		inventory.erase(item_id)
	else:
		inventory[item_id] = left
	return {"ok": true, "earned": unit * qty, "unit": unit, "gold": gold, "have": left}


## 产业年产出（05 §4）。工坊 1500 / 田庄 900 固定；商号 2200 ±40%，**同种子结果相同**。
## kind 收 id（"workshop"）或中文名（"工坊"）。seed 只影响有波动的产业。
func industry_income(kind: String, seed: int = 0) -> int:
	if not _need_cfg("industry_income"): return 0
	var key := _industry_key(kind)
	if key == "":
		printerr("[econ] industry_income: 没有产业 %s" % kind)
		return 0
	var it: Dictionary = _industry[key]
	var base := int(it["income"])
	var swing := float(it["swing"])
	if swing <= 0.0:
		return base
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var mult := 1.0 - swing + 2.0 * swing * rng.randf()   # 0.6 … 1.4
	return roundi(float(base) * mult)


## 存档：钱和背包（价格表是静态数据，不存）。
func to_dict() -> Dictionary:
	return {"v": 1, "gold": gold, "inventory": inventory.duplicate(true)}


## 读档。空档 {} 不炸；负数一律夹到 0。
func from_dict(d: Dictionary) -> void:
	gold = maxi(0, int(d.get("gold", 0)))
	inventory.clear()
	var raw: Variant = d.get("inventory", {})
	if typeof(raw) != TYPE_DICTIONARY:
		return
	for k in raw.keys():
		var n := int(raw[k])
		if n > 0:
			inventory[str(k)] = n


# ---------------------------------------------------------------- 扩展（可选）

## 05 §1：钱的重量（1000 钱 = 1 负重）。
func money_weight(money: int = -1) -> float:
	var g := gold if money < 0 else money
	return float(maxi(0, g)) / MONEY_PER_WEIGHT


## 当前钱包占的负重（同上，读 gold）。
func wallet_weight(balance: int = -1) -> float:
	var amount := gold if balance < 0 else balance
	return money_weight(mini(amount, NORMAL_PURSE) if test_purse else amount)


## 卖价（04 §5 的公式，和 equipment.gd 的 sell_price 同一条）。
func sell_price_of(item_id: String, trade: int = 0) -> int:
	var base := price_of(item_id)
	if base <= 0:
		return 0
	return roundi(float(base) * 0.5 * (1.0 + float(trade) * 0.03))


func can_afford(amount: int) -> bool:
	return gold >= amount


## 进账（缴获 / 赏金 / 产业产出）。返回新余额。
func add_gold(amount: int) -> int:
	if amount > 0:
		gold += amount
	return gold


## 产业投入（05 §4：工坊 5000 / 田庄 3000 / 商号 8000）。
func industry_cost(kind: String) -> int:
	if not _need_cfg("industry_cost"): return 0
	var key := _industry_key(kind)
	return 0 if key == "" else int(_industry[key]["cost"])


func industry_ids() -> Array:
	var out: Array = []
	for k in _industry.keys():
		out.append(str(k))
	return out


func reward_range(key: String) -> Vector2i:
	var table: Dictionary = _cfg.get(key, {})
	return Vector2i(int(table.get("min", 0)), int(table.get("max", 0)))


func food_ids() -> Array:
	var out: Array = []
	for k in _food.keys():
		out.append(str(k))
	return out


func vehicle(id: String) -> Dictionary:
	return _vehicles.get(id, {})


func food_name(item_id: String) -> String:
	return str(_food_names.get(item_id, ""))


## 粮价区间（05 §2：10–40/种）—— 自检和 UI 都用得上。
func food_price_range() -> Array:
	var lo := 1 << 30
	var hi := 0
	for v in _food.values():
		lo = mini(lo, int(v))
		hi = maxi(hi, int(v))
	return [lo, hi]


# ---------------------------------------------------------------- 内部

func _resolve(path: String) -> String:
	var p := path.strip_edges().replace("\\", "/")
	if p.is_absolute_path() or p.begins_with("res://") or p.begins_with("user://"):
		return p
	if p.begins_with("data/"):
		p = p.substr(5)
	return "res://data".path_join(p)


func _need_cfg(who: String) -> bool:
	if _cfg.is_empty():
		printerr("[econ] %s: 还没 load_prices" % who)
		return false
	return true


func _industry_key(kind: String) -> String:
	if _industry.has(kind):
		return kind
	for k in _industry.keys():
		if str(_industry[k]["name"]) == kind:
			return str(k)
	return ""


## 装备价懒加载：只读 equipment.json 的 id/price，不整表复制。
func _ensure_equip() -> void:
	if _equip_tried:
		return
	_equip_tried = true
	var f := FileAccess.open(preload("res://scripts/core/game_paths.gd").d("generated/equipment.json"), FileAccess.READ)
	if f == null:
		return
	var txt := f.get_as_text()
	f.close()
	var js: Variant = JSON.parse_string(txt)
	if typeof(js) != TYPE_DICTIONARY or typeof(js.get("items")) != TYPE_ARRAY:
		return
	for it in js["items"]:
		if typeof(it) != TYPE_DICTIONARY:
			continue
		var id := str(it.get("id", ""))
		var price := int(it.get("price", 0))
		if id != "" and price > 0:
			_equip_prices[id] = price
