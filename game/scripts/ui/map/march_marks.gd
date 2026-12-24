extends RefCounted
## 每个战役单独保存地标。大地图、野外罗盘与小地图共享导航目标。
signal changed
const MAX_MARKS := 32
var saved: Array[Dictionary] = []
var active: Dictionary = {}

static func valid(p: Vector2) -> bool:
	return p.is_finite() and absf(p.x)<=180 and absf(p.y)<=85

static func entry(p: Vector2, title: String, id := "") -> Dictionary:
	return {"ll":p,"name":title.strip_edges().left(48),"id":id.left(96)}

static func same(a: Dictionary,b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty(): return false
	if a.id != "" or b.id != "": return a.id==b.id
	return (a.ll as Vector2).distance_squared_to(b.ll)<1e-10

func find(row: Dictionary) -> int:
	for i in saved.size():
		if same(saved[i],row): return i
	return -1

func toggle(row: Dictionary) -> bool:
	if row.is_empty() or not valid(row.ll): return false
	var i := find(row)
	if i>=0:
		saved.remove_at(i)
	elif saved.size()<MAX_MARKS:
		saved.append(row.duplicate())
	else:
		return false
	changed.emit()
	return true

func guide(row: Dictionary) -> void:
	if not row.is_empty() and not valid(row.ll): return
	active = row.duplicate()
	changed.emit()

func arrived(point: Vector2) -> void:
	if not active.is_empty() and (active.ll as Vector2).distance_to(point)<.00001:
		guide({})

static func _pack(mark: Dictionary) -> Dictionary:
	if mark.is_empty(): return {}
	return {"x":mark.ll.x,"y":mark.ll.y,"name":mark.name,"id":mark.id}

func snapshot() -> Dictionary:
	var rows := []
	for row in saved: rows.append(_pack(row))
	return {"marks":rows,"active":_pack(active)}

static func _read(v: Variant) -> Dictionary:
	if not v is Dictionary or typeof(v.get("x")) not in [TYPE_FLOAT,TYPE_INT] or typeof(v.get("y")) not in [TYPE_FLOAT,TYPE_INT]: return {}
	if not v.get("name") is String or not v.get("id") is String: return {}
	var p := Vector2(v.x,v.y)
	if not valid(p): return {}
	return entry(p,v.name,v.id)

func restore(data: Variant) -> void:
	saved.clear()
	active = {}
	if data is Dictionary:
		active = _read(data.get("active"))
		if data.get("marks") is Array:
			for v in data.marks.slice(0,MAX_MARKS):
				var row := _read(v)
				if not row.is_empty() and find(row)<0: saved.append(row)
	changed.emit()
