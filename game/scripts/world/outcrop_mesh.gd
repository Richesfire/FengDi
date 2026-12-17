extends RefCounted
## 风化基岩。整块岩体用一组共用节理，台阶上下有窄倒角，岩顶沿同一层理倾斜。
## 不逐三角面随机抬高，避免岩顶出现一圈尖刺。渲染、碰撞共享完整的封闭外壳。
const SIDES := 18


static func make(variant: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 351731+variant*1997
	var phase := rng.randf()*TAU
	var cut := Vector2.from_angle(phase)
	var tilt := rng.randf_range(-0.18,0.18)
	var shear := rng.randf_range(-0.18,0.18)
	var rim := PackedVector2Array()
	var layer := PackedFloat32Array()
	var inset := PackedFloat32Array()
	for i in SIDES:
		var a := (float(i)+rng.randf_range(-0.17,0.17))*TAU/SIDES
		var q := Vector2.from_angle(a)
		var r := pow(pow(absf(q.x),3.4)+pow(absf(q.y),3.4),-1.0/3.4)
		r *= 0.95+0.075*sin(3.0*a+phase)+0.047*cos(5.0*a-phase)+rng.randf_range(-0.041,0.041)
		rim.append(q*r)
		layer.append(0.039*sin(3.0*a+phase)+0.024*cos(a*5.0-phase))
		inset.append(0.12+0.074*sin(2.0*a+phase)+0.045*cos(3.0*a-phase))
	var radii := [0.91,1.0,0.975,0.941,0.93,0.86,0.74,0.43]
	var heights := [-1.15,-0.04,0.27,0.36,0.43,0.69,0.78,0.82]
	var vs := PackedVector3Array()
	var idx := PackedInt32Array()
	for j in radii.size():
		var level := float(heights[j])
		for i in SIDES:
			var radius := float(radii[j])-inset[i]*smoothstep(0.27,0.43,level)
			var q := rim[i]*radius+cut*(level*shear)
			var h := level+q.dot(cut)*tilt+layer[i]*minf(1.0,radius*1.6)
			vs.append(Vector3(q.x,h,q.y))
	var bottom := vs.size()
	vs.append(Vector3(0,-1.17,0))
	var top := vs.size()
	vs.append(Vector3(cut.x*shear*0.85,0.852,cut.y*shear*0.85))
	for i in SIDES:
		var k := (i+1)%SIDES
		for j in radii.size()-1:
			var a := j*SIDES+i
			var b := j*SIDES+k
			idx.append_array(PackedInt32Array([a,b,a+SIDES,b,b+SIDES,a+SIDES]))
		var last := (radii.size()-1)*SIDES
		idx.append_array(PackedInt32Array([k,i,bottom,last+i,last+k,top]))
	# 仅在相邻面夹角较小时共享法线，保留断崖的硬转折。
	var ns := PackedVector3Array()
	var adjacent := []
	for p in vs:
		adjacent.append([])
	for n in range(0,idx.size(),3):
		var a := vs[idx[n]]
		var normal := (vs[idx[n+2]]-a).cross(vs[idx[n+1]]-a).normalized()
		ns.append(normal)
		for j in 3:
			adjacent[idx[n+j]].append(normal)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for n in idx.size():
		var v := idx[n]
		var face := ns[n/3]
		var sum := Vector3.ZERO
		for other: Vector3 in adjacent[v]:
			sum += other*smoothstep(0.36,0.88,face.dot(other))
		st.set_normal((sum.normalized()*0.86+face*0.14).normalized())
		st.add_vertex(vs[v])
	st.index()
	return st.commit()
