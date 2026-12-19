extends RefCounted
## 每个聚落独立维护有限的招募位置。已入伍士兵只有军队中的兵种数量。
const Armies := preload("res://scripts/world/world_armies.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const Economy := preload("res://scripts/items/economy.gd")
const GP := preload("res://scripts/core/game_paths.gd")
const ORIGINS := [
	{"id": "poor", "name": "寒门", "gold": 300, "desc": "家中余粮不多，带上攒下的铜钱出门。"},
	{"id": "military", "name": "军户", "gold": 1000, "desc": "家中世代从军，长辈为你备下盘缠。"},
	{"id": "merchant", "name": "商户", "gold": 3500, "desc": "家中往来经商，临行分得一笔本钱。"},
]
const CITY := {"capacity": 12, "weights": [60, 28, 10, 2]}
const TOWN := {"capacity": 6, "weights": [80, 20]}
const REFILL := Clock.DAY
const BASE_LIMIT := 10
const PER_COMMAND := 3
const COST_PER_DAY := 1
# 聚落使用开局文化，兵种编号与现任统治者无关。未配兵种的地区留空。
const CULTURES := {
	"秦":"qin", "齐":"qi", "楚":"chu", "项氏":"chu", "沛":"chu", "韩":"han", "赵":"zhao", "燕":"yan", "魏":"wei",
	"箕氏朝鲜":"joseon", "南越":"nanyue", "月氏":"yuezhi", "大宛":"dawan", "巴克特里亚":"bactria",
	"孔雀":"india", "帕提亚":"parthia", "塞琉古":"seleucid", "马其顿":"macedon", "希腊城邦":"greek",
	"罗马":"rome", "迦太基":"carthage", "凯尔特":"celtic", "日耳曼":"germanic", "托勒密埃及":"ptolemy", "库施":"kush",
}
var economy := Economy.new()
var origin := ""
var command := 0
var _clock: Clock
var _armies: Armies
var _units := {}
var _by_culture := {}
var _towns := {}
var _seed := 0
var _expense := 0.0
var _revision := -1
var _count := 0


func _init(clock: Clock, armies: Armies) -> void:
	_clock = clock
	_armies = armies
	_clock.advanced.connect(_charge)


func setup() -> bool:
	_units = _armies.catalog()
	if _units.is_empty() or not economy.load_prices(GP.d("generated/prices.json")):
		return false
	_by_culture.clear()
	for id: String in _units:
		var culture := id.get_slice("_", 0)
		var tier := int(_units[id].tier)
		if not _by_culture.has(culture):
			_by_culture[culture] = {}
		if not _by_culture[culture].has(tier):
			_by_culture[culture][tier] = []
		_by_culture[culture][tier].append(id)
	_seed = RandomNumberGenerator.new().randi()
	return true


func choose(id: String) -> bool:
	if origin.is_empty():
		for row in ORIGINS:
			if row.id == id:
				origin = id
				economy.gold = row.gold
				return true
	return false


func origin_name() -> String:
	for row in ORIGINS:
		if row.id == origin:
			return row.name
	return "尚未选择"


func cost(tier: int) -> int:
	if tier == 1:
		return economy.recruit_cost(1)
	var total := 0
	for step in range(2, tier + 1):
		total += economy.upgrade_cost(step)
	return total * 2


func limit() -> int:
	return BASE_LIMIT + PER_COMMAND * command


func over(extra := 0) -> int:
	if _revision != _armies.revision:
		_count = _armies.soldier_count()
		_revision = _armies.revision
	return maxi(0, _count + extra - limit())


## 按实际超编人时结算。快旅、等待和正常行走都走这条路径。小数余量进档。
func _charge(minutes: float) -> void:
	if origin.is_empty() or over() == 0:
		return
	var amount := _expense + minutes * float(over() * COST_PER_DAY) / Clock.DAY
	var due := floorf(amount + 0.000000001)
	_expense = maxf(0.0, amount - due)
	economy.gold = 0 if due >= economy.gold else economy.gold - int(due)


static func culture_of(town: Dictionary) -> String:
	return CULTURES.get(town.get("faction", town.get("country", "")), "")


func _draw(pool: Dictionary, slot: int, choices: Array) -> Dictionary:
	var gen := 0 if slot >= pool.slots.size() else int(pool.slots[slot].gen) + 1
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed, pool.id, slot, gen])
	# 城心留一位在民坊街口。首位也在两个方向间随机，便于新玩家找到。
	var route := int(choices[rng.randi_range(0, choices.size() - 1)])
	if slot == 0 and not pool.small and choices.has(0) and choices.has(1):
		route = rng.randi_range(0, 1)
	choices.erase(route)
	var weights: Array = TOWN.weights if pool.small else CITY.weights
	var roll := rng.randi_range(1, 100)
	var tier := 1
	for weight: int in weights:
		roll -= weight
		if roll <= 0:
			break
		tier += 1
	var variants: Array = _by_culture[pool.culture][tier]
	var unit: String = variants[rng.randi_range(0, variants.size() - 1)]
	return {"unit": unit, "route": route, "gen": gen, "ready": -1.0}


func _supported(culture: String, small: bool) -> bool:
	if not _by_culture.has(culture):
		return false
	for tier in range(1, 3 if small else 5):
		if not _by_culture[culture].has(tier):
			return false
	return true


