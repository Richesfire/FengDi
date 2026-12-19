extends SceneTree
## 以完整河网为基准，验证局部查询的顺序、去重、覆盖范围。
const Rivers := preload("res://scripts/terrain/river_surface.gd")


func _inside(segment: PackedFloat32Array, center: Vector2, scale_m: float) -> bool:
	for i in [0, 2]:
		var x: float = (segment[i] - center.x) * scale_m
		var z: float = (segment[i+1] - center.y) * 110540.0
		if x*x + z*z <= 15000.0 * 15000.0:
			return true
	return false


func _initialize() -> void:
	Rivers.ensure_loaded()
	var all_segments := Rivers.segments()
	var ok := not all_segments.is_empty()
	var mapped := 0
	for cell: Rivers.MapCell in Rivers.map_cells.values():
		mapped += cell.detail.size()
		ok = ok and cell.detail.size()%2==0 and cell.regional.size()%2==0 and cell.overview.size()%2==0
	ok = ok and mapped==all_segments.size()*2
	var tested := 0
	var phantom := 0
	var uphill := 0
	var joints := {}
	var gaps := 0
	for s in all_segments:
		if s[0] == s[2] and s[0]>108.6 and s[0]<109.2 and s[1]>34.2 and s[1]<34.55 and s[4]==100:
			phantom += 1
		if s[6]>s[5]:
			uphill += 1
		for i in 2:
			var point := Vector2(s[2*i],s[2*i+1])
			if joints.has(point) and joints[point]!=s[5+i]:
				gaps += 1
			joints[point] = s[5+i]
	print("[河网] 河段 ",all_segments.size(),"，舆图 ",mapped/2,"，伪补线 ",phantom,"，逆坡 ",uphill,"，共享端点水位差 ",gaps)
	ok = ok and phantom==0 and uphill==0 and gaps==0
	for center: Vector2 in [Vector2(108.81, 34.33), Vector2(109.21, 34.32), Vector2(113.72, 36.0)]:
		var scale_m := 111320.0 * cos(deg_to_rad(center.y))
		var span := Vector2(15000.0 / scale_m, 15000.0 / 110540.0)
		var expected := PackedInt32Array()
		var actual := PackedInt32Array()
		for i in all_segments.size():
			if _inside(all_segments[i], center, scale_m):
				expected.append(i)
		for s in Rivers.nearby_segments(center, span):
			if _inside(s, center, scale_m):
				actual.append(int(s[7]))
		ok = ok and actual == expected
		tested += expected.size()
		print("[河网] ", center, " full=", expected.size(), " indexed=", actual.size())
	ok = ok and tested > 0
	print("[河网索引] ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
