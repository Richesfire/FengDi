extends RefCounted
## 兵 —— 全模块快照（T16）。一个存档点装下五本账，restore 反向。
##
## snapshot(party, equipment, inventory, march, economy) → 纯数据字典
## restore(snap, party, equipment, inventory, march, economy) → bool
##
## 为什么单独一个文件：main.gd 现在只存 9 个字段（T1 起就是硬约束，不动它），
## 而五个模块各有 to_dict/from_dict。中间这一层负责"**一次拿全、一次放回**"，
## 崔以后要接存档时只调这两个函数，不用记住五个模块的调用顺序。
##
## 返回形状（键名固定，卡上定的）：
##     { "v": 1,
##       "party":     {...party.to_dict()},
##       "equipment": {...equipment.to_dict()},
##       "inventory": {...inventory.to_dict()},
##       "march":     {...march.to_dict()},
##       "economy":   {...economy.to_dict()} }
##
## 纯数据：能直接 JSON.stringify，能塞进存档、也能跨进程/跨设备搬。
## 不碰 main.gd、不碰各模块的既有签名（只调它们的 to_dict/from_dict）。

const VERSION := 1
const KEYS := ["party", "equipment", "inventory", "march", "economy"]


## 五个模块 → 一个纯数据字典。哪个模块传 null 就跳过（键会缺）。
func snapshot(party, equipment, inventory, march, economy) -> Dictionary:
	var snap := {"v": VERSION}
	var mods := [party, equipment, inventory, march, economy]
	for i in KEYS.size():
		var m = mods[i]
		if m == null:
			continue
		snap[KEYS[i]] = m.to_dict()
	return snap


## 反向：按同一个顺序灌回去。返回 false = 快照不像话（缺 v / 不是字典）。
## 单个模块的 from_dict 是对着自己那份数据重建，没有异常机制，所以这里只做"形状校验"。
func restore(snap: Dictionary, party, equipment, inventory, march, economy) -> bool:
	if typeof(snap) != TYPE_DICTIONARY:
		printerr("[snap] restore: 不是字典")
		return false
	var ver := int(snap.get("v", 0))
	if ver <= 0:
		printerr("[snap] restore: 快照缺版本号")
		return false
	if ver > VERSION:
		printerr("[snap] restore: 快照版本 %d 比本程序(%d) 新，忽略" % [ver, VERSION])
		return false

	var mods := [party, equipment, inventory, march, economy]
	for i in KEYS.size():
		var m = mods[i]
		if m == null:
			continue
		var key: String = KEYS[i]
		var raw: Variant = snap.get(key, null)
		if typeof(raw) != TYPE_DICTIONARY:
			printerr("[snap] restore: 快照缺 %s 段，跳过" % key)
			continue
		m.from_dict(raw)
	return true


## 这个字典像不像一个快照（UI/读档前先问一句）。
func is_snapshot(d: Dictionary) -> bool:
	if typeof(d) != TYPE_DICTIONARY or int(d.get("v", 0)) <= 0:
		return false
	var n := 0
	for k in KEYS:
		if d.has(k):
			n += 1
	return n >= 3


## 快照里都装了哪些模块（缺的不会出现）。
func present(d: Dictionary) -> Array:
	var out: Array = []
	for k in KEYS:
		if d.has(k):
			out.append(k)
	return out
