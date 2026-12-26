shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D pigment : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D surface_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D response : filter_linear_mipmap, repeat_enable;
uniform sampler2D fibre : filter_linear_mipmap, repeat_enable;
uniform sampler2D mottle : filter_linear_mipmap, repeat_enable;
uniform bool dyed = false;

void fragment() {
	vec3 base = texture(pigment,UV).rgb;
	vec2 n = texture(surface_normal,UV).xy*2.-1.;
	float source_roughness = texture(response,UV).g;
	// RenBody 图集的下半部是袍、裤和压边。眼睛与发髻各自有独立分区。
	float cloth = step(.526,UV.y);
	float hair = (1.-cloth)*step(.525,UV.x)*(1.-step(.838,UV.x))*(1.-step(.151,UV.y));
	float eyes = step(.838,UV.x)*(1.-step(.146,UV.y));
	float skin = (1.-cloth)*(1.-hair)*(1.-eyes);
	vec4 grain = texture(mottle,UV*3.657);
	vec4 nap = texture(fibre,UV*6.8+grain.rg*.012);
	float flax = texture(fibre,UV.yx*7.7).a-.5;
	// 经纬互压的高低差只在像素足以辨认纱线时显示。远处依赖原始法线和 MIP 层。
	vec2 phase = UV*vec2(863.,826.);
	vec2 w = fwidth(phase);
	float weight = 1.-smoothstep(.19,.55,max(w.x,w.y));
	phase += (grain.ra-.5)*.46;
	vec2 yarn = sin(phase*6.283185);
	float thread = (yarn.x*yarn.y)*weight;
	float bleach = .37*(grain.g-.5)+.59*(nap.a-.5)+.46*flax+.25*(grain.b-.5);
	vec3 robe = base*vec3(.85,.844,.811)*(1.+.294*bleach+.080*thread);
	vec3 dermis = base*vec3(1.035,1.006,.988)*(1.+.065*(nap.a-.5));
	// 粗布比皮肤散射宽，鼻梁和额头保留原贴图的油脂区。脸部染色在容貌系统中完成。
	ALBEDO = mix(mix(base,robe,cloth),dermis,skin);
	if (dyed) { ALBEDO *= COLOR.rgb; }
	n *= .74+.218*cloth;
	n += cloth*(.075*yarn.yx*weight+.153*(nap.ga-.5)) + skin*.051*(nap.ar-.5);
	NORMAL_MAP = vec3(.5+.5*n,1.);
	NORMAL_MAP_DEPTH = 1.;
	float rough = clamp(source_roughness+.063*(nap.a-.5),.28,.95);
	ROUGHNESS = mix(rough,max(.782,rough)+.047*bleach,cloth);
	ROUGHNESS = mix(ROUGHNESS,clamp(rough*.874,.476,.719),skin);
	ROUGHNESS = mix(mix(ROUGHNESS,.54+.145*(nap.g-.5),hair),.21,eyes);
	SPECULAR = .206*cloth+.308*skin+.358*hair+.464*eyes;
	RIM = .104*cloth+.047*hair;
	RIM_TINT = .76;
	BACKLIGHT = ALBEDO*skin*vec3(.075,.028,.013);
}
