extends RefCounted
## 每个聚落独立维护有限的招募位置。已入伍士兵只有军队中的兵种数量。
const Armies := preload("res://scripts/world/world_armies.gd")
const Clock := preload("res://scripts/world/world_time.gd")
const Economy := preload("res://scripts/items/economy.gd")
const GP := preload("res://scripts/core/game_paths.gd")
# 本地试装与交易测试。恢复正式开局时改回 3_500，已建角色仍读存档余额。
const MERCHANT_START_GOLD := 99_999_999
const ORIGINS := [
	{"id": "poor", "name": "寒门", "gold": 300, "desc": "家中余粮不多，带上攒下的铜钱出门。"},
	{"id": "military", "name": "军户", "gold": 1000, "desc": "家中世代从军，长辈为你备下盘缠。"},
	{"id": "merchant", "name": "商户", "gold": MERCHANT_START_GOLD, "desc": "家中往来经商，临行分得一笔本钱。"},
]
const CITY := {"capacity": 12, "weights": [60, 28, 10, 2]}
const TOWN := {"capacity": 6, "weights": [80, 20]}
const REFILL := Clock.DAY
const STAY_DAYS := 3
const ROTATION_DAYS := 4
const ROTATION := ROTATION_DAYS * Clock.DAY
const BASE_LIMIT := 10
const PER_COMMAND := 3
const COST_PER_DAY := 1
# 聚落用开局兵源，易主时只更换补员时钟。尚无专属兵种树的地区使用独立的乡兵。
const FREE_TOWN := "@local"
const PEI := ["chu_t1_04", "chu_t2_04", "chu_t2_05", "chu_t3_06", "chu_t3_07", "chu_t4_06", "chu_t4_07"]
const JIANGDONG := ["chu_t1_03", "chu_t2_03", "chu_t3_05", "chu_t4_05"]
const CULTURES := {
	"匈奴":"xiongnu", "西域诸国":"dawan", "骊山刑徒军":"qin", "羌":"qiang", "滇":"dian",
	"夜郎":"yelang", "百越":"baiyue", "日本":"wa", "努米底亚":"levy", "纳巴泰":"levy", "玛雅":"levy",
	"秦":"qin", "齐":"qi", "楚":"chu", "项氏":"chu", "沛":"chu", "韩":"han", "赵":"zhao", "燕":"yan", "魏":"wei",
	"箕氏朝鲜":"joseon", "南越":"nanyue", "月氏":"yuezhi", "大宛":"dawan", "巴克特里亚":"bactria",
	"孔雀":"india", "帕提亚":"parthia", "塞琉古":"seleucid", "马其顿":"macedon", "希腊城邦":"greek",
	"罗马":"rome", "迦太基":"carthage", "凯尔特":"celtic", "日耳曼":"germanic", "托勒密埃及":"ptolemy", "库施":"kush",
}
var economy := Economy.new()
var origin := ""
var command := 0
const Regions := preload("res://scripts/world/world_regions.gd")
var regions: Regions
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
				economy.test_purse = id == "merchant" and MERCHANT_START_GOLD > Economy.NORMAL_PURSE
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


## 各坊错日轮换。新来者至少留足三天，之后轮到本批的当地日才离开。
func _turn_at(slot: int, arrival: float) -> float:
	var earliest := ceili(arrival / Clock.DAY) + STAY_DAYS
	return (earliest + posmod(slot - earliest, ROTATION_DAYS)) * Clock.DAY


