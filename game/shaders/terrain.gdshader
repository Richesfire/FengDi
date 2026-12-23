shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// 地形表面：独立颜色和法线纹理层按坡度/海拔/干湿混合，再乘顶点色与三平面噪声
uniform sampler2D noise_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray ground_atlas : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2DArray ground_normal : hint_normal, filter_linear_mipmap, repeat_enable;
// 地貌 → 4 张贴图索引的查表（128x1，索引 = lf + mat*32）
uniform sampler2D kind_tex : filter_nearest, repeat_disable;
uniform float normal_strength = 1.55;
uniform vec2 geographic_offset;
uniform float east_scale = 1.0;
varying flat vec3 recipes;
uniform float tex_scale = 0.075;     // 1/米：贴图重复尺度（约 13m 一次）
uniform float tex_strength = 0.80;   // 纹理占最终颜色的比例
uniform float snow_line = 2800.0;
uniform float detail_scale = 0.04;
uniform float mid_scale = 0.11;
uniform float macro_scale = 0.0035;
// 远景宏观色：世界配色图 + 当前地形中心的经纬度（用来把世界坐标换算成经纬度）
uniform int dbg_mode = 0;   // 1=输出 wb（两套贴图权重），2=输出 t0!=t1（id 是否变了）
uniform float veg_center = 0.75;
uniform float far_off = 0.0;   // 1=只用近景纹理、不混远景底图（取证用）
uniform float world_lon = 0.0;
uniform float world_lat = 0.0;
uniform sampler2D world_color : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 world_rect = vec4(-180.0, 90.0, 180.0, -90.0);   // lon0, lat0, lon1, lat1

// —— 城内道路（纹理绘制，不建几何）——
uniform int road_count = 0;
uniform vec4 ward_streets = vec4(0.0); // 中心 xz、局部铺地半径、聚落半径
uniform sampler2D ward_paving : filter_linear_mipmap, repeat_disable;
uniform vec4 road_city_a[8];   // xz=世界中心, z=城 half, w=路宽
uniform vec4 road_city_b[8];   // x=方形环路半径, y=环路宽, z=城门外引道长度, w=保留
uniform vec3 road_color : source_color = vec3(0.42, 0.35, 0.26);
uniform sampler2D road_mask : filter_linear;
uniform vec4 road_mask_rect = vec4(0.0);   // xz=中心, zw=半宽/半深
uniform vec4 palace_rect = vec4(0.0);
uniform int gate_count = 0;              // 城门洞 + 门外引道（石板铺装）
uniform vec4 gate_rect[4];               // xz=中心, zw=半宽/半深
uniform sampler2D palace_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D market_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D road_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float road_strength = 0.9;
uniform int block_count = 0;
uniform vec4 road_block[6];      // xz=中心, z=半宽, w=半深（建筑区，路要绕开）
uniform int market_count = 0;
uniform vec4 market_rect[2];     // 集市广场范围
uniform vec3 tint_a : source_color = vec3(0.96, 0.98, 0.90);
uniform vec3 tint_b : source_color = vec3(0.98, 0.95, 0.86);

varying vec3 wpos;
varying vec3 wnrm;

vec3 tile_mean(int idx) {
	return textureLod(ground_atlas,vec3(0.5,0.5,float(idx)),8.0).rgb;
}

vec3 tile_at(vec2 uv, int idx) {
	return texture(ground_atlas,vec3(uv,float(idx))).rgb;
}

// 每种配方在相同的尺度上取样，保证跨三角形时即使角点顺序变化，权重相同则结果相同。
vec3 blend_tile(vec2 p, ivec3 ids, vec3 weights) {
	vec3 a = tile_at(p,ids.x);
	if (ids.x == ids.y && ids.x == ids.z) { return a; }
	vec3 b = tile_at(p,ids.y);
	vec3 c = tile_at(p,ids.z);
	return a*weights.x + b*weights.y + c*weights.z;
}

