// 城里的铺地坐标以城心为原点，单位为米。夯土、砂砾和磨痕与大地共用材质库。
// xy 传回沿世界 XZ 的法线扰动，z 是它在地形法线细节中的权重。
uniform sampler2D cartway : filter_linear_mipmap_anisotropic, repeat_enable;

float town_seed(vec2 cell) {
	vec3 a = fract(cell.xyx * vec3(.1031,.11369,.13787));
	a += dot(a,a.yzx+31.32);
	return fract((a.x+a.y)*a.z);
}

// 车轮痕迹只在土质松软的路段显露。主辙和旧辙分别有自己的方向和深浅。
vec2 wheel_mark(vec2 across, vec2 drift, float gauge, vec2 worn) {
	vec2 edge = abs(across+drift)-gauge;
	return (1.-smoothstep(vec2(.016),vec2(.151),abs(edge)))*worn;
}

void town_soil(vec2 p, float dist, float road, float plaza, float shade, float extent,
		inout vec3 base, inout vec3 relief) {
	float weight = clamp(max(plaza,road),0.,1.);
	if (weight>.001) {
		// 斑块的实地宽度从院落到脚下一片浮土不等，避免整地按坊界一刀切。
		vec4 hollow = texture(weather_field,p/467.);
		vec4 patch = texture(weather_field,p/117.+hollow.rg*.047);
		vec4 crumb = texture(weather_field,p/23.2+patch.rg*.039);
		float rain = .75*(hollow.g-.5)+.56*(patch.b-.5)+.47*(crumb.r-.5);
		float worn = .64*(patch.a-.5)+.43*(crumb.g-.5);
		float edge = clamp(shade*.73+4.*road*(1.-road)*.71,0.,1.);
		float verge = smoothstep(.14,.61,.31*edge+.49*shade+rain*.61+worn*.53+.29*(1.-plaza))*(1.-road);
		vec3 loess = mix(vec3(.246,.178,.116),vec3(.176,.131,.093),road*.86+.12*shade);
		vec3 bed = loess*(1.+rain*.66+worn*.48);
		bed = mix(bed,vec3(.086,.10,.041),verge*.81);
		float close_up = 1.-smoothstep(77.,243.,dist);
		vec2 bump = vec2(0.);
		if (close_up>.001) {
			vec2 uv = vec2(.83*p.x+.55*p.y,-.55*p.x+.83*p.y)*.28;
			vec2 cast = p*vec2(.41,.397)+vec2(.095*worn,.13*rain);
			vec3 fines = tile_at(uv,11);
			vec3 stone = tile_at(cast,4);
			float value = clamp(dot(fines,vec3(1.31,4.08,1.86)),.34,1.86);
			float speck = clamp(dot(stone,vec3(.75,3.,.55)),.22,1.68);
			float coarse = clamp(.19+.53*edge+.72*worn+.24*(value-.92)+.32*(crumb.b-.5),.031,.81);
			vec3 grit = mix(stone*vec3(.94,.77,.60),bed*speck,.45);
			vec3 dirt = mix(bed*(.31+value*.81),grit,coarse);
			// 沙粒中偶露卵石与旧蹄印状凹洼，辙迹在较硬的地面自然断开。
			float packed = smoothstep(.12,.77,.43+.62*rain-.51*worn+.28*(crumb.b-.5)+.36*(value-.74));
			dirt *= .84+.26*packed+.23*(speck-.6);
			bed = mix(bed,dirt,close_up);
			vec2 sand_n = terrain_normal(uv,11).xy;
			sand_n = vec2(.83*sand_n.x-.55*sand_n.y,.55*sand_n.x+.83*sand_n.y);
			bump = mix(sand_n*.91,terrain_normal(cast,4).xy*.89,coarse);
			if (road>.4 && extent>1.) {
				vec2 across = extent>=1200. ? p-300.*round(p/300.) : p;
				vec2 drift = vec2(earth_noise(vec2(.056*p.y,14.2)),earth_noise(vec2(2.4,.059*p.x)))-.5;
				drift = drift*.94+vec2(.53,-.46)*worn+vec2(.13,.11)*(crumb.ba-.5);
				vec2 visible = smoothstep(vec2(.19),vec2(.67),crumb.rg+.40*rain+.33*worn);
				vec2 tread = wheel_mark(across,drift,.808,visible);
				// 反复通过的车道先压实一层宽带，轮子两侧留下细浅凸缘。
				vec2 shoulder = abs(abs(across+drift)-.808);
				vec2 lane = (1.-smoothstep(vec2(.078),vec2(.54),shoulder))*(.54+.46*visible);
				vec2 sides = tread*(1.-tread)*sign(across+drift)*sign(abs(across+drift)-.808);
				if (extent>=100.) {
					vec2 cart = abs(across)-3.98-.62*drift+.61*worn;
					vec2 outer = wheel_mark(cart,vec2(0.),.788,.94-.57*visible)*.87;
					tread += outer;
					sides += outer*(1.-outer)*sign(across)*sign(cart)*sign(abs(cart)-.788);
					lane += (1.-smoothstep(vec2(.084),vec2(.51),abs(abs(cart)-.788)))*.69;
				}
				float press = smoothstep(.40,.80,road)*(.54+.46*packed)*close_up;
				float pair = clamp(max(tread.x,tread.y),0.,1.);
				float worn_bed = max(lane.x,lane.y)*press;
				bed = mix(bed,bed*vec3(1.14,1.085,.99),worn_bed);
				bed *= 1.-press*(.44*pair-.45*pair*(1.-pair));
				bump *= 1.-.43*worn_bed;
				bump -= press*.85*sides;
			}
			if (dist<49. && fd_detail>0) {
				vec2 scatter_uv = p/6.4+.079*sin(p.yx*vec2(.172,.233)+p*.089);
				vec4 bits = texture(cartway,scatter_uv)-vec4(128./255.);
				float scatter = (1.-smoothstep(16.,49.,dist))*clamp(.79+1.23*worn+.48*edge,.17,1.);
				// 草秆、砂砾和压进泥里的蹄痕来自同一张无缝高度图。
				bed *= 1.+bits.b*1.75*scatter;
				vec3 tint = mix(vec3(.165,.153,.127),vec3(.39,.272,.114),step(0.,bits.a));
				bed = mix(bed,tint,abs(bits.a)*1.66*scatter);
				bump += bits.rg*1.86*scatter;
			}
		}
		base = mix(base,bed,weight);
		base *= 1.-.42*shade;
		relief = vec3(bump*close_up,weight);
	}
}

