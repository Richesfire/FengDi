extends RefCounted
## 同一份街坊定位供建筑、招募路线、实体商户和城镇名录使用。所有偏移以城心为原点。
const NAMES := ["安里坊", "长乐坊", "平康坊", "永安坊"]
const SERVICES := [
	["market", "行装铺", "cn_shop", -1, 1],
	["produce", "菜市", "cn_stall", -1, 1],
	["horses", "马贩", "cn_stable", 1, 1],
	["forge", "铁匠铺", "cn_workshop", 1, -1],
	["inn", "客舍", "cn_inn", -1, -1],
	["post", "驿站", "cn_post", 1, -1],
]


static func stall(page: String, title: String, ward: String, at: Vector3, side: float) -> Dictionary:
	return {"page": page, "name": title, "ward": ward, "at": at, "facing": Vector3(-side, 0.0, 0.0)}


static func _props(layout, model: String, x: float, z: float, yaw: float, size := Vector3.ZERO) -> void:
	var at := Vector3(x, layout._ground_y(x, z), z)
	layout._place(model, at, yaw)
	if size != Vector3.ZERO:
		layout._collider(at + Vector3.UP * (size.y * 0.5 - 0.15), size, yaw)


## 两侧留出贯穿的南北直街。坊门和翼墙间有真实开口，四坊各有独立的巷道。
static func build(layout, x: float, z: float, large: bool) -> Dictionary:
	var gates := []
	var shops := []
	var gx := 24.0 if large else 21.0
	var index := 0
	for dir: float in [-1.0, 1.0]:
		for side: float in [-1.0, 1.0]:
			var px := x + side * gx
			var pz := z + dir * 15.0
			var yaw := -side * PI * 0.5
			_props(layout, "cn_ward_gate", px, pz, yaw)
			for edge: float in [-1.0, 1.0]:
				_props(layout, "cn_ward_wall", px, pz + 7.0 * edge, yaw, Vector3(6.0, 2.2, 0.7))
				_props(layout, "cn_lantern", px - side * 2.6, pz + edge * 4.4, yaw)
				_props(layout, "cn_ward_wall", px + side * 3.0, pz + 10.0 * edge, 0.0, Vector3(6.0, 2.2, 0.7))
			_props(layout, "cn_house_a" if index % 3 else "cn_house_d", px + side * 13.0, pz, yaw, Vector3(6.6, 3.8, 5.5))
			_props(layout, "cn_tree_city_huai", px + side * 7.8, pz + 6.0 * dir, 0.0)
			_props(layout, "cn_well" if side == dir else "cn_stele", px + side * 7.5, pz - 6.1 * dir, yaw)
			gates.append({"name": NAMES[index], "x": px, "z": pz, "side": side})
			index += 1
	# 沿街货铺和门前小摊。把柜台放在檐外，玩家可下马与店主直接交谈。
	var sizes := [Vector3(6.8, 4.0, 5.8), Vector3(3.9, 1.5, 3.1), Vector3(6.6, 3.0, 4.6),
			Vector3(7.3, 4.2, 6.0), Vector3(11.0, 6.3, 9.6), Vector3(10.2, 3.8, 7.0)]
	for i in SERVICES.size():
		var row: Array = SERVICES[i]
		var side := float(row[3])
		var dir := float(row[4])
		var px := x + side * (gx + (2.0 if i != 1 else -1.5))
		var pz := z + dir * (51.0 if i in [1, 5] else 35.0)
		var yaw := -side * PI * 0.5
		_props(layout, row[2], px, pz, yaw, sizes[i])
		_props(layout, "cn_wine_flag" if i == 4 else "cn_lantern", px - side * 4.5, pz + dir * 4.5, yaw)
		if i in [1, 2, 4]:
			_props(layout, "cn_stall" if i == 1 else "cn_tree_city_huai", px + side * 2.0, pz + dir * 7.0, yaw)
		var at := px - side * (float(sizes[i].z) * 0.5 + 2.3)
		shops.append(stall(row[0], row[1], "南市" if dir > 0.0 else "北街",
				Vector3(at, layout._ground_y(at, pz), pz), side))
	if large:
		# 咸阳的大市沿原有十字通道布置交易，外郭市墙与门洞保持原址。
		for side: float in [-1.0, 1.0]:
			var sx := x + side * 750.0
			for n in 2:
				var at := sx - side * (12.0 + n * 16.0)
				var pz := z + 134.0
				var row: Array = SERVICES[n if side < 0 else n + 2]
				shops.append(stall(row[0], row[1], "西市" if side < 0 else "东市",
						Vector3(at, layout._ground_y(at, pz), pz), side))
	return {"gates": gates, "shops": shops}
