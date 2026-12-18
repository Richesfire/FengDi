shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// 与脚下地表共用岩石图层和米制坐标，所有实例共用一个材质。
uniform sampler2DArray stone_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2DArray stone_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
varying vec3 world_p;
varying vec3 face;
varying vec4 region;
varying vec4 detail;

void vertex() {
	// 1 km 分批的包围盒中心离玩家可达约 707 m。用足够的整批范围保留近脚实例，
	// 再让每一小簇在 135 到 245 m 内单独缩入地面，避免整批在眼前突现。
	float local_height = VERTEX.y;
	if (INSTANCE_CUSTOM.a > 0.66) {
		float d = distance(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD);
		VERTEX *= 1.0 - smoothstep(135.0, 245.0, d);
	}
	world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// 非等比缩放下等价于法线矩阵。折面法线、矿色与裂隙遮蔽都由母版烘焙。
	mat3 b = mat3(MODEL_MATRIX);
	vec3 scale2 = vec3(dot(b[0],b[0]), dot(b[1],b[1]), dot(b[2],b[2]));
	face = normalize(b * (NORMAL / max(scale2, vec3(0.001))));
	region = INSTANCE_CUSTOM;
	detail = vec4(COLOR.rgb, local_height);
}

void fragment() {
	vec3 p = world_p;
	vec3 n = normalize(face);
	float distance_m = length(VERTEX);
	float near_detail = 1.0 - smoothstep(35.0, 145.0, distance_m);
	float cobble = step(0.90, region.a);
	float chip = step(0.66, region.a);
	float shale = step(0.40, region.a) * (1.0 - chip);
	float broad = texture(noise_tex, (p.xz + vec2(0.62,-0.37)*p.y)*0.037).r;
	float grain = texture(noise_tex, (p.xy + vec2(0.43,0.75)*p.z)*0.61).r;
	vec3 q = p;
	q.y += 0.29*broad + 0.07*sin(p.x*0.71 + p.z*0.38);
	vec3 w = n*n;
	w *= w;
	w /= max(dot(w, vec3(1.0)), 0.001);
	float scale = mix(0.235, 0.78, chip);
	vec3 x = vec3(q.zy*scale, 6.0);
	vec3 y = vec3(q.xz*scale, mix(5.0,4.0,cobble));
	vec3 z = vec3(q.xy*scale, 6.0);
	vec3 tile = texture(stone_tex,x).rgb*w.x + texture(stone_tex,y).rgb*w.y + texture(stone_tex,z).rgb*w.z;
	vec3 relief = vec3(0.0);
	if (distance_m < 145.0) {
		vec2 nx = texture(stone_normal,x).xy*2.0-1.0;
		vec2 ny = texture(stone_normal,y).xy*2.0-1.0;
		vec2 nz = texture(stone_normal,z).xy*2.0-1.0;
		relief = vec3(0.0,nx.y,nx.x)*w.x + vec3(ny.x,0.0,ny.y)*w.y + vec3(nz,0.0)*w.z;
		relief -= n*dot(relief,n);
	}
	// 只在层状露头侧面补断续细纹，避免每块都出现等宽的水平腰线。
	float bed = q.y*1.31 + 0.034*q.x - 0.071*q.z + grain*0.085;
	float lip = abs(fract(bed)-0.5);
	float vein = (1.0 - smoothstep(0.012,0.087,lip)) * smoothstep(0.38,0.69,broad+0.13*grain);
	float crack = vein*shale*(1.0 - abs(n.y))*near_detail;
	vec3 foundation = mix(vec3(0.139,0.134,0.127), vec3(0.350,0.337,0.314), broad);
	vec3 rock = mix(foundation, tile*1.43, 0.55);
	rock *= (0.81 + detail.g*0.38) * (0.91 + detail.b*0.19) * (0.85 + 0.31*grain) * (1.0 - 0.32*crack);
	float base_height = mix(0.14, 0.022, chip);
	float extent = mix(0.37, 0.14, chip);
	float soil = 1.0 - smoothstep(base_height, base_height+extent, detail.a + (grain-0.5)*extent*0.79);
	vec3 dust = mix(vec3(0.117,0.090,0.057), vec3(0.197,0.164,0.111), broad);
	rock = mix(rock, dust, soil * (0.26 + 0.19*max(n.y,0.0)) * (1.0-cobble));
	float occlusion = mix(0.26, 1.0, detail.r) * (1.0 - 0.22*soil);
	float wet = cobble*(0.32 + 0.48*soil);
	ALBEDO = rock * region.rgb * mix(0.81,1.0,occlusion) * (1.0 - wet*0.29);
	vec3 micro = n + relief*near_detail*mix(0.44,0.19,cobble);
	// 被风化的棱面有微小朝天斜面，保留背光面的明暗与裂隙，同时避免整面死黑。
	micro.y += (1.0-n.y*n.y) * (0.09 + 0.12*detail.b);
	NORMAL = normalize(mat3(VIEW_MATRIX) * micro);
	AO = mix(0.51,1.0,occlusion);
	ROUGHNESS = 0.93 - wet*0.41;
	SPECULAR = 0.17 + wet*0.26;
}