// 大门引道和宫内铺装分块错缝。石材色差按块固定，远处先消退窄缝，再合并色块。
void town_flags(vec2 p, float dist, float cover, inout vec3 base, inout vec3 relief) {
	if (cover>.001) {
		vec2 size = vec2(1.10,.57);
		vec2 cell = p/size;
		vec2 aa = max(fwidth(cell),vec2(.0001));
		float fade = 1.-smoothstep(.11,.54,max(aa.x,aa.y));
		float age = earth_noise(p*.31)-.5;
		cell.x += .5*mod(floor(cell.y),2.);
		float tile = town_seed(floor(cell))-.5;
		vec2 to_edge = fract(cell)-.5;
		vec2 margin = (.5-abs(to_edge))*size+.006*age;
		vec2 seam = (1.-smoothstep(vec2(.005),vec2(.023)+size*aa,margin))*fade;
		float joint = max(seam.x,seam.y);
		vec2 uv = p*.166+vec2(.17,.27);
		float mineral = tile_at(uv,5).g;
		vec3 flag = vec3(.211,.197,.173)*(1.+.28*age+.30*tile*(1.-smoothstep(50.,185.,dist))+.66*(mineral-.106));
		flag *= 1.-.48*joint;
		vec2 bump = terrain_normal(uv,5).xy*.21*(1.-smoothstep(18.,130.,dist));
		bump += sign(to_edge)*seam*(1.-seam)*1.34;
		base = mix(base,flag,cover);
		relief = mix(relief,vec3(bump,1.),cover);
	}
}