func _draw(pool: Dictionary, slot: int, choices: Array, skip := 0) -> Dictionary:
	var gen := 0 if slot >= pool.slots.size() else int(pool.slots[slot].gen) + 1
	gen += skip
	var rng := RandomNumberGenerator.new()
	# 归来只补算最后一批。坊口按空缺首次补齐时的批次抽，兵种只依赖最终批次。
	rng.seed = hash([_seed, pool.id, slot, gen-skip])
	# 小镇四坊各留一个近点，大城另外从远处的实际坊门抽人。
	var route := int(choices[rng.randi_range(0, choices.size() - 1)])
	if pool.get("quarters", false) and slot < 4:
		var near := []
		for point: int in choices:
			if (pool.small and point / 2 == slot) or (not pool.small and point < 12 and point % 4 == slot):
				near.append(point)
		if not near.is_empty():
			route = int(near[rng.randi_range(0, near.size() - 1)])
	elif slot == 0 and not pool.small and choices.has(0) and choices.has(1):
		route = rng.randi_range(0, 1)
	choices.erase(route)
	if gen > 0:
		rng.seed = hash([_seed,pool.id,slot,gen,"unit"])
	var weights: Array = TOWN.weights if pool.small else CITY.weights
	var roll := rng.randi_range(1, 100)
	var tier := 1
	for weight: int in weights:
		roll -= weight
		if roll <= 0:
			break
		tier += 1
	var variants: Array = _by_culture[pool.culture][tier]
	if pool.culture == "chu":
		match pool.get("source", ""):
			"沛": variants = variants.filter(func(id): return id in PEI)
			"项氏": variants = variants.filter(func(id): return id in JIANGDONG)
			"楚": variants = variants.filter(func(id): return id not in PEI and id not in JIANGDONG)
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
	var owner: String = town.get("faction", town.get("country", ""))
	if regions != null:
		owner = regions.place(id).get("country", owner)
	if owner.is_empty():
		owner = FREE_TOWN
	if not _towns.has(id):
		var source: String = regions.recruitment_source(id) if regions != null else ""
		if source == "":
			source = owner
		var culture: String = CULTURES.get(source, "levy")
		var small: bool = town.kind == "县治"
		if not _supported(culture, small):
			return []
		_towns[id] = {"id": id, "culture": culture, "source": source, "small": small,
				"slots": [], "country": owner}
	var pool: Dictionary = _towns[id]
	pool["quarters"] = town.get("wards", []).size() == routes and routes >= (8 if pool.small else 12)
	if pool.country != owner:
		transfer_clock(id, owner)
	var now := _now(pool.country)
	var free := range(routes)
	for entry: Dictionary in pool.slots:
		if entry.ready < 0.0:
			free.erase(entry.route)
	var size := mini(routes, TOWN.capacity if pool.small else CITY.capacity)
	# 几个坊口在不同时间空出时，先到期的应募者先择位。无论玩家何时再来都得到相同的名单。
	var due_slots := []
	for i in mini(size,pool.slots.size()):
		var at: float = pool.slots[i].ready
		if at >= 0.0 and now >= at:
			due_slots.append(i)
	if not due_slots.is_empty():
		due_slots.sort_custom(func(a,b):
			var x: float = pool.slots[a].ready
			var y: float = pool.slots[b].ready
			return a < b if x == y else x < y)
		for i: int in due_slots:
			if free.is_empty():
				break
			var first := _turn_at(i,pool.slots[i].ready)
			var cycles := maxi(0,floori((now-first)/ROTATION)+1)
			var fresh := _draw(pool,i,free,cycles)
			fresh["turn"] = first+cycles*ROTATION
			pool.slots[i] = fresh
	var available := []
	for i in size:
		if i >= pool.slots.size():
			var newcomer := _draw(pool, i, free)
			newcomer["turn"] = _turn_at(i, now)
			pool.slots.append(newcomer)
		var entry: Dictionary = pool.slots[i]
		if entry.ready >= 0.0:
			continue
		elif now >= entry.turn:
			# 始终沿用原有坊口。隔年再来直接跳至当前批次，不逐日生成离场的人。
			var cycles := 1 + floori((now-entry.turn)/ROTATION)
			var due: float = entry.turn + cycles*ROTATION
			entry = _draw(pool, i, [entry.route], cycles-1)
			entry["turn"] = due
			pool.slots[i] = entry
		if entry.route >= routes:
			if free.is_empty():
				continue
			entry.route = free.pop_back()
		var unit: Dictionary = _units[entry.unit]
		available.append({"town": id, "slot": i, "gen": entry.gen, "route": entry.route,
				"name": unit.name, "tier": unit.tier, "ward": town.wards[entry.route] if pool.quarters else "民坊"})
	return available


