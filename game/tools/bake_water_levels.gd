extends SceneTree
## 离线重烘。先运行 tools/water/build_water_network.py。可指定 -- --network=临时副本。
## 共用端点只采样一次，按水流方向传播最低水位。保留不同端点的纵坡。
const TG := preload("res://scripts/terrain/terrain_gen.gd")
const BIN := "res://data/generated/water_network.bin"


func _init() -> void:
	var path := BIN
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--network="):
			path = arg.trim_prefix("--network=")
	var f := FileAccess.open(path,FileAccess.READ)
	if f == null or f.get_buffer(4).get_string_from_ascii() != "WRN1":
		quit(1)
		return
	f.get_32()
	var n := f.get_32()
	var points := f.get_32()
	var rivers := f.get_32()
	var flat := f.get_buffer(n*28).to_float32_array()
	f.close()
	if flat.size() != n*7 or n == 0:
		quit(1)
		return
	TG.ensure_loaded()
	var levels := {}
	var ticks := Time.get_ticks_msec()
	for i in n:
		var offset := i*7
		for k in [0,2]:
			var p := Vector2(flat[offset+k],flat[offset+k+1])
			if not levels.has(p):
				levels[p] = minf(TG.height_ll_base(p.x,p.y,0.0)-3.0,TG.base_height(p.x,p.y)-1.01)
		if i%100000==0:
			print("[烘水位] ",i," / ",n,"　",(Time.get_ticks_msec()-ticks)/1000," s")
	# 文件内已按各河链上游到下游排序。跨链汇流按需再传播，直到没有逆坡。
	var passes := 0
	while true:
		var changed := 0
		for i in n:
			var o := i*7
			var a := Vector2(flat[o],flat[o+1])
			var b := Vector2(flat[o+2],flat[o+3])
			if levels[b] > levels[a]:
				levels[b] = levels[a]
				changed += 1
		passes += 1
		if changed == 0:
			break
		if passes >= 128:
			push_error("水位未收敛，保留旧文件")
			quit(1)
			return
	for i in n:
		var o := i*7
		flat[o+5] = levels[Vector2(flat[o],flat[o+1])]
		flat[o+6] = levels[Vector2(flat[o+2],flat[o+3])]
	var g := FileAccess.open(path+".baking",FileAccess.WRITE)
	if g == null:
		quit(1)
		return
	g.store_buffer("WRN1".to_ascii_buffer())
	g.store_32(19)
	g.store_32(n)
	g.store_32(points)
	g.store_32(rivers)
	g.store_buffer(flat.to_byte_array())
	g.close()
	if FileAccess.get_size(path+".baking") != 20+n*28 or DirAccess.rename_absolute(ProjectSettings.globalize_path(path+".baking"),ProjectSettings.globalize_path(path)) != OK:
		quit(1)
		return
	print("[烘水位] PASS  v19　",n," 段　",levels.size()," 节点　",passes," 轮　",(Time.get_ticks_msec()-ticks)/1000," s")
	quit()
