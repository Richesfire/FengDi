// 近地块和远山按同一个米制坐标计算植被、土色和露岩，避免加载边界换色。
global uniform vec4 fd_sun;
float earth_noise(vec2 uv) {
	vec2 cell = floor(uv);
	vec2 u = smoothstep(vec2(0.0),vec2(1.0),fract(uv));
	// 相邻块共享的格角必须先求整数坐标再散列。浮点相位叠加会在远处留下方格。
	vec4 x = cell.x + vec4(0.0,1.0,0.0,1.0);
	vec4 y = cell.y + vec4(0.0,0.0,1.0,1.0);
	vec4 a = fract(x*0.1031);
	vec4 b = fract(y*0.1030);
	vec4 c = fract(x*0.0973);
	vec4 d = a*(b+33.33) + b*(c+33.33) + c*(a+33.33);
	vec4 v = fract((a+b+2.0*d)*(c+d));
	return mix(mix(v.x,v.y,u.x),mix(v.z,v.w,u.x),u.y);
}

// 天空和地表共用周期为 31 公里的云量及漂移量。远近景共用同一组采样尺度。
global uniform vec2 fd_cloud_origin;
uniform sampler2D weather_field : filter_linear_mipmap, repeat_enable;

float cloud_light(vec2 local_m) {
	float day = smoothstep(.07,.45,fd_sun.y);
	vec2 trace = fd_sun.xz * (1.98/max(.16,fd_sun.y));
	vec2 uv = (local_m*.001+trace+fd_cloud_origin)*(1./31.);
	vec2 layer = textureLod(weather_field,uv,2.25).rg;
	float shadow = smoothstep(.48,.75,dot(layer,vec2(.79,.21))+(veg_center-.65)*.12);
	return 1.-shadow*day*.285;
}

// 高山风雪沿避风沟谷沉积。日照坡和岩壁在同一海拔也能露出砂石。
float snow_cover(vec2 field,float height_m,vec3 up) {
	float stone = smoothstep(.031,.324,1.-clamp(up.y,0.,1.));
	float aspect = dot(up.xz,vec2(.37,.91));
	vec4 drifts = texture(weather_field,field/3460.);
	vec4 ledge = texture(weather_field,(field+vec2(.39,.84)*height_m)/614.);
	float drift = (drifts.g-.5)*304.+(drifts.a-.5)*204.+(ledge.a-.5)*169.;
	float cold = height_m-snow_line+drift-aspect*231.-stone*242.;
	return smoothstep(51.,257.,cold)*(1.-.968*stone);
}

// 气候和真实地形决定底色，丘间杂草、山脊与冲沟以三组波长打散缓坡。
vec3 land_cover(vec2 field,vec3 far_color,vec3 near_color,float detail,float snow,
		float slope,float settlement,out float dry) {
	vec4 patch = texture(weather_field,field/4200.);
	vec4 erosion = texture(weather_field,field/673.+vec2(.11,-.087)*patch.g);
	float fine = texture(weather_field,field/135.+erosion.rg*.094).a;
	dry = smoothstep(.17,.85,.44*patch.g+.29*erosion.r+.14*erosion.a+.13*fine);
	float cover = (1.-settlement)*(1.-snow);
	float fertile = smoothstep(.06,.4,veg_center);
	float ridge = smoothstep(.021,.185,slope+.125*(erosion.a-.5)+.042*(fine-.5));
	vec3 scree = mix(vec3(.096,.088,.073),vec3(.227,.192,.147),.58*patch.r+.42*erosion.a);
	vec3 slope_color = mix(vec3(.43,.525,.53),vec3(.99,.782,.657),dry);
	far_color *= mix(vec3(1.),slope_color,(1.-snow)*fertile*.91);
	far_color = mix(far_color,scree,ridge*(1.-snow)*.78);
	vec3 result = mix(far_color,near_color,detail);
	float erosion_tone = .54*(erosion.a-.5)+.39*(patch.g-.5)+.41*(fine-.5);
	result *= 1.+erosion_tone*cover*(.65+.41*ridge);
	vec3 dry_grass = result*vec3(1.15,.98,.839);
	result = mix(result,dry_grass,cover*fertile*dry*(1.-ridge)*.80);
	return result;
}

// 高程底图到边缘时渐入当地气候，避免镜头拉远后把最后一行像素延伸到天边。
vec3 regional_surface(vec2 meters,vec2 field,float height_m,float snow) {
	vec2 uv = meters/96000.+.5;
	float edge = max(abs(meters.x),abs(meters.y));
	vec3 fallback = mix(vec3(.39,.295,.145),vec3(.096,.147,.056),smoothstep(.16,.78,veg_center));
	fallback = mix(fallback,vec3(.18,.17,.15),.58*smoothstep(1600.,2700.,height_m));
	vec3 ground = mix(texture(world_color,uv).rgb,fallback,smoothstep(36500.,47500.,edge));
	ground = mix(ground,vec3(.677,.722,.78),snow);
	vec2 fold = texture(weather_field,field/13820.).ra;
	return ground*(1.+.27*(fold.x-.5)+.22*(fold.y-.5));
}
