extends RefCounted
## 玩家界面统一使用三十天一月、十二月一年的游戏历法。
const WorldTime := preload("res://scripts/world/world_time.gd")
const MONTH_NAMES := ["正月", "二月", "三月", "四月", "五月", "六月",
		"七月", "八月", "九月", "十月", "十一月", "十二月"]
const SHICHEN := ["子", "丑", "寅", "卯", "辰", "巳", "午", "未", "申", "酉", "戌", "亥"]
const DIGITS := ["零", "一", "二", "三", "四", "五", "六", "七", "八", "九"]


static func number(n: int) -> String:
	if n <= 0:
		return "零"
	if n < 10:
		return DIGITS[n]
	if n < 20:
		return "十" + (DIGITS[n % 10] if n % 10 > 0 else "")
	if n < 100:
		if n % 10 == 0:
			return DIGITS[int(n / 10)] + "十"
		return DIGITS[int(n / 10)] + "十" + DIGITS[n % 10]
	return str(n)


static func clock_text(clock_min: float) -> String:
	var total := maxf(clock_min, 0.0)
	var day_i := int(total / WorldTime.DAY)
	var hour := fmod(total, WorldTime.DAY) / 60.0
	var day := day_i % 30 + 1
	var month := (day_i / 30) % 12 + 1
	var year := WorldTime.year_text(total)
	var shi := int(floor((hour + 1.0) / 2.0)) % 12
	var date := ("初" if day <= 10 else "") + number(day)
	return "%s %s%s · %s时" % [year, MONTH_NAMES[month - 1], date, SHICHEN[shi]]
