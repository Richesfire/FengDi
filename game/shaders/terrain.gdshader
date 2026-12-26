shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// 地形表面按坡向、海拔、河岸水位和地貌配方混合独立的反照率、风化和法线图层。
uniform sampler2DArray ground_atlas : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2DArray ground_normal : hint_normal, filter_linear_mipmap, repeat_enable;
// 地貌 → 4 张贴图索引的查表（128x1，索引 = lf + mat*32）
uniform sampler2D kind_tex : filter_nearest, repeat_disable;
uniform float normal_strength = .73;
uniform sampler2DArray canopy_ao : filter_linear_mipmap, repeat_disable;
instance uniform float canopy_layer = -1.;
varying vec2 tile_xz;
uniform vec2 geographic_offset;
uniform float east_scale = 1.0;
varying flat vec3 recipes;
uniform float tex_scale = 0.31;
uniform float tex_strength = 0.80;   // 纹理占最终颜色的比例
uniform float snow_line = 2800.0;
// 远景地色按地块中心和米制坐标采样。
uniform int dbg_mode = 0;   // 1=输出 wb（两套贴图权重），2=输出 t0!=t1（id 是否变了）
uniform float veg_center = 0.75;
uniform float far_off = 0.0;   // 1=只用近景纹理、不混远景底图（取证用）
uniform sampler2D world_color : source_color, filter_linear_mipmap, repeat_disable;

// —— 城内道路（纹理绘制，不建几何）——
uniform int road_count = 0;
uniform vec4 ward_streets = vec4(0.0); // 中心 xz、局部铺地半径、聚落半径
uniform sampler2D ward_paving : filter_linear_mipmap, repeat_disable;
uniform vec4 road_city_a[8];   // xz=世界中心, z=城 half, w=路宽
uniform vec4 road_city_b[8];   // x=方形环路半径, y=环路宽, z=城门外引道长度, w=保留
uniform sampler2D road_mask : filter_linear;
uniform vec4 road_mask_rect = vec4(0.0);   // xz=中心, zw=半宽/半深
uniform vec4 palace_rect = vec4(0.0);
uniform int gate_count = 0;              // 城门洞 + 门外引道（石板铺装）
uniform vec4 gate_rect[4];               // xz=中心, zw=半宽/半深
uniform float road_strength = 0.9;
uniform int block_count = 0;
uniform vec4 road_block[6];      // xz=中心, z=半宽, w=半深（建筑区，路要绕开）
uniform int market_count = 0;
uniform vec4 market_rect[2];     // 集市广场范围

varying vec3 wpos;
varying vec3 wnrm;
varying float elevation;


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


vec3 terrain_normal(vec2 p, int id) {
	return texture(ground_normal,vec3(p,float(id))).rgb*2.0-1.0;
}

vec2 blend_relief(vec2 uv,ivec3 ids,vec3 weights) {
	vec2 n = terrain_normal(uv,ids.x).xy;
	if (ids.x == ids.y && ids.x == ids.z) { return n; }
	return n*weights.x + terrain_normal(uv,ids.y).xy*weights.y + terrain_normal(uv,ids.z).xy*weights.z;
}

// 岩壁保留崩口、横向层理和节理。颜色与法线在同一组投影采样。
void rock_face(vec3 metres, vec3 up, float scale, float near_weight, out vec3 pigment, out vec3 bump) {
	vec3 p = metres*scale;
	vec3 w = up*up;
	w *= w;
	w /= max(dot(w,vec3(1.)),.0001);
	vec3 sides = tile_at(p.zy,5)*w.x + tile_at(p.xy,5)*w.z;
	vec3 top = tile_at(p.xz,5)*w.y;
	vec3 crack = tile_at((p.xz+vec2(.38,.93)*p.y)*.21,6);
	pigment = (sides+top)*vec3(1.48,1.41,1.34) + vec3(.029,.026,.021);
	pigment *= vec3(.82) + .32*sqrt(max(vec3(0.),crack*5.));
	bump = vec3(0.);
	if (near_weight>.001) {
		vec2 nx = terrain_normal(p.zy,5).xy;
		vec2 ny = terrain_normal(p.xz,5).xy;
		vec2 nz = terrain_normal(p.xy,5).xy;
		bump = vec3(0.,nx.y,nx.x)*w.x+vec3(ny.x,0.,ny.y)*w.y+vec3(nz,0.)*w.z;
	}
}

float luminance_of(vec3 c) {
	return dot(c,vec3(.213,.715,.072));
}

