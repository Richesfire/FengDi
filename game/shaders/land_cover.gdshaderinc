// 近地块和远山按同一个米制坐标计算植被、土色和露岩，避免加载边界换色。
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

// 相同高度下，积雪会被陡壁和朝阳面打断。远近网格共用米制坐标，山脊不整片涂白。
float snow_cover(vec2 field, float snow_height_m, vec3 normal_ws) {
	float rock = smoothstep(0.04,0.29,1.0-clamp(normal_ws.y,0.0,1.0));
	float aspect = dot(normal_ws.xz,vec2(0.46,0.89));
	float drift = (earth_noise(field*.0029)-.5)*340.0+(earth_noise(field*.013)-.5)*95.0;
	float cold = snow_height_m-snow_line+drift-aspect*220.0-rock*260.0;
	return smoothstep(15.0,650.0,cold)*(1.0-.86*rock);
}


vec3 land_cover(vec2 position_m,vec3 ground_far,vec3 ground_near,float ts_end,
		float snow,float slope,float city_mask,out float land_dry) {
	vec2 land_km = position_m * 0.001;
	float land_warp = earth_noise(land_km*2.85);
	float patchiness = earth_noise(land_km*5.2 + vec2(land_warp*2.1, -land_warp*1.6))*0.64
			+ earth_noise(land_km*13.1 + vec2(3.7,6.2))*0.25 + earth_noise(land_km*33.0)*0.11;
	land_dry = smoothstep(0.18,0.90,patchiness);
	float land_plain = smoothstep(0.0,0.085,ground_far.g-ground_far.b)*(1.0-snow);
	vec3 land_earth = mix(vec3(0.40,0.43,0.48),vec3(0.87,0.64,0.57),land_dry);
	ground_far *= mix(vec3(1.0),land_earth,land_plain*0.9);
	// 裸岩随实际坡度出现，山麓与冲积平原保留本地底色。
	float stone = smoothstep(0.028,0.23,slope+0.035*(patchiness-0.5))*(1.0-snow);
	ground_far = mix(ground_far,vec3(0.16,0.137,0.11)*(0.72+patchiness*0.56),stone*0.69);
	vec3 land_surface = mix(ground_far, ground_near, ts_end);
	land_surface *= 1.0 + (patchiness-0.5)*0.28*(1.0-city_mask);
	land_surface = mix(land_surface,vec3(dot(land_surface,vec3(0.299,0.587,0.114))),0.16*land_plain*(1.0-city_mask));
	return land_surface;
}


// 超出 96 km 局部底图时，近地块与远山共同淡入气候底色，不在纹理边界拉长最后一行。
vec3 regional_surface(vec2 meters,vec2 field,float h,float snow){
	vec2 uv = meters/96000.0+0.5;
	float edge = max(abs(meters.x),abs(meters.y));
	vec3 fallback = mix(vec3(0.39,0.295,0.145),vec3(0.105,0.201,0.066),smoothstep(0.16,0.78,veg_center));
	fallback = mix(fallback,vec3(0.18,0.17,0.15),0.58*smoothstep(1600.0,2700.0,h));
	fallback = mix(fallback,vec3(0.73,0.77,0.81),snow);
	vec3 ground = mix(texture(world_color,uv).rgb,fallback,smoothstep(36500.0,47500.0,edge));
	ground = mix(ground,vec3(.73,.77,.81),snow);
	float n = mix(texture(noise_tex,field*0.0011+vec2(0.21,0.63)).r,texture(noise_tex,field*0.004+vec2(0.57,0.19)).r,0.4);
	return ground*(0.92+0.16*texture(noise_tex,field*0.00045).r)*(0.86+0.30*n);
}
