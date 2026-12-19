extends SceneTree
## 合成坡面：定死 HeightMapShape3D 的索引/方向/偏移
## 3×3 高度图：X 方向 10/20/30 递增；Z 方向每行 +100
## 期望：数据索引 = z*width + x

func _init() -> void:
	var root3 := Node3D.new()
	get_root().add_child(root3)

	var hs := HeightMapShape3D.new()
	hs.map_width = 3
	hs.map_depth = 3
	# 行 0（z=0）：10,20,30 ｜ 行 1（z=1）：110,120,130 ｜ 行 2（z=2）：210,220,230
	hs.map_data = PackedFloat32Array([10, 20, 30, 110, 120, 130, 210, 220, 230])

	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = hs
	# 形状原始跨度 (w-1)=2 单位 → 缩放到 ±500 m；shape 以原点为中心
	cs.scale = Vector3(500.0, 1.0, 500.0)
	cs.position = Vector3.ZERO
	body.add_child(cs)
	root3.add_child(body)

	for i in 4:
		await physics_frame

	var space := root3.get_world_3d().direct_space_state
	print("[合成] 探测（x,z） → 命中 y")
	for z in [-500.0, 0.0, 500.0]:
		for x in [-500.0, 0.0, 500.0]:
			var from := Vector3(x, 1000.0, z)
			var to := Vector3(x, -1000.0, z)
			var q := PhysicsRayQueryParameters3D.create(from, to)
			var hit := space.intersect_ray(q)
			var y := 9999.0
			if not hit.is_empty():
				y = float(hit["position"].y)
			print("[合成] x=%6.0f z=%6.0f → y=%7.1f" % [x, z, y])
	print("[合成] 期望：x=-500..500 对应列 0..2（10/20/30），z=-500..500 对应行 0..2（+0/+100/+200）")
	quit()
