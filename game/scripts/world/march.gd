extends RefCounted
## 兵 —— 编制与行军（T11，M3「带兵 256」的地基，不接 UI）。
##
## 规格只认两处，一个数都不自己编：
##   Desktop\文工作区\机制\00_时间与世界时钟_V0.2.md §3  五档速度（70/50/40/30/22）
##   Desktop\文工作区\机制\01_部队与辎重_V0.1.md        §1 编制/人数惩罚、§4 士气、§5 会和时间、§6 辎重
## 01/00 里没写的东西一律进 `PENDING`（见文件末尾），代码里按"最保守的解读"实现，并在自检里打印。
##
## 本类不碰 party.gd / main.gd：崔那边这样用（march 只吃数字和 duck-typed party）
##     var m = load("res://scripts/world/march.gd").new()
##     m.speed({"tier": "party", "men": party.count(), "morale": party.avg_morale(),
##              "load": 180.0, "capacity": 150.0})
##     m.speed_for_party(party, {"cart": true, "load": 120.0, "capacity": 150.0})
##
## 「五档」就是 00 §3 那张表，名字与数值都照抄：
##     单人快马轻装 70 / 单人常速 50 / 骑马·少量随从 40 / 带部队步行 30 / 带辎重车 22

const TIERS := [
	{"key": "solo_fast", "label": "单人快马轻装", "km": 70.0},
	{"key": "solo_plain", "label": "单人常速", "km": 50.0},
	{"key": "mounted", "label": "骑马·少量随从", "km": 40.0},
	{"key": "party", "label": "带部队步行", "km": 30.0},
	{"key": "cart", "label": "带辎重车", "km": 22.0},
]

## 01 §1：带兵上限 = 10 + 统御×3 + 英雄数×5；英雄按上限 6 计
const CAP_BASE := 10
const CAP_PER_COMMAND := 3
const CAP_PER_HERO := 5
const HERO_CAP := 6

## 01 §1：每超 10 人，速度 −1 km/天（"带 100 人和带 20 人应该走一样快是不对的"）
const MEN_PER_PENALTY := 10
const PENALTY_PER_STEP := 1.0

## 01 §6 / 04 §1：车 150 负重/辆；背包 25；马 +15 但**必须先装驮具**
const CART_CAPACITY := 150.0
const BACKPACK_CAPACITY := 25.0
const HORSE_CAPACITY := 15.0
const OVERLOAD_SOFT := 1.20      # ≤ +20% 可走，速度 ×0.8
const OVERLOAD_MULT := 0.8
const OVERLOAD_HARD := 1.20      # > +20% 拒绝出发

## 01 §4 士气区间 → 行军系数
const MORALE_HIGH := 80
const MORALE_NORMAL := 40
const MORALE_LOW := 15
const MORALE_HIGH_MULT := 1.05
const MORALE_NORMAL_MULT := 1.0
const MORALE_LOW_MULT := 0.85

## 速度下限：01 没写"最低多少"，但没有下限时 256 人会算成负数
const MIN_KM := 1.0

## 00 §2 / 01 §5：会和时间 = 距离 ÷ 速度，向上取整到 0.5 天
const DAY_STEP := 0.5


# ---------------------------------------------------------------- 五档

## 取哪一档。opts: {cart: bool, party: bool, mounted: bool, fast: bool}
## 优先级：带车 > 带部队 > 骑马 > 单人（快马轻装是单人默认，00 §3 / main.gd 同款）
func tier_of(opts: Dictionary) -> String:
	if bool(opts.get("cart", false)):
		return "cart"
	if bool(opts.get("party", false)):
		return "party"
	if bool(opts.get("mounted", false)):
		return "mounted"
	if bool(opts.get("fast", true)):
		return "solo_fast"
	return "solo_plain"


func base_speed(opts: Dictionary) -> float:
	return km_of(tier_of(opts))


## 某一档的基准速度（70/50/40/30/22）。
func km_of(tier_key: String) -> float:
	for t in TIERS:
		if str(t["key"]) == tier_key:
			return float(t["km"])
	printerr("[march] km_of: 没有档位 %s" % tier_key)
	return 0.0