func _now(owner: String) -> float:
	return _clock.minute if owner == FREE_TOWN else _clock.country_minutes(owner)


func transfer_clock(id: String, owner: String) -> void:
	if not _towns.has(id) or owner == "":
		return
	var pool: Dictionary = _towns[id]
	var offset := _now(owner) - _now(pool.country)
	for row: Dictionary in pool.slots:
		if row.ready >= 0.0:
			row.ready = maxf(0.0, row.ready + offset)
		else:
			row.turn = maxf(0.0, row.turn + offset)
	pool.country = owner


func next_refill(id: String) -> int:
	if not _towns.has(id):
		return -1
	var pool: Dictionary = _towns[id]
	var earliest := INF
	for row: Dictionary in pool.slots:
		if row.ready >= 0:
			earliest = minf(earliest, row.ready)
	return maxi(0, ceili(earliest - _now(pool.country))) if is_finite(earliest) else -1


func next_rotation(id: String) -> int:
	if not _towns.has(id):
		return -1
	var pool: Dictionary = _towns[id]
	var earliest := INF
	for row: Dictionary in pool.slots:
		if row.ready < 0:
			earliest = minf(earliest, row.turn)
	return maxi(0, ceili(earliest - _now(pool.country))) if is_finite(earliest) else -1


func remaining(ticket: Dictionary) -> int:
	var entry := _entry(ticket)
	if entry.is_empty():
		return 0
	return ceili(entry.turn - _now(_towns[ticket.town].country))


func _entry(ticket: Dictionary) -> Dictionary:
	var pool: Dictionary = _towns.get(ticket.get("town"), {})
	var index: int = ticket.get("slot", -1)
	if pool.is_empty() or index < 0 or index >= pool.slots.size():
		return {}
	var entry: Dictionary = pool.slots[index]
	if entry.gen != ticket.get("gen") or entry.ready >= 0.0 or entry.route != ticket.get("route") \
			or _now(pool.country) >= entry.turn:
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
	entry.ready = _now(_towns[ticket.town].country) + REFILL
	entry.erase("turn")
	return true


static func empty_snapshot() -> Dictionary:
	return {"v": 1, "origin": "", "gold": 0, "command": 0, "expense": 0.0,
			"seed": RandomNumberGenerator.new().randi(), "towns": {}}


func snapshot() -> Dictionary:
	var data := {"v": 1, "origin": origin, "gold": economy.gold, "command": command,
			"expense": _expense, "seed": _seed, "towns": _towns.duplicate(true)}
	if economy.test_purse:
		data["test_purse"] = true
	return data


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
	if saved.has("test_purse") and (not saved.test_purse is bool or saved.origin != "merchant"):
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
		if p.culture not in CULTURES.values() or not p.get("source", "") is String or not p.get("quarters", false) is bool:
			return false
		if not _supported(p.culture, p.small) or p.slots.size() > (TOWN.capacity if p.small else CITY.capacity):
			return false
		var used := {}
		for i in p.slots.size():
			var row: Variant = p.slots[i]
			if not row is Dictionary or not _units.has(row.get("unit")) or not Armies._whole(row.get("route"), 0) \
					or not Armies._whole(row.get("gen"), 0) or not (row.get("ready") is float or row.get("ready") is int):
				return false
			if not is_finite(row.ready) or (row.ready < 0 and row.ready != -1) or row.unit.get_slice("_", 0) != p.culture \
					or _units[row.unit].tier > (2 if p.small else 4):
				return false
			if row.ready < 0:
				# 旧档保留当前人选，从读档时的当地时钟开始排班。
				var turn: Variant = row.get("turn", _turn_at(i, _now(p.country)))
				if not (turn is float or turn is int) or not is_finite(turn) or turn < 0 or turn > Armies.MAX_EXACT:
					return false
				row["turn"] = float(turn)
			elif row.has("turn"):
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
	economy.test_purse = saved.get("test_purse", false)
	command = int(saved.command)
	_expense = float(fraction)
	_seed = int(saved.seed)
	_revision = -1
	return true
