shader_type sky;
render_mode use_half_res_pass, disable_fog;

// RGB 是平均云量、风卷、薄层高云。体积场的 R 存储云团内部密度，坐标单位为 km。
uniform sampler2D weather : filter_linear_mipmap, repeat_enable;
uniform sampler3D vapor : filter_linear, repeat_enable;
uniform vec4 solar = vec4(.74, .57, .36, 1.0);
uniform vec2 drift = vec2(0.0);
uniform float humidity = .62;
uniform bool simple_clouds = false;
uniform bool red_horizon = false;
uniform vec3 moon_dir = vec3(.30,.48,-.82);

#include "res://shaders/clear_sky.gdshaderinc"

float billow(vec3 p, float height, float lod) {
	vec4 map = textureLod(weather, p.xz*(1.0/31.0), lod);
	float abundance = (.79*map.r + .21*map.g) + (.176*humidity - .154)
			-.159*(1.-smoothstep(.12,.51,humidity));
	// 云底平，云顶随热气柱隆起。高空风比底层快，沿高度错开采样。
	vec3 updraft = vec3(p.x + .19*height, p.y*1.38, p.z - .09*height);
	float lobe = textureLod(vapor, updraft*(9./31.),0.).r;
	float density = abundance + .55*(lobe-.5);
	float profile = .086*height + .37*height*height + .16*(1.-smoothstep(0.,.18,height));
	return (density-.504-profile)*smoothstep(-.02,.088,height)*(1.-smoothstep(.76,1.,height));
}

// 低太阳和背光云边沿视线的前向散射更强，天空辐照不包含高亮日盘。
vec4 cloud_bank(vec3 rd, vec3 light_dir, float daylight, float mu, bool coarse) {
	float fade = smoothstep(.018,.34,rd.y);
	if (fade < .001) { return vec4(0.); }
	float cosine = sqrt(.0064+rd.y*rd.y);
	float span = 1.22/cosine;
	vec3 origin = vec3(drift.x,0.,drift.y);
	float mip = clamp(log2(1.42/cosine),.0,4.);
	float toward_sun = pow(max(mu,0.),10.);
	float warm = 1.-smoothstep(.025,.40,light_dir.y);
	vec3 light = mix(vec3(1.,.953,.875),vec3(1.,.46,.18),warm);
	vec3 cool = mix(vec3(.25,.33,.45),vec3(.21,.162,.17),warm);
	vec3 base = mix(vec3(.024,.038,.065),cool,daylight);
	float scatter = (1.03+1.35*toward_sun+5.*pow(max(0.,mu),75.))*smoothstep(-.12,.078,light_dir.y);
	vec3 sunlit = light * mix(.29,.94,daylight) * scatter;
	// 斜视时，长光路的云滴渐入大气。远处用经过滤的云量和剪切细节替代离散切片。
	float far_view = 1.-smoothstep(.21,.48,rd.y);
	vec4 distant = vec4(0.);
	if (coarse || far_view>0.) {
		vec2 p = (origin.xz + rd.xz*(1.97/cosine))*(1./31.);
		vec4 a = textureLod(weather,p,1.7+mip);
		vec4 b = textureLod(weather,p+vec2(.17,.038),1.65+mip);
		float mist = smoothstep(.451,.732,.75*a.r+.25*a.g+(humidity-.65)*.19 + .16*(b.g-.5));
		mist *= .19+.81*smoothstep(.11,.48,humidity);
		vec3 col = base + sunlit*(.36+.31*a.g+.20*b.b);
		float a_low = .76*fade*mist;
		distant = vec4(col*a_low,a_low);
		if (coarse || far_view>=1.) { return distant; }
	}
	vec3 combined = vec3(0.);
	float transmit = 1.;
	// 斜视时压缩远处的垂直云程，使相邻取样的间距不大于云团的细部。
	// 由风场决定积分起点，避免把静止的噪点叠在转动的镜头上。
	const int STEPS = 21;
	float stride = span/float(STEPS);
	float foreshorten = smoothstep(.0,.68,rd.y);
	vec3 centre = origin + rd*(1.98/cosine);
	float phase = textureLod(weather,centre.xz*(4./31.),1.6).a;
	for (int i=0; i<STEPS; ++i) {
		float h = (float(i)+mix(.5,phase,.39))/float(STEPS);
		vec3 p = centre + rd*((h-.27)*span)*vec3(foreshorten,1.,foreshorten);
		float density = billow(p,h,mip);
		if (density <= -.042) { continue; }
		float detail = textureLod(vapor,p*(26./31.) + vec3(2.,1.5,.3),0.).r;
		float q = max(0.,density+(detail-.53)*.052);
		q *= smoothstep(.0,.039,q);
		if (q <= .0004) { continue; }
		float step_t = exp(-q * stride * 43.);
		float penumbra = max(0.,billow(p+light_dir*.14, h+light_dir.y*.115,mip)) * 1.1;
		penumbra += max(0.,billow(p+light_dir*.43,h+light_dir.y*.352,mip+.6))*1.65;
		float direct = .12+.88*exp(-8.9*penumbra);
		float powder = .80+.65*(1.-exp(-q*11.));
		vec3 lit = base*(.87+.58*h) + sunlit*direct*powder;
		combined += transmit*(1.-step_t)*lit;
		transmit *= step_t;
		if (transmit<.012) { break; }
	}
	float haze = fade*(.74+.25*smoothstep(.15,.45,rd.y));
	return mix(vec4(combined*haze,(1.-transmit)*haze),distant,far_view);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 sun = normalize(solar.xyz);
	float mu = clamp(dot(d,sun),-1.,1.);
	float day = solar.w;
	float y = clamp(d.y,0.,1.);
	float horizon = exp(-y*5.2);
	if (AT_HALF_RES_PASS) {
		vec4 deck = cloud_bank(d,sun,day,mu,AT_CUBEMAP_PASS || simple_clouds);
		COLOR = deck.rgb;
		ALPHA = deck.a;
	} else {
		float light = smoothstep(-.18,.105,sun.y);
		float glow = pow(max(mu,0.),4.);
		vec3 air = air_light(d,solar);
		if (red_horizon) { air = mix(air,vec3(1,0,0),horizon); }
		float align = max(mu,0.);
		vec3 sun_color = mix(vec3(1.,.39,.13),vec3(1.,.945,.805),smoothstep(.0,.35,sun.y));
		// 平流层卷云比低云漂移得慢，横向风切使其拉丝。
		vec2 high_uv = (d.xz / (y+.105)) * vec2(.097,.125) + drift*(1./31.);
		vec4 high = textureLod(weather,high_uv,clamp(log2(.62/(y+.035)),0.,4.));
		float veil = smoothstep(.39,.8,high.b)*smoothstep(.23,.75,high.g)*smoothstep(.04,.18,y);
		air = mix(air, mix(vec3(.026,.047,.078),sun_color*(.81+.36*glow),light),veil*(.125+.217*humidity));
		if (!AT_CUBEMAP_PASS) {
			float disk = 1.-smoothstep(.0065,.0088,length(d-sun));
			air += (disk*9.5 + 1.92*pow(align,925.) + 4.5*pow(align,6800.))*sun_color*light;
			float moon = max(dot(d,normalize(moon_dir)),0.);
			float lunar = 1.-smoothstep(.009,.011,length(d-normalize(moon_dir)));
			air += vec3(.78,.863,1.)*(lunar*1.04+.095*pow(moon,580.)+.018*pow(moon,28.))*(1.-light);
		}
		COLOR = air*(1.-HALF_RES_COLOR.a) + HALF_RES_COLOR.rgb;
	}
}
