extends SceneTree
## 离线烘焙水位（Godot 侧，用渲染地形的「挖河前高度」）
##
## 用法：godot --headless --path game --script res://tools/bake_water_levels.gd
##
## 读 game/data/generated/water_network.bin（WRN1 v1）→ 每段取中点采样
## height_ll（_river_busy=true，不含河道挖槽）→ level = base − 3 →
## 连通段 running-min → 写回 WRN1 v2。

const BIN := "res://data/generated/water_network.bin"
const DROP := 3.0


func _init() -> void:
	var TG = load("res://scripts/world/terrain_gen.gd")
	TG.ensure_loaded()

	var f := FileAccess.open(BIN, FileAccess.READ)
	if f == null:
		print("[烘水位] 打不开 %s" % BIN)
		quit(1)
		return
	if f.get_buffer(4).get_string_from_ascii() != "WRN1":
		print("[烘水位] 不是 WRN1")
		quit(1)
		return
	var ver := f.get_32()
	var nseg := f.get_32()
	var npts := f.get_32()
	var nriv := f.get_32()
	var flat := f.get_buffer(nseg * 7 * 4).to_float32_array()
	f.close()
	print("[烘水位] 读入 %d 段（ver=%d）" % [nseg, ver])

	var t0 := Time.get_ticks_msec()
	TG._river_busy = true
	# 两端各采一次（只采中点会在坡地上差几十米）
	var base_a := PackedFloat32Array()
	var base_b := PackedFloat32Array()
	base_a.resize(nseg)
	base_b.resize(nseg)
	for i in nseg:
		var o := i * 7
		base_a[i] = TG.height_ll_base(flat[o], flat[o + 1], 6.0)
		base_b[i] = TG.height_ll_base(flat[o + 2], flat[o + 3], 6.0)
		if i % 50000 == 0:
			print("[烘水位]   %d / %d（%d s）" % [i, nseg, (Time.get_ticks_msec() - t0) / 1000])
	TG._river_busy = false
	print("[烘水位] 采样完成 %d 段，用时 %d s" % [nseg, (Time.get_ticks_msec() - t0) / 1000])

	# 段级水位 = 中点地形 − 3；再沿「连通段」做 running-min（下游不回升）
	var lv_a := PackedFloat32Array()
	var lv_b := PackedFloat32Array()
	lv_a.resize(nseg)
	lv_b.resize(nseg)
	for i in nseg:
		lv_a[i] = base_a[i] - DROP
		lv_b[i] = base_b[i] - DROP
	var runs := 0
	var i2 := 0
	while i2 < nseg:
		var j := i2
		while j + 1 < nseg:
			var o1 := j * 7
			var o2 := (j + 1) * 7
			if absf(flat[o1 + 2] - flat[o2]) < 2e-5 and absf(flat[o1 + 3] - flat[o2 + 1]) < 2e-5:
				j += 1
			else:
				break
		# 连通段 i2..j：running-min
		var run := 1e18
		for k in range(i2, j + 1):
			run = minf(run, minf(lv_a[k], lv_b[k]))
			lv_a[k] = run
			lv_b[k] = run
		runs += 1
		i2 = j + 1
	print("[烘水位] running-min：%d 条连通段" % runs)

	# 写回：两端水位都用本段水位；再夹 ≤ base − 1（安全余量）
	var out := flat.duplicate()
	var clamped := 0
	for i3 in nseg:
		var o3 := i3 * 7
		var la := lv_a[i3]
		var lb := lv_b[i3]
		var ca := base_a[i3] - 1.0
		var cb := base_b[i3] - 1.0
		if la > ca:
			la = ca
			clamped += 1
		if lb > cb:
			lb = cb
			clamped += 1
		out[o3 + 5] = la
		out[o3 + 6] = lb
	var g := FileAccess.open(BIN, FileAccess.WRITE)
	if g == null:
		print("[烘水位] 写不了 %s" % BIN)
		quit(1)
		return
	g.store_buffer("WRN1".to_ascii_buffer())
	g.store_32(14)         # 版本 14：平滑 + overrides（改道/补连接）后重烘
	g.store_32(nseg)
	g.store_32(npts)
	g.store_32(nriv)
	g.store_buffer(out.to_byte_array())
	g.close()
	print("[烘水位] 已写回 ver=14，%d 段；夹紧 %d 段；总用时 %d s"
			% [nseg, clamped, (Time.get_ticks_msec() - t0) / 1000])
	quit()