// 查表：(t0,t1,t2,t3) 存成 index*17，读回时还原成 0..15
vec4 lf_tiles(float pid) {
	vec4 v = texture(kind_tex, vec2((pid + 0.5) / 128.0, 0.5));
	return floor(v * 255.0 / 17.0 + 0.5);
}

#include "res://shaders/land_cover.gdshaderinc"
#include "res://shaders/aerial.gdshaderinc"
#include "res://shaders/erosion.gdshaderinc"
#include "res://shaders/town_paving.gdshaderinc"

void vertex() {
	elevation = VERTEX.y;
	tile_xz = VERTEX.xz;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	recipes = vec3(floor(UV.x / 128.0),mod(UV.x,128.0),UV.y);
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 field = geographic_offset + wpos.xz*vec2(east_scale,1.);
	vec3 up = normalize(wnrm);
	float slope = 1.-clamp(up.y,0.,1.);
	float snow = snow_cover(field,wpos.y,up);
	float view_distance = length(VERTEX);
	float close_up = fd_detail==0 ? 1.-smoothstep(9.,48.,view_distance) : 1.-smoothstep(32.,168.,view_distance);
	float dfade = 1.-smoothstep(700.,2700.,view_distance);
	vec3 ground_far = regional_surface(wpos.xz,field,wpos.y,snow);
	// 同一地貌交界只混三角形三个角实际存在的配方，绝不对地貌编号做插值。
	vec3 ids = recipes;
	vec3 weights = max(vec3(COLOR.a,UV2.x,1.-COLOR.a-UV2.x),vec3(0.));
	weights /= max(.00001,dot(weights,vec3(1.)));
	vec4 ta = lf_tiles(ids.x);
	vec4 tb = lf_tiles(ids.y);
	vec4 tc = lf_tiles(ids.z);
	ivec3 t0 = ivec3(int(ta.x),int(tb.x),int(tc.x));
	ivec3 t1 = ivec3(int(ta.y),int(tb.y),int(tc.y));
	ivec3 t2 = ivec3(int(ta.z),int(tb.z),int(tc.z));
	ivec3 t3 = ivec3(int(ta.w),int(tb.w),int(tc.w));
	// 坡向、积水洼地与裸土按米制连续变化。细尺度的岩土凹凸靠近时才读取。
	vec4 plots = texture(weather_field,field/1380.);
	vec4 furrow = texture(weather_field,field/203.+plots.rg*.083);
	vec4 tuft = texture(weather_field,field/34.8+furrow.rg*.034);
	float p_big = plots.r;
	float p_mid = furrow.a;
	float p_fine = tuft.g;
	float arid = 1.-smoothstep(.13,.475,veg_center);
	float gravel = smoothstep(.014,.147,slope+.088*(furrow.a-.5)+.067*(tuft.g-.5));
	float cliffs = smoothstep(.076,.31,slope+.14*(furrow.r-.5)+.079*(tuft.a-.5));
	float grove = clamp(COLOR.b*1.32+.32*(p_big-.5)+.17*(p_mid-.5),0.,1.);
	float fertile = smoothstep(.11,.64,veg_center)*(1.-arid);
	float lush = smoothstep(.26,.81,plots.r*.45+furrow.g*.36+tuft.b*.19)*fertile;
	float stubble = clamp(.87*smoothstep(.23,.78,furrow.r*.44+plots.g*.26+tuft.a*.30)+arid*.35,0.,1.);
	float bare = smoothstep(.43,.74,p_fine*.54+furrow.a*.30+plots.b*.16);
	bare = clamp(bare*.7+.23*gravel,0.,1.);
	vec3 ground = ground_far;
	vec3 wild_bump = vec3(0.);
	if (dfade>.0 || far_off>.5) {
		// 不连续切换贴图尺度会引起游动。各级都锚定大地，距离只控制相互的权重。
		vec2 uv = field*tex_scale+.138*(furrow.rg-.5)+.055*(tuft.ag-.5);
		vec2 uv2 = vec2(.861*uv.x-.509*uv.y,.509*uv.x+.861*uv.y)*.657;
		vec2 uv3 = vec2(uv.y,-uv.x)*1.37;
		vec2 uv4 = uv*.801+vec2(.27,.68);
		vec3 primary = blend_tile(uv,t0,weights);
		vec3 lush_c = fd_detail==0 ? primary : blend_tile(uv2,t1,weights);
		vec3 straw = fd_detail==0 ? primary*vec3(1.124,.98,.85) : blend_tile(uv3,t2,weights);
		vec3 soil = blend_tile(uv4,t3,weights);
		vec3 pebbles = tile_at(uv*1.25,4);
		vec3 sand = tile_at(uv4,7);
		vec3 tex = mix(mix(mix(primary,lush_c,lush),straw,stubble),soil,bare);
		tex = mix(tex,sand,.83*arid);
		vec3 grey = vec3(luminance_of(tex));
		tex = mix(tex,grey,arid*.18+(1.-arid)*.255);
		// 地貌中的植被贴图有鲜绿色分量，将颜色收敛到干湿草甸和风化黄土。
		float green = smoothstep(.005,.083,tex.g-tex.r);
		tex *= mix(vec3(1.),vec3(1.08,.874,.841),green);
		tex = mix(tex,pebbles*vec3(.84,.765,.62),gravel*.49);
		tex = max(tex,vec3(.035,.033,.025));
		vec3 large = fd_detail==0 ? vec3(.14+.18*(furrow.g-.5)) : blend_tile(uv*.035,t0,weights);
		float mottled = clamp(.5+2.4*(luminance_of(large)-.14),0.,1.);
		vec3 backdrop = mix(ground_far,tex,.44)*(.79+.35*mottled);
		float near_w = 1.-smoothstep(16.,297.,view_distance);
		ground = mix(backdrop,tex,near_w);
		if (close_up>.001 && fd_detail==0) {
			vec2 n = mix(blend_relief(uv,t0,weights),terrain_normal(uv4,7).xy,.83*arid);
			wild_bump = vec3(n.x,0.,n.y);
		} else if (close_up>.001) {
			vec2 n0 = blend_relief(uv,t0,weights);
			vec2 n1 = blend_relief(uv2,t1,weights);
			n1 = vec2(.861*n1.x+.509*n1.y,-.509*n1.x+.861*n1.y);
			vec2 n2 = blend_relief(uv3,t2,weights);
			n2 = vec2(-n2.y,n2.x);
			vec2 n3 = blend_relief(uv4,t3,weights);
			vec2 soil_n = mix(mix(mix(n0,n1,lush),n2,stubble),n3,bare);
			soil_n = mix(soil_n,terrain_normal(uv4,7).xy,.83*arid);
			soil_n = mix(soil_n,terrain_normal(uv*1.25,4).xy,gravel*.49);
			wild_bump = vec3(soil_n.x,0.,soil_n.y);
		}
		float rugged = max(cliffs,.43*smoothstep(1720.,2680.,wpos.y));
		if (rugged>.001) {
			vec3 exposed,crags;
			vec3 stone_pos = vec3(field.x,wpos.y,field.y);
			stone_pos.y += .63*furrow.a + .124*tuft.g;
			rock_face(stone_pos,up,.176,close_up,exposed,crags);
			float strata = texture(weather_field,(field*vec2(.34,.44)+vec2(.52,4.6)*wpos.y)/192.).b;
			exposed *= .65+.42*strata+.32*tuft.a;
			ground = mix(ground,exposed,rugged);
			wild_bump = mix(wild_bump,crags,rugged);
		}
		if (snow>.001) {
			ground = mix(ground,tile_at(uv*.47,8)*vec3(.91,.96,1.),snow);
			vec2 polar = terrain_normal(uv*.47,8).xy;
			wild_bump = mix(wild_bump,vec3(polar.x,0.,polar.y)*.43,snow);
		}
	}
	wild_bump *= normal_strength*close_up;
	// 近景树冠遮蔽来自同一批实例，坡面的大尺度林色向更远处延续。
	float shade = .0;
	if (canopy_layer>=0. && view_distance<3150.) {
		vec2 shade_uv = (clamp(tile_xz/2000.,vec2(0.),vec2(1.))*511.+.5)/512.;
		shade = texture(canopy_ao,vec3(shade_uv,canopy_layer)).r*(1.-smoothstep(2300.,3150.,view_distance));
	}
	float ts = tex_strength*dfade;
	ground *= mix(vec3(1.),vec3(.69,.76,.635),grove*(1.-arid)*(1.-snow));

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
	vec3 town_relief = vec3(0.);
	vec2 town_pos = wpos.xz - ward_streets.xy;
	float shade_at_wall = 0.;
	float town_ground = 0.;
	float lamp = 0.;
	float span = max(abs(town_pos.x),abs(town_pos.y));
	if (ward_streets.z>1. && span<ward_streets.z) {
		float worn = earth_noise(town_pos*.12)-.5;
		float edge = earth_noise(town_pos*.92)-.5;
		vec2 drift = vec2(worn+.46*edge,-.73*worn+.58*edge);
		vec2 center_uv = town_pos/(2.*ward_streets.z)+.5;
		vec2 street_uv = center_uv+drift*(.76/ward_streets.z);
		vec2 spread = vec2(.44/ward_streets.z,0.);
		vec3 paving = texture(ward_paving,street_uv).rgb*.52;
		paving += (texture(ward_paving,street_uv+spread).rgb+texture(ward_paving,street_uv-spread).rgb+
				texture(ward_paving,street_uv+spread.yx).rgb+texture(ward_paving,street_uv-spread.yx).rgb)*.12;
		float influence = 1.-smoothstep(ward_streets.z-12.,ward_streets.z,span+worn*5.);
		float inside = 1.-smoothstep(ward_streets.w-8.,ward_streets.w+5.,span+6.*worn);
		// 村外车道收窄。坡脚和空地渐露原生土色，院落与广场保留不同的磨损程度。
		if (ward_streets.w<100.) {
			influence *= 1.-(1.-inside)*smoothstep(ward_streets.w-3.,ward_streets.z,abs(town_pos.y)+abs(town_pos.x)*5.);
		}
		town_ground = max(inside*(.29+.22*worn),paving.r*(.94+.12*edge+.20*worn))*influence;
		shade_at_wall = paving.g*influence;
		city_mask = max(city_mask,max(inside,paving.r)*influence);
		road_m = mix(road_m,paving.b*(.97+.12*edge+.11*worn),influence);
		float pool = texture(ward_paving,center_uv).a;
		lamp = pool<.98 ? pool*influence : 0.;
	}
	// 灯下已按各处真实柱脚预计算衰减，只消耗铺地现有的一次通道读取，不随灯数增加光源。
	EMISSION = vec3(.142,.054,.012)*lamp*(1.-smoothstep(.12,.75,fd_sun.w));
	// 集市的夯土场，保留摊间的横纵通路。
	float mk = 0.;
	for (int q=0;q<2;q++) {
		if (q>=market_count) { break; }
		vec4 rect = market_rect[q];
		vec2 fringe = 1.-smoothstep(rect.zw*.83,rect.zw,abs(wpos.xz-rect.xy));
		mk = max(mk,fringe.x*fringe.y);
	}
	town_soil(town_pos,view_distance,clamp(road_m*road_strength,0.,1.),
			max(town_ground,mk*.9),shade_at_wall,ward_streets.w,ground,town_relief);
	// 城门洞与门外引道。石板从门洞铺开，两端受砂土侵染，避免生硬的矩形收口。
	float gp = 0.;
	for (int gi=0;gi<4;gi++) {
		if (gi>=gate_count) { break; }
		vec4 gate = gate_rect[gi];
		vec2 offset = abs(wpos.xz-gate.xy);
		vec2 inside = 1.-smoothstep(gate.zw*.84,gate.zw,offset+vec2((p_fine-.5)*1.7));
		gp = max(gp,inside.x*inside.y);
	}
	float stone_path = gp;
	if (palace_rect.z>1.) {
		vec2 pr = wpos.xz-palace_rect.xy;
		if (all(lessThan(abs(pr),palace_rect.zw))) {
			float path_x = 1.-smoothstep(8.,10.,abs(pr.x));
			float path_z = 1.-smoothstep(5.,7.6,abs(pr.y));
			float forecourt = (1.-smoothstep(43.,44.,abs(pr.x)))*smoothstep(174.,178.,pr.y);
			stone_path = max(stone_path,max(max(path_x,path_z),forecourt));
		}
	}
	town_flags(town_pos,view_distance,stone_path,ground,town_relief);

	float urban = clamp(max(city_mask,max(mk,gp)),0.,1.);
	float wild = (1.-urban)*(1.-snow);
	vec3 ground_near = ground*(1.+.20*(p_big-.5)+.14*(p_mid-.5));
	ground_near *= 1.-urban*(.035+.04*p_mid);
	ground_near *= 1.-smoothstep(290.,1350.,view_distance)*shade_at_wall*.47;
	float ts_end = max(mix(ts,tex_strength,far_off),urban*.96);
	float dry;
	vec3 land = land_cover(field,ground_far,ground_near,ts_end,snow,slope,urban,dry);
	eroded_ground(wpos,field,up,snow,arid,view_distance,(1.-urban)*(1.-town_relief.z),land,wild_bump);
	// 在真实林下逐渐混入腐殖土。近景还会有实时树影，远处的树冠遮蔽则承担更多明暗变化。
	float falloff = .21+.36*smoothstep(58.,170.,view_distance);
	land *= mix(vec3(1.),vec3(.67,.56,.45),shade*wild*.46);
	land *= 1.-falloff*shade*wild;
	float shore = clamp(-UV2.y,0.,1.)*wild*dfade;
	float coast = smoothstep(.12,.77,1.-COLOR.g)*wild*dfade;
	float meadow = wild*(1.-arid)*(1.-cliffs)*(1.-max(shore,coast))*(1.-town_relief.z)*(1.-bare*.76);
	meadow_litter(tile_xz,tuft.rg,view_distance,meadow,land,wild_bump);
	float relative_h = (COLOR.r-.5)*16.;
	float seep = 1.-smoothstep(.01,1.17,relative_h+.34*(tuft.a-.5));
	float wet = shore*seep;
	if (shore>.001) {
		vec2 river_uv = field*.582;
		float mix_stone = smoothstep(.40,.83,furrow.r*.37+tuft.a*.63);
		vec3 silt = mix(tile_at(river_uv*.49,11)*vec3(1.35,1.28,1.18),
				tile_at(river_uv,4)*vec3(.93,.884,.781),mix_stone);
		silt = mix(silt,vec3(.134,.096,.057),.19+.19*dry);
		float bar = smoothstep(.56,.955,shore+.19*(p_fine-.5));
		land *= mix(vec3(1.),vec3(.754,.891,.702),shore);
		land = mix(land,silt,bar*.78);
		land *= 1.-.39*wet;
		vec2 n = mix(terrain_normal(river_uv*.49,11).xy,terrain_normal(river_uv,4).xy,mix_stone);
		wild_bump = mix(wild_bump,vec3(n.x,0.,n.y)*close_up*.63,bar*.81);
	}
	// 海边的潮间带沿零高程向上过渡，低洼处为深色水渍，海床不用陆地草纹。
	if (coast>.001) {
		float wrack = elevation+.31*(tuft.g-.5)+.42*(furrow.a-.5);
		float beach = coast*(1.-smoothstep(.18,1.34,wrack))*(1.-smoothstep(.09,.38,slope));
		float damp = beach*(1.-smoothstep(.035,.43,wrack));
		vec2 sand_uv = field*.184+.051*furrow.ra;
		float shingle = smoothstep(.43,.81,.53*tuft.g+.28*plots.a+.19*furrow.b+1.7*slope);
		vec3 grains = tile_at(sand_uv,7);
		vec3 pebbles = tile_at(sand_uv*2.73,4);
		vec3 sand = mix(vec3(.383,.279,.171),grains*vec3(.91,.889,.835),.54);
		sand = mix(sand,pebbles*vec3(.85,.805,.782),shingle*.76);
		sand *= 1.+.48*(tuft.b-.5)+.33*(furrow.a-.5);
		sand *= mix(vec3(1.),vec3(.51,.57,.65),damp);
		land = mix(land,sand,beach);
		wet = max(wet,damp);
		vec2 grains_n = mix(terrain_normal(sand_uv,7).xy,terrain_normal(sand_uv*2.73,4).xy,shingle);
		wild_bump = mix(wild_bump,vec3(grains_n.x,0.,grains_n.y)*close_up*.53,beach);
	}
	ALBEDO = land*mix(1.,cloud_light(wpos.xz),1.-urban*.56);
	AO = 1.-shade*wild*.39-.13*shade_at_wall;
	// 地貌法线始终以实际坡面为基底，近城铺地只换掉细小的凹凸。
	vec3 local_bump = mix(wild_bump,vec3(town_relief.x,0.,town_relief.y),town_relief.z);
	local_bump -= up*dot(up,local_bump);
	NORMAL = normalize(mat3(VIEW_MATRIX)*(up+local_bump));
	ROUGHNESS = mix(.934-.108*cliffs,.51,wet);
	SPECULAR = mix(.15,.36,wet);
	if (dbg_mode == 1) {
		ALBEDO = weights;
	} else if (dbg_mode == 2) {
		ALBEDO = vec3(float(ids.x != ids.y || ids.y != ids.z));
	} else if (dbg_mode == 3) {
		// 只留几何/光照：纯灰反照率 + 朝向相机法线，排除贴图与顶点色
		ALBEDO = vec3(0.5);
		NORMAL = vec3(0.0, 0.0, 1.0);
	} else if (dbg_mode == 4) {
		// 顶点携带岸线相对高程、内陆权重和林地覆盖。
		ALBEDO = COLOR.rgb;
	}

	ALBEDO *= 1.-.17* smoothstep(.30,.72,slope);
	FOG = aerial(mat3(INV_VIEW_MATRIX)*(-VIEW),view_distance,wpos.y);
}
