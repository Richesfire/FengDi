shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// 老构件的 4×4 图集编址保留，新补的梁枋和灯具沿用相同表面，UV.x 从 1 开始。
global uniform vec4 fd_sun;
uniform sampler2D grain : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D original : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 point_m;
varying vec3 face_n;
varying vec3 world;
varying flat float tint;
varying vec3 across_view;
varying vec3 along_view;

void vertex() {
	point_m = VERTEX;
	face_n = abs(NORMAL);
	world = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	tint = fract(float(INSTANCE_ID)*.618034+MODEL_MATRIX[3].x*.0317+MODEL_MATRIX[3].z*.0129);
	vec3 across = face_n.x>.70 ? vec3(0.,0.,1.) : vec3(1.,0.,0.);
	across_view = normalize(mat3(MODELVIEW_MATRIX)*across);
	along_view = normalize(mat3(MODELVIEW_MATRIX)*(face_n.y>.70 ? vec3(0.,0.,1.) : vec3(0.,1.,0.)));
}

float seam(float x,float width) {
	float w = max(.001,fwidth(x));
	float edge = abs(fract(x+.5)-.5);
	return (1.-smoothstep(width-.4*w,width+.64*w,edge))*(1.-smoothstep(.13,.51,w));
}

float noise_m(vec2 uv) {
	return texture(grain,uv).r-.5;
}