func label_of(tier_key: String) -> String:
	for t in TIERS:
		if str(t["key"]) == tier_key:
			return str(t["label"])
	return ""


func tier_keys() -> Array:
	var out: Array = []
	for t in TIERS:
		out.append(str(t["key"]))
	return out


# ---------------------------------------------------------------- 编制

## 01 §1：带兵上限。统御与英雄都取非负，英雄数按上限 6 计。
func roster_cap(command: int, heroes: int) -> int:
	return CAP_BASE + maxi(0, command) * CAP_PER_COMMAND \
		+ mini(maxi(0, heroes), HERO_CAP) * CAP_PER_HERO


## 要够到 target 人，还需要多少统御（英雄数给定时）。到不了返回 -1。
## 例：target=256、heroes=6 → 72（320+216+10=256 恰好）。
func command_for_cap(target: int, heroes: int) -> int:
	var rest := target - CAP_BASE - mini(maxi(0, heroes), HERO_CAP) * CAP_PER_HERO
	if rest <= 0:
		return 0
	var c := int(ceil(float(rest) / float(CAP_PER_COMMAND)))
	if roster_cap(c, heroes) < target:
		c += 1
	return c


## 01 §1：每超 10 人 −1 km/天。10 人以内不罚；20 人 −1；256 人 −24。
func size_penalty(men: int) -> float:
	if men <= MEN_PER_PENALTY:
		return 0.0
	return float((men - MEN_PER_PENALTY) / MEN_PER_PENALTY) * PENALTY_PER_STEP


# ---------------------------------------------------------------- 辎重 / 负重

## 车队总载重。tack_horses = **装了驮具**的马数（04 §1：没装马具的马不载货）。
func cargo_capacity(carts: int, tack_horses: int, with_backpack: bool = true) -> float:
	var cap := maxi(0, carts) * CART_CAPACITY + maxi(0, tack_horses) * HORSE_CAPACITY
	if with_backpack:
		cap += BACKPACK_CAPACITY
	return cap


## 载重比。容量 0 且确实有货 → 无限大（也就是装不下）。
func overload_ratio(load: float, capacity: float) -> float:
	if capacity <= 0.0:
		return 0.0 if load <= 0.0 else INF
	return load / capacity


## 01 §6：≤100% 正常；100–120% 速度 ×0.8（可以硬装）；>120% 拒绝出发（返回 0）。
func overload_mult(load: float, capacity: float) -> float:
	if load <= 0.0:
		return 1.0
	var r := overload_ratio(load, capacity)
	if r <= 1.0:
		return 1.0
	if r <= OVERLOAD_SOFT:
		return OVERLOAD_MULT
	return 0.0


## 能不能出发（超重 >20% 就不许走）。
func can_depart(load: float, capacity: float) -> bool:
	return overload_mult(load, capacity) > 0.0


func overload_label(load: float, capacity: float) -> String:
	var r := overload_ratio(load, capacity)
	if r == INF:
		return "装不下（没有载重）"
	if r <= 1.0:
		return "正常"
	if r <= OVERLOAD_SOFT:
		return "超重（速度 ×0.8）"
	return "超重 >20%，拒绝出发"


# ---------------------------------------------------------------- 士气

## 01 §4：80–100 行军 +5%；40–79 正常；15–39 −15%；0–14 溃散。
func morale_mult(morale: float) -> float:
	if morale >= float(MORALE_HIGH):
		return MORALE_HIGH_MULT
	if morale >= float(MORALE_NORMAL):
		return MORALE_NORMAL_MULT
	return MORALE_LOW_MULT


func morale_band(morale: float) -> String:
	if morale >= float(MORALE_HIGH):
		return "high"
	if morale >= float(MORALE_NORMAL):
		return "normal"
	if morale >= float(MORALE_LOW):
		return "low"
	return "rout"


# ---------------------------------------------------------------- 合成

