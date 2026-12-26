shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// 马的三个显示层各有一张小型静止姿势坐标表。毛流跟随关节，奔跑时不会在皮肤上滑动。
uniform sampler2D rest_shape : filter_nearest, repeat_disable;
uniform sampler2D pigment : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D surface_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D fibre : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mottle : filter_linear_mipmap, repeat_enable;
global uniform vec4 fd_sun;
varying vec3 bind_pos;

void vertex() {
	bind_pos = texelFetch(rest_shape,ivec2(VERTEX_ID % 256,VERTEX_ID / 256),0).rgb;
}

// 以米为单位的肌肉起伏。每一组肌腱保留凹槽和邻近的隆起，曲面两侧分别对称取样。
float ridge(vec2 xy, vec2 center, vec2 width, float lean) {
	vec2 q = xy-center;
	q.x += lean*q.y;
	q /= width;
	return exp(-dot(q,q));
}

void fragment() {
	vec3 p = bind_pos;
	float lateral = abs(p.x);
	vec2 side = p.zy;
	vec3 original = texture(pigment,UV).rgb;
	vec2 n = texture(surface_normal,UV).xy*2.-1.;
	float cap = 1.-smoothstep(.082,.125,p.y);
	// 眼球向两侧略朝前。使用各自的切平面，让眼睑、虹膜和横瞳在侧面保留正常比例。
	vec3 socket = vec3(lateral,p.yz)-vec3(.1092,1.826,1.1818);
	vec2 iris = vec2(dot(socket,vec3(-.537,-.081,.84)),dot(socket,vec3(-.009,.996,.09)))/vec2(.023,.015);
	float radius = length(iris);
	float facing = smoothstep(.089,.109,lateral);
	float eye = (1.-smoothstep(.86,1.035,radius))*facing;
	float lid = (1.-smoothstep(.84,1.56,radius))*facing;
	float muzzle = smoothstep(1.18,1.36,p.z)*smoothstep(1.33,1.43,p.y);
	float tail = (1.-smoothstep(-1.048,-.947,p.z))*(1.-smoothstep(.085,.15,lateral));
	// 尾根下方的臀部 UV 与深色尾毛相邻。只修复这块短毛的图集渗色，保留真尾根。
	float rump = smoothstep(-.97,-.925,p.z)*(1.-smoothstep(-.69,-.32,p.z))
			*smoothstep(.64,.88,p.y)*(1.-smoothstep(1.35,1.391,p.y));
	vec3 fill = mix(vec3(.139,.044,.015),vec3(.2,.065,.022),smoothstep(.97,1.38,p.y));
	original = mix(original,fill,rump*(1.-smoothstep(.103,.161,original.r)));
	float lock = max(1.-smoothstep(.024,.068,original.r),tail);
	float hair = lock*(1.-muzzle)*(1.-cap)*(1.-eye)*smoothstep(.30,.86,p.y);
	float coat = (1.-hair)*(1.-eye)*(1.-cap);
	float side_falloff = smoothstep(.035,.182,lateral);
	float rear = ridge(side,vec2(-.662,1.305),vec2(.225,.194),-.21);
	float haunch = ridge(side,vec2(-.602,1.071),vec2(.148,.222),-.38);
	float thigh = ridge(side,vec2(-.498,1.068),vec2(.064,.198),.42);
	float fold = ridge(side,vec2(-.415,1.038),vec2(.037,.129),.32);
	float chest = ridge(side,vec2(.449,1.166),vec2(.102,.256),.332);
	float blade = ridge(side,vec2(.304,1.249),vec2(.072,.248),.41);
	float flank = ridge(side,vec2(-.291,1.238),vec2(.142,.118),.33);
	float neck = ridge(side,vec2(.651,1.512),vec2(.125,.311),-.70);
	float jaw = ridge(side,vec2(1.031,1.733),vec2(.106,.126),.14);
	float throat = ridge(side,vec2(.929,1.623),vec2(.035,.131),-.27);
	float sculpt = side_falloff*(.013*rear+.014*haunch+.010*thigh-.007*fold
			+.015*chest+.009*blade-.01*flank+.009*neck+.006*jaw-.004*throat);
	// 颈、肩和四肢的短毛各有生长方向。鬃尾沿主轴保留亮暗相间的长绺。
	float neck_sweep = smoothstep(.25,.82,p.z)*smoothstep(1.06,1.52,p.y);
	vec2 plane = vec2(p.z+.41*p.x,p.y+.59*lateral);
	vec2 flank_uv = vec2(plane.x-.18*plane.y,plane.y+.25*plane.x);
	vec2 neck_uv = vec2(plane.x*.71+plane.y*.73,plane.y*.71-plane.x*.73);
	vec2 hair_uv = mix(flank_uv,neck_uv,neck_sweep);
	vec4 grain = texture(mottle,plane*.629);
	vec4 nap = texture(fibre,hair_uv*2.67+.034*grain.rg);
	vec2 long_uv = vec2(p.y-.49*p.z,lateral+.36*p.z+.22*p.y);
	float comb = texture(fibre,long_uv*vec2(1.71,2.6)+.014*grain.ar).g-.5;
	float fleck = .31*(grain.a-.5)+.56*(grain.r-.5);
	float grain_h = .76*(nap.r-.5)+.55*(nap.b-.5);
	float satin = smoothstep(.21,.94,p.y)*(1.-muzzle);
	float sunfade = smoothstep(.80,1.46,p.y+.13*lateral);
	vec3 chestnut = vec3(.109,.032,.016)*mix(.69,1.24,sunfade);
	vec3 bay = mix(original*vec3(.74,.771,.857),chestnut,.44*satin);
	bay *= 1.+.28*fleck+.39*grain_h+.093*blade-.125*flank-.13*fold+.078*rear;
	float sock = 1.-smoothstep(.28,.72,p.y+.059*(grain.g-.5));
	bay = mix(bay,vec3(.013,.008,.006)*(1.+grain_h*.39),sock*.87);
	// 口鼻和眼窝交界的灰毛。保留图集上的眼、鼻孔、蹄冠及尾根。
	float velvet = smoothstep(1.205,1.393,p.z+.032*(grain.g-.5))*(1.-smoothstep(1.504,1.69,p.y));
	vec3 nostril = vec3(lateral,p.yz)-vec3(.0604,1.5334,1.4074);
	float nasal = length(vec2(dot(nostril,vec3(.321,.353,-.879)),dot(nostril,vec3(.13,-.936,-.329)))/vec2(.027,.017));
	float breath = (1.-smoothstep(.68,1.09,nasal))*smoothstep(.034,.051,lateral)*muzzle;
	float lips = (1.-smoothstep(1.464,1.55,p.y))*muzzle;
	vec3 seal = vec3(.040,.024,.018)*(.78+.32*nap.a+.23*grain.b);
	bay = mix(bay,seal,clamp(.81*velvet+.48*lips,0.,.96));
	bay = mix(bay,vec3(.005,.0029,.0022),breath);
	float orbit = ridge(side,vec2(1.172,1.819),vec2(.092,.066),-.15)*facing;
	bay *= 1.-.44*orbit;
	vec3 mane = mix(original,vec3(.009,.005,.0036),.87)*(1.+comb*1.41);
	ALBEDO = mix(mix(original,bay,coat),mane,hair);
	ALBEDO = mix(ALBEDO,vec3(.026,.012,.007)*(1.+.41*grain_h),lid*.79);
	float pupil = 1.-smoothstep(.87,1.03,length((iris+vec2(.022,.04))/vec2(.71,.294)));
	vec3 honey = vec3(.046,.018,.006)*(.69+.61*nap.b)*(1.-.53*smoothstep(.25,.87,radius));
	honey *= 1.-.58*smoothstep(-.21,.51,iris.y);
	ALBEDO = mix(ALBEDO,mix(honey,vec3(.0028,.0019,.0014),pupil),eye);
	float height = (sculpt + .00023*grain_h+.00039*fleck)*coat + .00055*comb*hair;
	vec3 normal = normalize(NORMAL + (TANGENT*n.x+BINORMAL*n.y)*.53);
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec3 r1 = cross(dy,normal);
	vec3 r2 = cross(normal,dx);
	float det = dot(dx,r1);
	vec3 grad = (r1*dFdx(height)+r2*dFdy(height))*sign(det)/max(abs(det),1.e-9);
	NORMAL = normalize(normal-grad*min(1.,.57/max(length(grad),.001))*(1.-eye));
	// 角膜上缘反射天光。取反射方向，跟随镜头移动，进入夜间后由环境反射接替。
	vec3 reflected = mat3(INV_VIEW_MATRIX)*reflect(-VIEW,NORMAL);
	float glint = smoothstep(.28,.83,reflected.y);
	EMISSION = vec3(.039,.049,.069)*eye*glint*(1.-smoothstep(.45,.93,radius))*fd_sun.w;
	float soft = clamp(.704+.107*fleck-.096*sunfade+.13*grain_h,.52,.89);
	ROUGHNESS = mix(mix(soft,.599+.16*comb,hair),.66,cap);
	ROUGHNESS = mix(mix(ROUGHNESS,.57+.21*breath,muzzle),.194,eye);
	SPECULAR = .315+.059*hair+.062*muzzle+.233*eye-.24*breath;
	RIM = .086*coat+.045*hair;
	RIM_TINT = .71;
}
