shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// 鞍垫、包边和铜扣沿用 ma_tack 的原始顶点色与蒙皮。把静置时的肩背曲面展开，织纹随马背一起弯折。
uniform sampler2D rest_shape : filter_nearest, repeat_disable;
uniform sampler2D fibre : filter_linear_mipmap_anisotropic, repeat_enable;
varying vec2 cloth_uv;
varying flat vec3 surface;

void vertex() {
	vec3 p = texelFetch(rest_shape,ivec2(VERTEX_ID%256,VERTEX_ID/256),0).rgb;
	float arc = atan(p.x,max(.0001,p.y-1.12))*.384;
	cloth_uv = vec2(p.z,arc);
	float brass = step(.62,COLOR.r)*(1.-step(.40,COLOR.b));
	float yarn = step(COLOR.r,COLOR.b);
	float edge = step(.42,COLOR.r)*(1.-brass)*(1.-yarn);
	surface = vec3(brass,yarn,edge);
}

void fragment() {
	vec3 base = mix(COLOR.rgb/12.92,pow((COLOR.rgb+.055)/1.055,vec3(2.4)),step(vec3(.04045),COLOR.rgb));
	float metal = surface.x;
	float fabric = surface.y;
	vec2 uv = cloth_uv;
	vec4 grain = texture(fibre,uv*1.38);
	float nap = texture(fibre,uv.yx*1.86).a-.5;
	float wool = (grain.a-.5)*.45+nap*.43+(grain.b-.5)*.19;
	// 稀疏压线用实际米数定间距。亚像素折线逐步淡出，避免骑行时出现摩尔纹。
	vec2 bias = vec2(uv.x+uv.y,uv.x-uv.y)/.054;
	vec2 span = max(fwidth(bias),vec2(.001));
	vec2 thread = abs(fract(bias+.5)-.5);
	vec2 grooves = (1.-smoothstep(vec2(.016),vec2(.036)+span*.6,thread))*(1.-smoothstep(.044,.28,span));
	float seam = max(grooves.x,grooves.y)*fabric;
	float scuff = smoothstep(.39,.58,abs(uv.y));
	float worn = .51*(grain.b-.5)+.39*(grain.r-.5);
	vec3 leather = base*vec3(.93,.78,.74)*(1.+.44*worn);
	vec3 dyed = base*vec3(.92,.884,.842)*(1.+wool-.265*seam+.12*scuff);
	vec3 copper = base*vec3(1.14,.97,.75)*(1.+.25*worn);
	ALBEDO = mix(mix(leather,dyed,fabric),copper,metal);
	vec3 n = FRONT_FACING ? NORMAL : -NORMAL;
	float relief = mix(.00016*worn,.00058*wool-.00072*seam,fabric);
	vec3 a = cross(dFdy(VERTEX),n);
	vec3 b = cross(n,dFdx(VERTEX));
	float det = dot(dFdx(VERTEX),a);
	vec3 slope = (a*dFdx(relief)+b*dFdy(relief))*sign(det)/max(1.e-9,abs(det));
	NORMAL = normalize(n-slope*min(1.,.23/max(length(slope),.001)));
	ROUGHNESS = mix(.596+.08*surface.z+.266*fabric+.094*wool,.383+.11*worn,metal);
	METALLIC = metal*.79;
	SPECULAR = .28+.08*metal;
	RIM = .12*fabric;
	RIM_TINT = .79;
}