void fragment() {
	vec3 p = point_m;
	vec2 plane = face_n.y>.70 ? p.xz : vec2(face_n.x>.7 ? p.z : p.x,p.y);
	vec2 base = face_n.y>.70 ? world.xz : vec2(world.x+world.z,world.y);
	float meters = length(VERTEX);
	float detail = 1.-smoothstep(42.,125.,meters);
	float coarse = noise_m(base/53.7);
	float fine = noise_m(base/7.8);
	float grit = noise_m(vec2(base.x*.72-base.y*.46,base.x*.46+base.y*.72));
	vec3 color = vec3(.14);
	vec3 light = vec3(0.);
	vec2 bump = vec2(0.);
	float spec = .23;
	float rough = .88;
	float metal = .0;
	float darkness = 1.-smoothstep(.12,.75,fd_sun.w);
	ivec2 id = ivec2(floor(UV*4.));
	if (id.y==0 && id.x==0) {
		// 夯层只在露土和风化处显现，墙顶避雨，柱脚留潮土与溅泥。
		float drip = noise_m(vec2(base.x*.49,base.y*.028)+.009*fine);
		float cap = UV2.x>1. ? UV2.x : 2.65;
		float crown = smoothstep(cap-.82,cap+.20,p.y+.16*coarse);
		float stain = smoothstep(.08,.37,drip-.13*coarse+.18*fine);
		float wash = .78+.36*coarse+.20*fine+.21*grit;
		float dark = 1.-smoothstep(.28,1.46,p.y+.53*fine+.58*coarse+.15*drip);
		float row = p.y*3.45+.11*coarse+.036*fine+.024*grit;
		float lift = noise_m(vec2(base.x*.012,floor(row)*.071));
		float mark = seam(row,.013);
		float exposed = smoothstep(.19,.74,.40+.92*coarse+.57*fine+.19*grit+.54*dark);
		vec3 clay = mix(vec3(.265,.178,.104),vec3(.37,.285,.196),tint);
		vec3 lime = mix(vec3(.385,.315,.220),vec3(.465,.400,.311),tint);
		color = mix(lime,clay,exposed)*wash;
		color *= 1.-.33*dark-.21*crown-(.09+.13*crown)*stain;
		color *= 1.+exposed*detail*(.19*lift-.105*mark);
		float base_h = 1.-smoothstep(.26,.30,p.y+.025*fine);
		float mortar = max(seam(plane.x*1.53+mod(floor(p.y*7.35),2.)*.41,.019),seam(p.y*7.35,.046));
		color = mix(color,vec3(.134,.121,.10)*(.9+.34*coarse+.32*grit-.31*mortar),base_h);
		bump = vec2(.21*grit+.08*drip,.12*fine-.12*grit-.068*mark*exposed);
	} else if (id.y==0 && id.x==1) {
		// 出檐至脊的筒瓦方向与檐口瓦当一致。给每一垄和每一片烧制色差。
		float rib = p.x*3.56;
		float wave = .5+.5*cos(6.2831853*rib);
		float roll = smoothstep(.62,.99,wave);
		float courses = abs(p.z)*3.44+.024*fine;
		float lip = seam(courses,.055);
		float groove = seam(rib+.18,.026)+seam(rib-.18,.026);
		float visible = (1.-smoothstep(.20,.68,fwidth(rib)))*detail;
		float batch = noise_m(vec2(floor(rib+.5)*.06,floor(courses)*.19));
		float line = .135*roll-.27*lip*(1.-.62*roll)-.25*groove-.09*fract(courses)+.33*batch;
		vec3 fired = mix(vec3(.061,.071,.076),vec3(.123,.116,.103),tint);
		color = fired*(.93+.26*coarse+.28*fine+.10*grit+line*visible);
		if (face_n.y<.30) {
			color *= .71+.20*seam(p.x*3.56,.027);
		}
		bump = vec2(.55*sin(rib*6.2831853)*smoothstep(.14,.92,wave),.16*sign(p.z)*lip)*visible;
		spec = .32;
		rough = .74-.09*roll*visible;
	} else if (id.y==0 && (id.x==2 || id.x==4 || id.x==5 || id.x==10)) {
		// 顺纹截木。梁与门扇的纤维走向不同，木节扰动年轮，漆木只留细纹。
		vec2 wood_uv = (id.x==4 || id.x==10) ? plane.yx : plane;
		float seed = noise_m(wood_uv*vec2(.089,.045));
		float streak = noise_m(wood_uv*vec2(1.63,.063)+vec2(.075*seed,.0));
		float fiber = noise_m(wood_uv*vec2(4.92,.080)+vec2(.21*seed+.021*streak,.0));
		float board = seam(wood_uv.x*3.48+.009*fine,.014);
		vec3 wood = mix(vec3(.092,.043,.020),vec3(.168,.077,.039),tint);
		if (id.x==4 || id.x==10) {
			wood *= vec3(.84,.82,.79);
		} else if (id.x==5) {
			wood = vec3(.245,.049,.021);
			rough = .59;
		}
		color = wood*(.94+.31*coarse+.24*fine+.62*streak+.39*fiber-.26*board);
		color *= .51+.49*smoothstep(.0,.73,p.y);
		if (id.x==10) { color *= .51; }
		bump = vec2(.14*streak+.18*fiber-.078*board,.09*grit);
		if (id.x==4) { bump = bump.yx; }
		rough -= .09;
	} else if (id.y==1 && id.x==0) {
		vec2 grid = plane*(face_n.y>.7 ? vec2(1.12,1.89) : vec2(1.41,3.68));
		grid.x += mod(floor(grid.y),2.)*.47;
		float joint = max(seam(grid.x,.017),seam(grid.y,.034));
		float slab = noise_m(floor(grid)*.122);
		color = vec3(.17,.156,.135)*(.83+.38*coarse+.30*fine+.38*grit+.44*slab-.36*joint*detail);
		bump = vec2(.26*grit-.091*joint,.19*fine-.08*grit);
	} else if (id.y==1 && id.x==1) {
		// 窗背明暗按整栋、整排变化，远处细棂合并为稳定的泛光，不随帧闪烁。
		float lattice = max(seam(plane.x*6.3,.049),seam(plane.y*4.75,.048));
		lattice = max(lattice,.91*max(seam(plane.x*1.575,.024),seam(plane.y*1.58,.033)));
		float occupied = smoothstep(.08,.29,fract(tint+.36*floor(p.y/3.2)+.42));
		float warmth = .66+.54*coarse+.25*fine;
		color = mix(vec3(.167,.124,.083)*(.91+.24*fine),vec3(.046,.021,.009),lattice);
		light = vec3(.84,.34,.091)*darkness*occupied*warmth*(1.-.965*lattice);
		bump = vec2(.06*lattice,.11*lattice);
	} else if (id.y==0 && id.x==6) {
		float slat = max(seam(plane.x*7.,.041),seam(plane.y*5.5,.034));
		float wick = .92+.075*sin(TIME*3.71+tint*43.)+.032*sin(TIME*8.73+tint*23.);
		color = mix(vec3(.65,.34,.124),vec3(.109,.047,.012),slat);
		light = vec3(3.46,.843,.085)*darkness*wick*(1.-.91*slat);
		rough = .71;
	} else if (id.y==0 && id.x==7) {
		float end = seam(p.x*3.56,.145);
		color = vec3(.076,.087,.09)*(.8+.29*fine+.16*grit+.36*end);
		bump.x = .22*sin(p.x*22.37);
		rough = .68;
	} else if (id.y==0 && id.x==8) {
		vec3 cloth = tint>.6 ? vec3(.29,.071,.041) : tint<.32 ? vec3(.054,.095,.115) : vec3(.435,.301,.157);
		float crease = noise_m(vec2(plane.x*.42,plane.y*.072));
		color = cloth*(.84+.32*coarse+.41*crease+.13*grit);
		bump = vec2(.4*crease,.14*grit);
	} else if (id.y==0 && id.x==9) {
		color = vec3(.147,.099,.043)*(.84+.31*coarse+.29*fine+.26*grit);
		rough = .57;
		metal = .43;
	} else if (id.y==0 && id.x==11) {
		color = mix(vec3(.218,.084,.042),vec3(.068,.043,.025),tint)*(.89+.19*fine+.27*grit);
		rough = .46;
		spec = .39;
	} else if (id.y==0 && id.x==12) {
		float winding = p.x*35.+1.25*atan(p.z,p.y-1.671);
		float twist = seam(winding,.13);
		color = vec3(.242,.157,.073)*(.91+.43*fine+.32*grit-.55*twist);
		bump.x = .14*sin(winding*6.283)*detail;
	} else if (id.y==0 && id.x==13) {
		float inner = 1.-smoothstep(.39,.69,max(abs(p.x),abs(p.z)));
		color = vec3(.006,.013,.012)*(.38+inner+.4*fine);
		spec = .16*inner;
		rough = .39;
	} else {
		color = texture(original,UV).rgb*(.89+.28*coarse+.16*fine);
	}
	vec3 face = dot(NORMAL,VIEW)<0. ? -NORMAL : NORMAL;
	NORMAL = normalize(face+(across_view*bump.x+along_view*bump.y)*detail);
	ALBEDO = max(color,vec3(.004));
	SPECULAR = spec;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = light;
}