## 行军速度（km/天）。opts:
##   tier: 直接指定档位（给了就无视 cart/party/mounted/fast）
##   cart / party / mounted / fast: 自动选档
##   men: 人数（编制惩罚）  morale: 0–100
##   load / capacity: 辎重载重与载重上限（不给就是空车）
## 返回 0 = 拒绝出发（超重 >20%）。
func speed(opts: Dictionary) -> float:
	var base := 0.0
	var t := str(opts.get("tier", ""))
	if t != "":
		base = km_of(t)
	else:
		base = base_speed(opts)
	if base <= 0.0:
		return 0.0

	var km := maxf(base - size_penalty(int(opts.get("men", 0))), MIN_KM)
	km *= morale_mult(float(opts.get("morale", 60.0)))

	var load := float(opts.get("load", 0.0))
	var cap := float(opts.get("capacity", 0.0))
	var om := overload_mult(load, cap)
	if om <= 0.0:
		return 0.0
	km *= om
	return maxf(km, MIN_KM)


## 用 party 对象直接算（duck typing：只用 count / max_size / avg_morale 三个方法）。
## party.gd 一行没改；崔那边传进来就行。
func speed_for_party(party, opts: Dictionary) -> float:
	var o := opts.duplicate(true)
	o["men"] = party.count()
	if not o.has("morale"):
		o["morale"] = party.avg_morale()
	# 有兵就是"带部队步行"；带了车（cart=true）则档位更高
	if not o.has("party"):
		o["party"] = party.count() > 0
	return speed(o)


## 还会和要几天：距离 ÷ 速度，向上取整到 0.5 天，至少 0.5 天（00 §2 / 01 §5）。
func days_for(distance_km: float, km_per_day: float) -> float:
	if km_per_day <= 0.0:
		return -1.0        # 走不了（拒绝出发）
	if distance_km <= 0.0:
		return DAY_STEP
	var raw := distance_km / km_per_day
	return maxf(ceil(raw / DAY_STEP) * DAY_STEP, DAY_STEP)


## 同一个包里也能一次拿到"几天 + 用哪档"。
func plan(distance_km: float, opts: Dictionary) -> Dictionary:
	var km := speed(opts)
	return {
		"tier": str(opts.get("tier", "")) if opts.has("tier") else tier_of(opts),
		"km_per_day": km,
		"days": days_for(distance_km, km),
		"can_depart": km > 0.0,
		"overload": overload_label(float(opts.get("load", 0.0)), float(opts.get("capacity", 0.0))),
	}


# ---------------------------------------------------------------- 存档（T16 加，给 save_snapshot 用）

## march 目前是**纯计算**（所有输入都从参数进来），没有自己的状态。
## 所以快照里只留版本号 + 一句说明；等"在途/会和时间/分兵"真做出来，状态填这里。
func to_dict() -> Dictionary:
	return {"v": 1, "stateless": true,
		"note": "march.gd 无状态；档位/速度由调用方参数决定"}


## 反向。空档 {} 不炸；现在没有状态可恢复。
func from_dict(_d: Dictionary) -> void:
	pass


# ---------------------------------------------------------------- 待定（文档没写的，别自己编）

## 这些是 01/00 没给数、我按最保守解读实现了的；文/用户拍板后改这里 + 上面常量。
const PENDING := [
	"01 §5「分离期间部队可被截击，概率随区域危险度」——没有任何概率数值，未实现",
	"01 §4「0–14 溃散」只写了逃兵/开局逃跑，没给行军速度；暂沿用 15–39 的 ×0.85",
	"01 §1「每超 10 人 −1 km/天」没写下限；256 人时部队 30−24=6，带车 22−24 会变负，我夹了 1 km/天 的地板",
	"01 §6「车容量 150、马 +15（需驮具）」没写背包与车是否叠加；04 §1 说玩家背包 25，我按'车 + 背包 + 驮马'相加",
	"00 §3 地形/季节修正 speed_mod 恒为 1.0（文档自己说的），未接",
	"01 §5 五条指令（跟随/冲锋/列阵/站定/撤退）是战斗侧状态机，本类不碰",
]
