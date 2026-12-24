extends RefCounted
## 地点索引和聚落表。表格按修改时间刷新，渲染和拾取共用同一批坐标。
const GP := preload("res://scripts/core/game_paths.gd")
const TG := preload("res://scripts/terrain/terrain_gen.gd")
var all_sites: Array = []
var _cells: Dictionary = {}
var _loaded := false
var water_sites: Array = []
var rows: Array = []
var by_name := {}
var _by_id := {}
var _owners := {}
var _search := {}
var _native := {}
var _mtime: int = -1
var SETTLE_CFG: String = GP.d("generated/settlements.json")
var visibility_zoom := {}
signal refreshed


## 调试和范围查询按需建索引，日常绘图只读 rows。疑似水面点单独记账，保留表中原坐标。
func ensure_sites() -> void:
	refresh()
	if _loaded or rows.is_empty():
		return
	TG.ensure_loaded()
	for row: Dictionary in rows:
		var lon := float(row["lon"])
		var lat := float(row["lat"])
		var item := {"ll": Vector2(lon, lat), "name": str(row["name"]),
				"lvl": int(row["rank"]), "type": str(row["type"]), "id": str(row["id"])}
		all_sites.append(item)
		if on_water(lon, lat):
			water_sites.append({"ll": item.ll, "name": item.name, "h": TG.dem_at(lon, lat)})
		var key := Vector2i(floori(lon / 0.5), floori(lat / 0.5))
		if not _cells.has(key):
			_cells[key] = []
		(_cells[key] as Array).append(item)
	_loaded = true


## 海陆校验：两份数据互相印证，单看任一份都会误杀。
##   · 高程 < -20 m：深水，掩膜再粗也够判了；
##   · 高程 < 0.5 m 且掩膜判水：浅海/河口（掩膜是 4096，约 10 km 一格，
##     会把崇明、长山这种小岛整格判成水，所以必须让高程同意）。
## 珠三角这种低洼地高程会到 -5 m 上下，但掩膜是陆地，按这条规则不会被误删。
func on_water(lon: float, lat: float) -> bool:
	var h := TG.dem_at(lon, lat)
	if h < -20.0:
		return true
	return h < 0.5 and TG.is_water(lon, lat)


## 视野内的真实聚落（按分数级别过滤）
func sites_in(lon0: float, lat0: float, lon1: float, lat1: float, max_lvl: int) -> Array:
	ensure_sites()
	var out: Array = []
	var gx0 := int(floor(lon0 / 0.5))
	var gx1 := int(floor(lon1 / 0.5))
	var gy0 := int(floor(lat0 / 0.5))
	var gy1 := int(floor(lat1 / 0.5))
	for gy in range(gy0, gy1 + 1):
		for gx in range(gx0, gx1 + 1):
			var key := Vector2i(gx, gy)
			if not _cells.has(key):
				continue
			for it in _cells[key]:
				var ll: Vector2 = it["ll"]
				if ll.x < lon0 or ll.x > lon1 or ll.y < lat0 or ll.y > lat1:
					continue
				if int(it["lvl"]) > max_lvl:
					continue
				out.append(it)
	out.sort_custom(func(a, b) -> bool: return int(a["lvl"]) < int(b["lvl"]))
	return out


func refresh() -> void:
	var t := FileAccess.get_modified_time(SETTLE_CFG)
	if t == _mtime:
		return
	var f := FileAccess.open(SETTLE_CFG, FileAccess.READ)
	if f == null:
		return
	var js: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(js) != TYPE_DICTIONARY:
		return
	if not js.get("settlements") is Array:
		return
	_loaded = false
	_cells.clear()
	all_sites.clear()
	water_sites.clear()
	_mtime = t
	rows = js.settlements
	by_name.clear()
	_by_id.clear()
	_native.clear()
	_search.clear()
	for row in rows:
		var id := str(row.get("id",""))
		if id != "":
			_by_id[id] = row
			_native[id] = row.get("faction")
			var fields := PackedStringArray()
			for field in ["id","name","name_orig","parent","region","kind"]:
				if row.get(field) != null: fields.append(str(row[field]))
			if row.name=="雒阳": fields.append("洛阳")
			_search[id] = " ".join(fields).to_lower()
			if _owners.has(id):
				row.faction = _owners[id]
		by_name[String(row.get("name", ""))] = row
	# 县治/邑的出现倍数：优先用 data/raw/settle_need.json（按 GeoNames 人口 + 地理分块轮转生成），
	# 没有该文件时退回哈希分位
	visibility_zoom.clear()
	var nf := FileAccess.open(GP.d("raw/settle_need.json"), FileAccess.READ)
	if nf != null:
		var njs: Variant = JSON.parse_string(nf.get_as_text())
		nf.close()
		if typeof(njs) == TYPE_DICTIONARY:
			for k in (njs.get("need", {}) as Dictionary):
				visibility_zoom[str(k)] = float(njs["need"][k])
	print("[聚落] 出现倍数表 %d 条" % visibility_zoom.size())
	refreshed.emit()
	print("[聚落] 配置表 %d 条" % rows.size())


## 只覆盖已改变的据点，地图、搜索结果、拾取和出行详情持有同一条记录。
func apply_owners(posts: Dictionary) -> void:
	var changed := false
	for id: String in _owners.keys():
		if not posts.has(id):
			if _by_id.has(id): _by_id[id].faction = _native[id]
			_owners.erase(id)
			changed = true
	for id: String in posts:
		var g: Dictionary = posts[id]
		if g.owner == g.home:
			_owners.erase(id)
		else:
			_owners[id] = g.owner
		if _by_id.has(id) and _by_id[id].get("faction") != g.owner:
			_by_id[id].faction = g.owner
			changed = true
	if changed:
		refreshed.emit()

func by_id(id: String) -> Dictionary:
	return _by_id.get(id,{})

func search(term: String, here: Vector2, nation := "") -> Array:
	var terms := term.to_lower().strip_edges().replace("　"," ").split(" ",false)
	var hits: Array = []
	for row: Dictionary in rows:
		var owner := str(row.get("faction","")) if row.get("faction")!=null else ""
		if nation!="" and nation!=owner: continue
		var hay := str(_search.get(row.id,""))+" "+owner
		var match_all := true
		for token in terms:
			if not hay.contains(token):
				match_all = false
				break
		if not match_all: continue
		var p := Vector2(row.lon,row.lat)
		var rank := 0 if term==str(row.name) else 1 if not term.is_empty() and str(row.name).begins_with(term) else 2
		hits.append([rank,TG.distance_m(here.x,here.y,p.x,p.y),row])
	hits.sort_custom(func(a,b):
		if a[0]!=b[0]: return a[0]<b[0]
		if a[1]!=b[1]: return a[1]<b[1]
		return a[2].id<b[2].id)
	return hits
