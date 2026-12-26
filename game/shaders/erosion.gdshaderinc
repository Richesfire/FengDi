// 风化场的四个通道是节理裂隙、崩口起伏、风积沙脊和碎屑。只改变反照率和局部法线。
// 视觉上保持山体的原有体积，寻路、河床和地块交界仍严格使用同一张高度网格。
uniform sampler2D erosion_field : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D meadow_floor : filter_linear_mipmap_anisotropic, repeat_enable;

// 在 2 km 地块的局部坐标采样，每块恰好 625 个周期。远离起点后仍保留毫米级的叶脉细节。
void meadow_litter(vec2 metres, vec2 noise, float dist, float cover, inout vec3 pigment, inout vec3 bump) {
	float weight = cover*(1.-smoothstep(6.,24.,dist));
	if (fd_detail==0 || weight<.001) { return; }
	vec4 fiber = texture(meadow_floor,metres*.3125+noise*.055);
	float straw = smoothstep(.57,.92,fiber.b);
	float fresh = 1.-smoothstep(.13,.46,fiber.b);
	vec3 tint = vec3(1.)+vec3(.19,-.024,-.29)*straw+vec3(-.17,.043,-.12)*fresh;
	pigment *= mix(vec3(1.),tint*(1.+.99*(fiber.a-.463)),weight);
	bump += vec3(fiber.r-.5,0.,fiber.g-.5)*weight*.52;
}

// 屏幕微分转成实际坡面上的高度梯度。限制掠射角处的误差，不给垂直岩壁套水平法线。
vec3 relief_slope(vec3 position, vec3 normal, float relief, float limit) {
	vec3 dx = dFdx(position);
	vec3 dy = dFdy(position);
	vec3 s = cross(dy,normal);
	vec3 t = cross(normal,dx);
	float det = dot(dx,s);
	vec3 gradient = (s*dFdx(relief)+t*dFdy(relief))*sign(det)/max(abs(det),1.e-9);
	return -gradient*min(1.,limit/max(.0001,length(gradient)));
}

void eroded_ground(vec3 pos, vec2 field, vec3 up, float snow, float desert,
		float metres, float natural, inout vec3 pigment, inout vec3 bump) {
	float fade = natural*(1.-smoothstep(2900.,6380.,metres));
	if (fade<.001) { return; }
	float grade = 1.-clamp(up.y,0.,1.);
	float alpine = smoothstep(snow_line-1170.,snow_line-180.,pos.y);
	vec2 plane = field+vec2(.067,.113)*pos.y;
	vec4 beds = texture(erosion_field,plane/807.);
	vec4 debris = texture(erosion_field,plane/123.+.028*beds.rg);
	// 转到陡壁时改用侧投影，避免沿坡方向把裂隙拉成纵线。
	float vertical = smoothstep(.076,.404,grade);
	if (vertical>.0) {
		vec2 wall = vec2(field.y-field.x*.46,pos.y*1.14+field.x*.19);
		vec4 cliffs = texture(erosion_field,wall/665.);
		vec4 talus = texture(erosion_field,wall/147.+cliffs.ga*.047);
		beds = mix(beds,cliffs,vertical*.82);
		debris = mix(debris,talus,vertical*.75);
	}
	float faults = .59*(beds.g-.5)+.39*(debris.g-.5)+.21*(beds.r-.5);
	float outcrop = smoothstep(.033,.195,grade+.123*alpine+.267*faults+.094*(debris.a-.5));
	float rock = outcrop*(1.-snow);
	float joint = .44*(beds.r-.5)+.34*(debris.r-.5);
	float wind = desert*(1.-outcrop)*(1.-snow);
	// 亚高山草坡有断续的露岩、崩积带和碎石。高处以偏冷的花岗岩和暗色岩层为主。
	vec3 bedrock = mix(vec3(.122,.10,.082),vec3(.147,.144,.142),alpine);
	bedrock *= 1.+.89*faults+.65*joint+.21*(debris.a-.5);
	pigment = mix(pigment,bedrock,fade*rock*(.43+.38*alpine));
	float grass = (1.-rock)*(1.-snow)*(1.-desert);
	pigment *= mix(vec3(1.),vec3(.798,.883,.791),fade*grass);
	pigment *= 1.+fade*(rock*(.53*faults+.49*joint)+grass*.27*(debris.a-.5)+snow*.146*faults);
	float surface = (.065+.312*rock+.127*snow)*faults+(.073*rock+.016*grass)*(debris.a-.5);
	// 山腰露出的层面沿地层倾向延伸，断口由两档节理控制。高差和迎光面决定棱边的明暗。
	float ledges = smoothstep(.018,.154,grade+.04*alpine)*(1.-snow)*(1.-smoothstep(740.,2800.,metres));
	if (ledges>.001 && fd_detail>0) {
		float bedding = pos.y*1.62+dot(field,vec2(.13,.068))+3.4*beds.g+.85*debris.a;
		vec4 across_z = texture(erosion_field,vec2(field.y,bedding)/98.+.009*debris.rg);
		vec4 across_x = texture(erosion_field,vec2(field.x,bedding)/98.+.009*debris.rg);
		vec4 ledge = mix(across_x,across_z,up.x*up.x/max(.001,dot(up.xz,up.xz)));
		float cleft = 1.-smoothstep(.11,.49,ledge.r*.57+debris.r*.28+beds.r*.15);
		float strata = (ledge.g-.5)*.74+(ledge.a-.5)*.22-.36*cleft;
		float face = smoothstep(.196,.631,rock+.52*strata+.135*joint);
		float intensity = fade*ledges*face;
		vec3 limestone = mix(vec3(.115,.091,.074),vec3(.205,.197,.176),clamp(.36+faults+alpine*.48,.0,1.));
		pigment = mix(pigment,limestone,intensity*.46);
		pigment *= 1.+intensity*(strata*.81+joint*.53);
		surface += ledges*(.089+.266*face)*strata;
	}
	float fine = 1.-smoothstep(74.,460.,metres);
	if (wind>.001) {
		// 长沙脊和小风纹方向一致，细沙有缓迎风坡和短背风坡。
		vec2 axis = vec2(dot(field,vec2(.71,.704)),dot(field,vec2(-.704,.71)));
		vec4 dunes = texture(erosion_field,axis/1630.);
		vec4 ridges = texture(erosion_field,axis/91.+dunes.rg*.096);
		float sand = .76*(dunes.b-.5)+.43*(ridges.b-.5);
		vec3 ocher = mix(vec3(.313,.199,.103),vec3(.577,.45,.279),.5+sand);
		pigment = mix(pigment,ocher*(1.+.16*(debris.a-.5)),wind*fade*.76);
		surface = mix(surface,4.6*(dunes.b-.5)+.284*(ridges.b-.5),wind);
		if (metres<48.) {
			float ripple = texture(erosion_field,axis/2.87+.034*ridges.rg).b-.5;
			surface += wind*.011*ripple*(1.-smoothstep(11.,46.,metres));
		}
	}
	if (fine>.001 && fd_detail>0) {
		vec4 close = texture(erosion_field,plane/19.24+debris.rr*.011);
		float gravel = .48*(close.r-.5)+.54*(close.g-.5)+.27*(close.a-.5);
		surface += fine*(.013*grass+.069*rock+.021*snow)*gravel;
		pigment *= 1.+fade*fine*gravel*(.25*grass+.57*rock+.091*snow);
	}
	bump += fade*relief_slope(pos,up,surface,.124+.34*rock+.17*wind);
}