vec3 blend_mean(ivec3 ids, vec3 weights) {
	return tile_mean(ids.x)*weights.x + tile_mean(ids.y)*weights.y + tile_mean(ids.z)*weights.z;
}

vec3 terrain_normal(vec2 p, int id) {
	return texture(ground_normal,vec3(p,float(id))).rgb*2.0-1.0;
}

// 三平面采样：陡壁沿 Y 投影会把纹理拉成面条，这里按法线权重组三次采样
vec3 tile_at_tri(vec3 p, vec3 nrm, int idx) {
	vec3 tw = pow(abs(nrm), vec3(4.0));
	tw /= max(tw.x + tw.y + tw.z, 0.0001);
	vec3 cx = tile_at(p.zy * 0.075, idx);
	vec3 cy = tile_at(p.xz * 0.075, idx);
	vec3 cz = tile_at(p.xy * 0.075, idx);
	return cx * tw.x + cy * tw.y + cz * tw.z;
}

// 查表：(t0,t1,t2,t3) 存成 index*17，读回时还原成 0..15
vec4 lf_tiles(float pid) {
	vec4 v = texture(kind_tex, vec2((pid + 0.5) / 128.0, 0.5));
	return floor(v * 255.0 / 17.0 + 0.5);
}

#include "res://shaders/land_cover.gdshaderinc"

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	recipes = vec3(floor(UV.x / 128.0),mod(UV.x,128.0),UV.y);
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 field = geographic_offset + wpos.xz * vec2(east_scale,1.0);
	vec3 w = pow(abs(wnrm), vec3(6.0));
	w /= max(w.x + w.y + w.z, 0.0001);
	float gx = texture(noise_tex, vec2(field.y,wpos.y) * detail_scale).r;
	float gy = texture(noise_tex, field * detail_scale).r;
	float gz = texture(noise_tex, vec2(field.x,wpos.y) * detail_scale).r;
	float fine = gx * w.x + gy * w.y + gz * w.z;
	float mid = texture(noise_tex, field * mid_scale).r;
	float macro = texture(noise_tex, field * macro_scale).r;

	// ---- 地表纹理混合 ----
	vec2 uv = field * tex_scale;
	float slope = 1.0 - clamp(wnrm.y, 0.0, 1.0);
	float snow = snow_cover(field,wpos.y,wnrm);
	// 干湿：低频噪声，直接拿来决定草地/枯草/裸土
	float dryness = texture(noise_tex, field * 0.0011).r;

	// 离散的编号随整个三角形传递，只有覆盖比重可插值。
	vec3 ids = recipes;
	vec3 weights = max(vec3(COLOR.a,UV2.x,1.0-COLOR.a-UV2.x),vec3(0.0));
	weights /= max(0.00001,dot(weights,vec3(1.0)));
	vec4 ta = lf_tiles(ids.x);
	vec4 tb = lf_tiles(ids.y);
	vec4 tc = lf_tiles(ids.z);
	ivec3 t0 = ivec3(int(ta.x),int(tb.x),int(tc.x));
	ivec3 t1 = ivec3(int(ta.y),int(tb.y),int(tc.y));
	ivec3 t2 = ivec3(int(ta.z),int(tb.z),int(tc.z));
	ivec3 t3 = ivec3(int(ta.w),int(tb.w),int(tc.w));
	vec3 tn = terrain_normal(uv,t0.x)*weights.x + terrain_normal(uv,t0.y)*weights.y + terrain_normal(uv,t0.z)*weights.z;
	float nstr = normal_strength * (1.0 - smoothstep(18.0, 150.0, distance(wpos, CAMERA_POSITION_WORLD)));

	// 两套尺度混合：近尺度 13m、远尺度 78m，压掉重复感
	vec2 uv_big = uv * 0.17 + vec2(13.7, 5.3);
	// 旋转 + 缩放的第二层，专门用来打散贴图重复感
	vec2 uv_rot = vec2(uv.x * 0.82 + uv.y * 0.57, -uv.x * 0.57 + uv.y * 0.82) * 1.63 + vec2(41.3, 17.9);
	vec3 grass = mix(mix(blend_tile(uv, t0, weights), blend_tile(uv_big, t0, weights), 0.30), blend_tile(uv_rot, t0, weights), 0.34);
	vec3 lush = mix(mix(blend_tile(uv, t1, weights), blend_tile(uv_big, t1, weights), 0.30), blend_tile(uv_rot, t1, weights), 0.34);
	vec3 dry = mix(mix(blend_tile(uv, t2, weights), blend_tile(uv_big, t2, weights), 0.30), blend_tile(uv_rot, t2, weights), 0.34);
	vec3 soil = mix(mix(blend_tile(uv, t3, weights), blend_tile(uv_big, t3, weights), 0.30), blend_tile(uv_rot, t3, weights), 0.34);
	vec3 gravel = tile_at(uv, 5);
	vec3 rock = tile_at(uv, 6);
	vec3 snowt = tile_at(uv, 8);
	vec3 sandt = tile_at(uv, 7);

	// 多尺度斑块：让 4 张贴图在同一片地里自然交错（草地/枯草/裸土/砾石）
	vec2 field_uv = field*0.005;
	float p_big = earth_noise(field_uv + vec2(0.21,0.57));
	float p_mid = earth_noise(field_uv*3.43+vec2(p_big*2.5,-p_big*1.3));
	float p_fine = earth_noise(field_uv*9.71+vec2(p_mid*1.71,-p_mid*2.1));

	vec3 ground = grass;
	// 干湿由 CPU 按地形中心点算好传进来（气候尺度 ~100 km，顶点级采样没意义）
	float veg_w = clamp(veg_center, 0.0, 1.0);
	ground = mix(ground, lush, smoothstep(0.21, 0.82, p_big) * veg_w * 0.74);
	ground = mix(ground, dry, smoothstep(0.28, 0.87, p_mid)*0.74);
	ground = mix(ground, soil, smoothstep(0.43, 0.92, p_fine) * 0.46);
	// 干湿仍然大范围地影响枯/绿比例
	ground = mix(ground, dry, smoothstep(0.60, 0.82, dryness) * 0.24);
	// 干区再偏沙土一点（0.35→0.75 随干燥度上升）
	ground = mix(ground, dry, (1.0 - veg_w) * 0.55);
	// 沙化曲线（按实测湿度标定）：veg_w 0.50 → 0.15 线性过渡
	// 洛阳草原 veg_w≈0.74 不沙化、半荒漠≈0.40 约三成、真荒漠≈0.15 全沙
	float sand_w = clamp((0.50 - veg_w) / 0.35, 0.0, 1.0);
	ground = mix(ground, dry, sand_w * 0.5 + (1.0 - veg_w) * 0.12);
	ground = mix(ground, sandt * 1.02, sand_w * 0.85);
	float g_lum = dot(ground, vec3(0.299, 0.587, 0.114));
	ground = mix(ground, vec3(g_lum), sand_w * 0.30);
	ground *= mix(vec3(1.0), vec3(1.10, 1.00, 0.80), sand_w * 0.70);

	vec3 c = COLOR.rgb;
	c.b = 0.24;
	// 顶点色只做温和调制：岩石地貌的顶点色偏暗，直接乘会把整片地形拉成一块黑斑；
	// 把亮度夹在 0.72–1.30，色相保留，再用大尺度噪声打散 LOD 量化出的硬边界
	float c_lum0 = dot(c, vec3(0.299, 0.587, 0.114));
	c *= clamp(c_lum0, 0.72, 1.30) / max(c_lum0, 0.05);
	c *= 0.90 + 0.20 * texture(noise_tex, field * 0.0016 + vec2(0.13, 0.77)).r;
	c *= 0.86 + 0.24 * fine;
	c *= 0.94 + 0.12 * mid;
	c = mix(c * tint_b, c * tint_a, macro * 0.85);

	// 中景纹理：细节层（13 m 重复）在 60 m 外就采不出东西了，100–500 m 只剩纯色。
	// 这里补一层约 95 m 重复的采样，两个不同尺度交叉，远处才不会糊成一块。
	vec2 warp = vec2(p_big-0.5,p_mid-0.5);
	vec2 uv_mid = uv * 0.145 + vec2(7.1, 3.9) + 0.33*warp;
	vec3 mid_a = blend_tile(uv_mid, t0, weights);
	vec3 mid_b = blend_tile(uv_rot*0.119 + vec2(19.3, 8.7) - 0.41*warp, t1, weights);
	vec3 ground_mid = mix(mid_a, mid_b, 0.18+0.64*p_big);
	// 近岸俯视只保留低频地表颜色，逐渐压掉纹理内的一两米级重复图案。
	float view_distance = distance(wpos,CAMERA_POSITION_WORLD);
	vec3 average_grass = mix(blend_mean(t0,weights),blend_mean(t1,weights),p_big);
	ground_mid = mix(ground_mid,average_grass,0.64*smoothstep(28.0,230.0,view_distance));
	float near_w = 1.0 - smoothstep(35.0, 430.0, view_distance);
	ground = mix(ground_mid, ground, near_w);
	// 陡坡露岩、碎石：坡度 8° 起先出碎石、15° 起露岩、40° 以上几乎全岩
	// 岩石用三平面投影，陡壁不会被拉长
	vec3 rock_tri = tile_at_tri(vec3(field.x,wpos.y,field.y), wnrm, 6);
	float w_scree = smoothstep(0.05, 0.20, slope) * (1.0 - smoothstep(0.22, 0.42, slope));
	float w_rock = smoothstep(0.16, 0.42, slope);
	ground = mix(ground, gravel, w_scree * 0.55);
	ground = mix(ground, mix(rock, rock_tri, 0.65), w_rock);
	// 高处（1500~2600 m）整体偏灰岩色；极陡处再压暗
	float w_high = smoothstep(1500.0, 2600.0, wpos.y);
	// 高原岩石：tile 6 本身很暗，×1.45 提亮到石灰岩/花岗岩的中灰，否则整片像黑斑
	ground = mix(ground, tile_at_tri(vec3(field.x,wpos.y,field.y), wnrm, 6) * 1.45, w_high * 0.45);
	ground = max(ground, vec3(0.11));   // 全局黑位钳制：高原不再压成纯黑
	ground = mix(ground, snowt, snow);

	// 远处淡出纹理（否则重复贴图在掠射角会产生同心摩尔纹）
	float dfade = 1.0 - smoothstep(500.0, 2400.0, distance(wpos, CAMERA_POSITION_WORLD));
	float ts = tex_strength * dfade;
	// 3m 级微颗粒，近看才有的细节
	float micro = mix(texture(noise_tex, field * 0.32).r,0.5,smoothstep(12.0,95.0,view_distance));
	ground *= 0.92 + 0.16 * micro;
	vec3 ground_far = regional_surface(wpos.xz,field,wpos.y,snow);

	// —— 城内道路：十字主街 + 环路 + 城门引道，全部按世界坐标算 ——
	float road_m = 0.0;
	float city_mask = 0.0;
	for (int i = 0; i < 8; i++) {
		if (i >= road_count) break;
		vec4 A = road_city_a[i];
		vec4 B = road_city_b[i];
		vec2 d = wpos.xz - A.xy;
		float hf = A.z;
		float rw = A.w * 0.5;
		float aa = 1.6;   // 边缘柔化（米）
		float in_box = 1.0 - smoothstep(hf, hf + 3.0, max(abs(d.x), abs(d.y)));
		float cross_x = 1.0 - smoothstep(rw, rw + aa, abs(d.y));
		float cross_z = 1.0 - smoothstep(rw, rw + aa, abs(d.x));
		float gate_len = B.z;
		float gate = 1.0 - smoothstep(rw, rw + aa, abs(d.x));
		gate *= step(hf - 1.0, abs(d.y)) * (1.0 - smoothstep(hf + gate_len, hf + gate_len + 3.0, abs(d.y)));
		// 方形环路（切比雪夫距离），与方形城台一致，不再是圆
		float cheb = max(abs(d.x), abs(d.y));
		city_mask = max(city_mask, 1.0 - smoothstep(A.z, A.z + 4.0, cheb));
		float ring = step(0.1,B.y) * (1.0 - smoothstep(B.y * 0.5, B.y * 0.5 + aa, abs(cheb - B.x)));
		// 建筑区遮罩：院内不画路/巷道（主街也绕开，避免穿宅）
		float blk = 0.0;
		for (int b = 0; b < 6; b++) {
			if (b >= block_count) break;
			vec4 R = road_block[b];
			if (abs(wpos.x - R.x) < R.z && abs(wpos.z - R.y) < R.w) blk = 1.0;
		}
		float m = max(max(cross_x, cross_z) * in_box, max(ring * in_box, gate));
		m *= 1.0 - blk;
		road_m = max(road_m, m);
	}
	// 布局烘焙的路网遮罩（御道 + 300 m 主路 + 坊内巷），只在该城范围内采样
	if (road_mask_rect.z > 1.0) {
		vec2 rel = (wpos.xz - road_mask_rect.xy) / (road_mask_rect.z * 2.0) + 0.5;
		if (rel.x >= 0.0 && rel.x <= 1.0 && rel.y >= 0.0 && rel.y <= 1.0) {
			float mm = texture(road_mask, rel).r;
			road_m = max(road_m, mm);
		}
	}
	// 近处依实际院门和街巷铺地。图层只替换当前街区，交界处平滑接回城门与御道。
	float cart_tracks = 0.0;
	float shade_at_wall = 0.0;
	float town_ground = 0.0;
	if (ward_streets.z > 1.0) {
		vec2 p = wpos.xz - ward_streets.xy;
		float span = max(abs(p.x),abs(p.y));
		if (span < ward_streets.z) {
			float edge = texture(noise_tex,field * 0.093).r - 0.5;
			float worn = texture(noise_tex,field * 0.026).r - 0.5;
			float speckle = texture(noise_tex,field * 0.34).r - 0.5;
			vec2 drift = vec2(edge+worn*1.4+speckle*0.32,worn-edge+speckle*0.39);
			vec2 uv = (p + drift * 1.32) / (2.0*ward_streets.z) + 0.5;
			vec2 spread = vec2(0.53 / ward_streets.z,0.0);
			vec3 paving = texture(ward_paving,uv).rgb * 0.40;
			paving += (texture(ward_paving,uv+spread).rgb + texture(ward_paving,uv-spread).rgb +
					texture(ward_paving,uv+spread.yx).rgb + texture(ward_paving,uv-spread.yx).rgb) * 0.15;
			float influence = 1.0 - smoothstep(ward_streets.z-12.0,ward_streets.z,span+worn*5.0);
			float inside = 1.0 - smoothstep(ward_streets.w-8.0,ward_streets.w+5.0,span+6.0*worn);
			// 场院保留土壤深浅和草缘。县镇的进村路在野地里收窄，消失于地表。
			vec3 gravel = texture(market_tex,field / 5.8).rgb;
			vec3 earth = mix(gravel,vec3(0.235,0.168,0.105),0.45);
			float hard = smoothstep(0.38,0.90,paving.r);
			earth *= (0.76 + 0.15*hard + 0.37*worn + 0.19*edge + 0.14*speckle);
			float farm = (1.0-step(100.0,ward_streets.w))*(1.0-inside);
			influence *= 1.0-farm*smoothstep(ward_streets.w-3.0,ward_streets.z,abs(p.y)+abs(p.x)*5.0);
			town_ground = max(inside*0.46,paving.r*(0.93+0.10*edge))*influence;
			ground = mix(ground,earth,town_ground);
			shade_at_wall = paving.g*influence;
			city_mask = max(city_mask,max(inside,paving.r)*influence);
			road_m = mix(road_m,paving.b*(0.92+0.11*edge),influence);
			float track = abs(abs(p.x+edge*0.15)-0.84);
			cart_tracks = (1.0-smoothstep(0.07,0.23,track))*smoothstep(0.73,0.97,paving.b)*influence;
		}
	}
	if (road_m > 0.001) {
		float rn = texture(noise_tex, field * 0.085).r;
		vec3 rc = texture(road_tex, field / 4.6).rgb * (0.86 + 0.28 * rn);
		rc = mix(rc,rc*vec3(0.99,0.86,0.73)+vec3(0.028,0.017,0.010),town_ground);
		ground = mix(ground, rc, road_m * road_strength);
	}
	ground *= 1.0-0.17*cart_tracks-0.22*shade_at_wall;
	// 城门洞 + 门外引道：铺石板（土路只到城外，门道里必须是铺装，而且要和城内石板接上）
	float gp = 0.0;
	for (int gi = 0; gi < 4; gi++) {
		if (gi >= gate_count) break;
		vec4 G = gate_rect[gi];
		vec2 grel = wpos.xz - G.xy;
		gp = max(gp, step(abs(grel.x), G.z) * step(abs(grel.y), G.w));
	}
	if (gp > 0.5) {
		vec3 slabg = texture(palace_tex, wpos.xz / 6.0).rgb;
		float sv = texture(noise_tex, wpos.xz * 0.0045).r;
		slabg *= 0.92 + 0.16 * sv;
		ground = mix(ground,slabg*vec3(0.50,0.45,0.40),0.80);
	}
	// 集市：干硬踩实的土（比草地干、比道路亮），大块区域一眼可辨
	float mk = 0.0;
	for (int q = 0; q < 2; q++) {
		if (q >= market_count) break;
		vec4 M = market_rect[q];
		vec2 rel = wpos.xz - M.xy;
		float inside = step(abs(rel.x), M.z) * step(abs(rel.y), M.w);
		float edge = smoothstep(M.z, M.z * 0.82, abs(rel.x)) * smoothstep(M.w, M.w * 0.82, abs(rel.y));
		mk = max(mk, inside * edge);
	}
	if (mk > 0.001) {
		vec3 mkt = texture(market_tex, wpos.xz / 4.0).rgb;
		ground = mix(ground, mkt, mk * 0.96);
	}

	// 宫殿：石砖地面（不是夯土/道路）
	if (palace_rect.z > 1.0) {
		vec2 pr = wpos.xz - palace_rect.xy;
		float pin = step(abs(pr.x), palace_rect.z) * step(abs(pr.y), palace_rect.w);
		if (pin > 0.5) {
			// 石板：以前按 3 m 一铺，4×4 板 = 0.75 m 一块，近处看就是一片方格缝；
			// 改成 12 m 一铺（板 = 3 m），再叠一层低频噪声打断重复感
			vec3 slab = texture(palace_tex, wpos.xz / 12.0).rgb;
			float slab_var = texture(noise_tex, wpos.xz * 0.0045).r;
			slab *= 0.90 + 0.20 * slab_var;
			// 御道：中央通道改用几何甬道（cn_palace_path 抬高 6 cm）铺，这里只留两侧 0.8 m 深色石带
			float edge = step(abs(abs(pr.x) - 7.6), 0.4);
			slab = mix(slab, vec3(0.34, 0.33, 0.30), edge * 0.75);
			// 宫内保留中轴与横向仪仗路，其余按夯土院、散水、树庭区分。
			float path_x = 1.0-smoothstep(8.0,10.0,abs(pr.x));
			float path_z = 1.0-smoothstep(5.0,7.6,abs(pr.y));
			float forecourt = (1.0-smoothstep(43.0,44.0,abs(pr.x)))*smoothstep(174.0,178.0,pr.y);
			float stone = max(max(path_x,path_z),forecourt);
			vec3 common = mix(ground,vec3(0.24,0.171,0.10),0.52)*(0.83+0.22*slab_var);
			ground = mix(common,slab*vec3(0.51,0.45,0.39),0.11+0.82*stone);
		}
	}

	vec3 ground_near = ground * (0.85 + 0.30 * dot(c, vec3(0.33)));
	float shade = clamp(COLOR.b*1.34+0.30*(p_big-0.5)+0.15*(p_mid-0.5),0.0,1.0);
	float wild = (1.0-city_mask)*(1.0-snow);
	float ridge = smoothstep(0.025,0.17,slope+(p_mid-0.5)*0.073);
	float bands = 0.45*p_big+0.33*p_mid+0.22*earth_noise(field*0.067+vec2(0.0,wpos.y*0.016));
	vec3 stone_color = mix(vec3(0.12,0.105,0.088),vec3(0.24,0.218,0.185),bands);
	ground_near *= mix(vec3(1.0),vec3(0.57,0.71,0.46),shade*wild);
	ground_near = mix(ground_near,stone_color,0.48*ridge*wild);
	ground_near *= 1.0-wild*smoothstep(800.0,1850.0,wpos.y)*0.17;
	ground_near *= 1.0+wild*(0.23*(p_big-0.5)+0.14*(p_mid-0.5));
	float ts_end = mix(ts,tex_strength,far_off);
	// 飞到屋顶上方后仍能辨认庭院和街道。城外保持原有远景权重和地貌配色。
	float urban = clamp(max(city_mask, max(mk,gp)),0.0,1.0);
	ts_end = max(ts_end,urban*0.96);
	ground_near *= 1.0-urban*(0.075+0.075*p_mid);
	// 极远处瓦片和院墙开始小于一个像素，保留屋基投影与坊间巷路的层次。
	ground_near *= 1.0-smoothstep(290.0,1350.0,view_distance)*shade_at_wall*0.47;
	// 地表大尺度干湿斑块，打散重复的亮绿底纹。道路与城台保留原来的配色。
	float land_dry;
	vec3 land_surface = land_cover(field,ground_far,ground_near,ts_end,snow,slope,city_mask,land_dry);
	float land_shore = clamp(-UV2.y,0.0,1.0)*(1.0-city_mask)*dfade;
	vec3 silt = mix(vec3(0.18,0.135,0.082),vec3(0.37,0.29,0.175),land_dry);
	vec3 alluvium = mix(land_surface*vec3(0.57,0.72,0.50),silt,smoothstep(0.55,0.95,land_shore+0.14*(fine-0.5)));
	ALBEDO = mix(land_surface,alluvium,land_shore*0.86*(1.0-snow));
	if (dbg_mode == 1) {
		ALBEDO = weights;
	} else if (dbg_mode == 2) {
		ALBEDO = vec3(float(ids.x != ids.y || ids.y != ids.z));
	} else if (dbg_mode == 3) {
		// 只留几何/光照：纯灰反照率 + 朝向相机法线，排除贴图与顶点色
		ALBEDO = vec3(0.5);
		NORMAL = vec3(0.0, 0.0, 1.0);
	} else if (dbg_mode == 4) {
		// 只留顶点色（分类/群区色），排除贴图
		ALBEDO = COLOR.rgb;
	}

	// 坡越陡越暗：没有这一步，沟壁和沟底一个颜色，远看就只剩"平"
	ALBEDO *= 1.0 - 0.22 * smoothstep(0.30, 0.72, slope);

	float hump = texture(noise_tex, field * 0.021).r - texture(noise_tex, field * 0.047 + vec2(5.7, 2.3)).r;
	vec3 bump_n = vec3(hump * 0.55, 0.0, hump * 0.55) * (1.0 - smoothstep(120.0, 700.0, distance(wpos, CAMERA_POSITION_WORLD)));
	NORMAL = normalize(mat3(VIEW_MATRIX) * (wnrm + vec3(tn.x, 0.0, tn.y) * 0.55 * nstr + bump_n));
	ROUGHNESS = mix(0.97, 0.88, smoothstep(0.45, 0.8, slope));
	SPECULAR = 0.06;
}