## 刷新只在访问该城时计算。世界时间不活跃的远国不会补算兵源。
func visit(town: Dictionary) -> Array:
	var id: String = town.id
	var routes: int = town.routes.size()
	if routes == 0 or id.is_empty():
		return []
	if not _towns.has(id):
		var culture := culture_of(town)
		var small: bool = town.kind == "县治"
		if not _supported(culture, small):
			return []
		_towns[id] = {"id": id, "culture": culture, "small": small, "slots": [], "country": town.faction}
	var pool: Dictionary = _towns[id]
	var now := _clock.country_minutes(pool.country)
	var free := range(routes)
	for entry: Dictionary in pool.slots:
		if entry.ready < 0.0:
			free.erase(entry.route)
	var size := mini(routes, TOWN.capacity if pool.small else CITY.capacity)
	var available := []
	for i in size:
		if i >= pool.slots.size():
			pool.slots.append(_draw(pool, i, free))
		var entry: Dictionary = pool.slots[i]
		if entry.ready >= 0.0:
			if now < entry.ready or free.is_empty():
				continue
			entry = _draw(pool, i, free)
			pool.slots[i] = entry
		if entry.route >= routes:
			if free.is_empty():
				continue
			entry.route = free.pop_back()
		var unit: Dictionary = _units[entry.unit]
		available.append({"town": id, "slot": i, "gen": entry.gen, "route": entry.route,
				"name": unit.name, "tier": unit.tier})
	return available


func _entry(ticket: Dictionary) -> Dictionary:
	var pool: Dictionary = _towns.get(ticket.get("town"), {})
	var index: int = ticket.get("slot", -1)
	if pool.is_empty() or index < 0 or index >= pool.slots.size():
		return {}
	var entry: Dictionary = pool.slots[index]
	if entry.gen != ticket.get("gen") or entry.ready >= 0.0 or entry.route != ticket.get("route"):
		return {}
	return entry


func quote(ticket: Dictionary) -> Dictionary:
	var row := _entry(ticket)
	if row.is_empty():
		return {}
	var unit: Dictionary = _units[row.unit]
	var price := cost(unit.tier)
	var reason := ""
	if origin.is_empty():
		reason = "请先选择出身"
	elif economy.gold < price:
		reason = "还差 %d 钱" % (price - economy.gold)
	return {"unit": row.unit, "name": unit.name, "tier": unit.tier, "faction": unit.faction, "premium": unit.tier >= 2,
			"cost": price, "gold": economy.gold, "limit": limit(), "soldiers": _armies.soldier_count(),
			"over": over(1), "reason": reason}


## 交易只在这里落账。跑出城仅是表现，离城、重载或动画结束均不再加人。
func hire(ticket: Dictionary) -> bool:
	var offer := quote(ticket)
	if offer.is_empty() or offer.reason != "" or offer.cost <= 0:
		return false
	var entry := _entry(ticket)
	if not _armies.add_troops(Armies.PLAYER, entry.unit, 1):
		return false
	economy.gold -= int(offer.cost)
	entry.ready = _clock.country_minutes(_towns[ticket.town].country) + REFILL
	return true


static func empty_snapshot() -> Dictionary:
	return {"v": 1, "origin": "", "gold": 0, "command": 0, "expense": 0.0,
			"seed": RandomNumberGenerator.new().randi(), "towns": {}}


func snapshot() -> Dictionary:
	return {"v": 1, "origin": origin, "gold": economy.gold, "command": command,
			"expense": _expense, "seed": _seed, "towns": _towns.duplicate(true)}


func restore(saved: Variant) -> bool:
	if not saved is Dictionary or saved.get("v") != 1 or not saved.get("towns") is Dictionary:
		return false
	if not Armies._whole(saved.get("seed"), 0) or not Armies._whole(saved.get("gold"), 0) \
			or not Armies._whole(saved.get("command"), 0) or not saved.get("origin") is String:
		return false
	if not saved.origin.is_empty() and not ORIGINS.any(func(row): return row.id == saved.origin):
		return false
	if saved.origin == "" and saved.gold != 0:
		return false
	var fraction: Variant = saved.get("expense")
	if not (fraction is int or fraction is float) or not is_finite(fraction) or fraction < 0 or fraction >= 1:
		return false
	var towns: Dictionary = saved.towns.duplicate(true)
	for id in towns:
		var p: Variant = towns[id]
		if not Armies._id(id) or not p is Dictionary or p.get("id") != id or not p.get("small") is bool \
				or not p.get("slots") is Array or not Armies._id(p.get("country")) or not p.get("culture") is String:
			return false
		if not _supported(p.culture, p.small) or p.slots.size() > (TOWN.capacity if p.small else CITY.capacity):
			return false
		var used := {}
		for row in p.slots:
			if not row is Dictionary or not _units.has(row.get("unit")) or not Armies._whole(row.get("route"), 0) \
					or not Armies._whole(row.get("gen"), 0) or not (row.get("ready") is float or row.get("ready") is int):
				return false
			if not is_finite(row.ready) or (row.ready < 0 and row.ready != -1) or row.unit.get_slice("_", 0) != p.culture \
					or _units[row.unit].tier > (2 if p.small else 4):
				return false
			row.route = int(row.route)
			row.gen = int(row.gen)
			if row.ready == -1:
				if used.has(row.route):
					return false
				used[row.route] = true
	_towns = towns
	origin = saved.origin
	economy.gold = int(saved.gold)
	command = int(saved.command)
	_expense = float(fraction)
	_seed = int(saved.seed)
	_revision = -1
	return true
