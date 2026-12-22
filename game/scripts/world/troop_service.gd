extends RefCounted
## 普通兵沿用兵种栈。每个兵种合计历练，每批伤员只记人数和归队时刻。
const COST := [0, 24, 48, 80, 120, 168, 0]
const MAX_EXACT := 9007199254740991
const RECOVERY_HOURS := 12
var wards := {} # 兵种 → [{at: 世界分钟, n: 人数}]
var _next := INF
var carry := 0 # 尚不足救回一人的救治份额，百分制。分开打几场小仗也能累积。


static func capacity(count: int, need: int) -> int:
	return mini(count, MAX_EXACT / maxi(1,need)) * need


static func gain(group: Dictionary, id: String, need: int, points: int) -> int:
	if need <= 0 or points <= 0 or not group.units.has(id):
		return 0
	var current := int(group.get("training",{}).get(id,0))
	var added := mini(points, capacity(group.units[id],need)-current)
	if added <= 0:
		return 0
	if not group.has("training"):
		group["training"] = {}
	group.training[id] = current + added
	return added


static func spend(group: Dictionary, id: String, points: int) -> void:
	if points <= 0:
		return
	var left := int(group.training[id]) - points
	if left > 0:
		group.training[id] = left
	else:
		group.training.erase(id)
		if group.training.is_empty():
			group.erase("training")


static func split(group: Dictionary, id: String, count: int, need: int) -> int:
	# 调动和阵亡按原人数扣相应历练。升阶则只扣真正消耗的晋升份额。
	var points := int(group.get("training",{}).get(id,0))
	if not points or count <= 0:
		return 0
	var size := int(group.units[id])
	var taken := points if count == size else floori(points * (float(count) / size))
	taken = clampi(taken, maxi(0,points-capacity(size-count,need)),mini(points,capacity(count,need)))
	spend(group,id,taken)
	return taken


func wounded(id := "") -> int:
	var n := 0
	if id == "":
		for key: String in wards:
			n += wounded(key)
	else:
		for row: Dictionary in wards.get(id,[]):
			n += int(row.n)
	return n


func eta(now: float, id := "") -> int:
	var until := _next if id.is_empty() else INF
	if id != "":
		for row: Dictionary in wards.get(id,[]):
			until = minf(until,row.at)
	return maxi(0,ceili(until-now-1e-8)) if is_finite(until) else -1


func admit(id: String, n: int, at: float) -> void:
	if n <= 0:
		return
	_next = minf(_next,at)
	if not wards.has(id):
		wards[id] = []
	for row: Dictionary in wards[id]:
		if row.at == at:
			row.n += n
			return
	wards[id].append({"at":at,"n":n})


func recover(now: float, extra := 0.0) -> int:
	if wards.is_empty() or (extra == 0.0 and now+1e-8 < _next):
		return 0
	var returned := 0
	_next = INF
	for id: String in wards.keys():
		var batches: Array = wards[id]
		for i in range(batches.size()-1,-1,-1):
			var batch: Dictionary = batches[i]
			batch.at -= extra
			if batch.at <= now+1e-8:
				returned += int(batch.n)
				batches.remove_at(i)
			else:
				_next = minf(_next,batch.at)
		if batches.is_empty():
			wards.erase(id)
	return returned


## 旧名册无此段。所有时间与人数先在临时对象里校验，不能与锁定的出场兵重叠。
func restore(data: Variant, group: Dictionary, now: float) -> bool:
	if not data is Dictionary or not data.get("wards") is Dictionary:
		return false
	var fraction: Variant = data.get("carry")
	if not (fraction is int or fraction is float) or not is_finite(fraction) or fraction < 0 or fraction >= 100 or floorf(fraction) != fraction:
		return false
	carry = int(fraction)
	for id in data.wards:
		var rows: Variant = data.wards[id]
		if not group.units.has(id) or not rows is Array or rows.is_empty():
			return false
		var left := int(group.units[id]) - int(group.get("battle",{}).get("units",{}).get(id,0))
		for batch in rows:
			if not batch is Dictionary:
				return false
			var n: Variant = batch.get("n")
			var at: Variant = batch.get("at")
			if not (n is int or n is float) or not is_finite(n) or n < 1 or n > left or floorf(n) != n:
				return false
			if not (at is int or at is float) or not is_finite(at) or at <= now or at > now + RECOVERY_HOURS*60.0 + 1.0:
				return false
			left -= int(n)
			admit(id,int(n),float(at))
	return true
