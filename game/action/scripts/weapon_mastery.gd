extends RefCounted
## 兵器熟练度独立于星宿技能。只在出招时确定该招的节拍，不在每个物理步重算等级。
const KEYS := ["side", "back", "pole", "bow", "crossbow", "throw", "empty"]
const NAMES := {"side":"单手", "back":"双手", "pole":"长杆", "bow":"弓", "crossbow":"弩", "throw":"投掷", "empty":"空手"}
const LIMIT := 300
const RAISE := 0.18
const STRIKE := 0.06
const RECOVER := 0.09
const STUDY := 0.05
const BY_TIER := [0, 0, 40, 80, 120, 160, 200]
var points := {}
var base := 0


static func family(style: String) -> String:
	return "pole" if style in ["polearm", "lance"] else style


static func tier(rank: int) -> int:
	return BY_TIER[clampi(rank, 1, BY_TIER.size()-1)]


## 累积历练曲线。一级从一次命中起步，以后每级多需 0.02 点。
static func threshold(rank: int) -> float:
	return rank * (1.0 + (rank - 1) * .01)


static func valid(data: Variant) -> bool:
	if not data is Dictionary:
		return false
	for key in data:
		var value: Variant = data[key]
		if key not in KEYS or not (value is int or value is float) or not is_finite(value) \
				or value < 0.0 or value > threshold(LIMIT) + .000001:
			return false
	return true


func total(style: String) -> float:
	return float(points.get(family(style), threshold(base)))


func level(style: String) -> int:
	return clampi(floori((sqrt(9801.0 + 400.0 * total(style)) - 99.0) * .5 + .000001), 0, LIMIT)


func fraction(style: String) -> float:
	return float(level(style)) / LIMIT


func earn(style: String, amount := 1.0) -> bool:
	var key := family(style)
	if key not in KEYS or not is_finite(amount) or amount <= 0.0 or level(key) >= LIMIT:
		return false
	points[key] = minf(threshold(LIMIT), total(key) + amount)
	return true
