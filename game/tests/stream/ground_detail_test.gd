extends SceneTree
## 用同一块平底板分离出近地起伏，检查水岸、聚落和三角面高度。
const Grid := preload("res://scripts/terrain/terrain_grid.gd")
const Ground := preload("res://scripts/terrain/ground_detail.gd")
const F := Grid.FINE
const G := Grid.DENSE
var errors := 0


func check(value: bool, reason: String) -> void:
	if not value:
		errors += 1
		push_error(reason)


func _initialize() -> void:
	var h := PackedFloat32Array()
	h.resize(F*F)
	h.fill(412.0)
	var mask := PackedFloat32Array()
	mask.resize(F*F)
	mask.fill(1.0)
	var color := PackedColorArray()
	color.resize(F*F)
	color.fill(Color(.12,.42,.23,.0))
	var bank := PackedFloat32Array()
	bank.resize(F*F)
	var base := [h,color,bank,0]
	var sample := PackedFloat32Array()
	for location: Vector2 in [Vector2(108.6268,34.0566),Vector2(7.765,27.673),Vector2(-101.92,44.816),Vector2(113.978,45.371),Vector2(179.99,-71.0)]:
		var data := Ground.refine(base,location,Vector2i.ZERO,mask)
		var surface: PackedFloat32Array = data[0]
		check(surface.size()==G*G and data[1].size()==G*G and data[2].size()==G*G,"近地数据尺寸")
		check(surface==Ground.refine(base,location,Vector2i.ZERO,mask)[0],"相同坐标重复进场改变地形")
		check(sample!=surface,"不同地理位置出现完全重复地表")
		sample = surface
		var deviation := 0.0
		var short_wave := 0.0
		var count := 0
		for z in range(4,G-4):
			for x in range(5,G-5,2):
				var i := z*G+x
				deviation += absf(surface[i]-412.0)
				short_wave += absf(surface[i]-.5*(surface[i-1]+surface[i+1]))
				count += 1
		print("[地表细节] ",location," 平均起伏 %.3f m，新增中点偏离直线 %.3f m" % [deviation/count,short_wave/count])
		check(deviation/count>.075 and short_wave/count>.015,"加密只产生平滑插值")
		var right: PackedFloat32Array = Ground.refine(base,location,Vector2i.RIGHT,mask)[0]
		for i in G:
			check(surface[i*G+G-1]==right[i*G] and surface[i]==412.0 and surface[(G-1)*G+i]==412.0,"边缘有破口")
	# 在真实交给渲染器的三角形重心检查取高，两个朝向都采样。
	var mesh: Array = Grid.prepare_mesh(sample,Ground.refine(base,Vector2.ZERO,Vector2i.ZERO,mask)[1])[0]
	var vertices: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var peak := 0.0
	for i in range(0,indices.size(),3*43):
		var p := (vertices[indices[i]]+vertices[indices[i+1]]+vertices[indices[i+2]])/3.0
		peak = maxf(peak,absf(Grid.face(sample,p.x,p.z).x-p.y))
	check(peak<.0002,"查询高度偏离渲染三角面")
	for wet in [true,false]:
		bank.fill(1.0 if wet else 0.0)
		mask.fill(1.0 if wet else 0.0)
		var protected_area: PackedFloat32Array = Ground.refine(base,Vector2(108.7,34.3),Vector2i.ZERO,mask)[0]
		check(protected_area.count(412.0)==G*G,"河岸或城内被细节扰动")
	print("[地表细节] ","PASS" if errors==0 else "FAIL"," 三角面最大偏差 ",peak)
	quit(0 if errors==0 else 1)
