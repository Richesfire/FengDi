shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D fibre : filter_linear_mipmap_anisotropic, repeat_enable;
global uniform int fd_detail;
varying flat vec3 tone;
varying float reach;

void vertex() {
	tone = COLOR.rgb;
	float metres = distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz,MODEL_MATRIX[3].xyz);
	float limit = fd_detail==0 ? 6. : (fd_detail==1 ? 12. : 17.);
	reach = 1.-smoothstep(.57*limit,limit,metres);
	if (reach<=0.) {
		VERTEX = vec3(0.);
	}
}

void fragment() {
	// 剪出同向的细绺和露空的发梢，不使用半透明表面。原来的实心发束承担阴影。
	float t = UV.y;
	vec2 uv = vec2(t*.54+tone.g,UV.x*.194+tone.g+.009*sin(7.*t+tone.r*9.));
	vec4 fiber = texture(fibre,uv,-.37);
	float filaments = texture(fibre,uv*vec2(.26,.59)).g;
	float edge = abs(2.*UV.x-1.);
	float open = .51*fiber.g+.38*filaments+.11*fiber.r;
	float cutoff = .26+.45*edge*edge+.18*smoothstep(.41,1.,t)+.77*(1.-reach);
	if (open<cutoff) { discard; }
	float shade = (.69+.46*open+.47*filaments)*(.74+.47*tone.r);
	vec3 dark = mix(vec3(.011,.0054,.0037),vec3(.028,.013,.0088),tone.r);
	ALBEDO = dark*shade*(.75+.27*t);
	vec3 face = FRONT_FACING ? NORMAL : -NORMAL;
	NORMAL = normalize(face+vec3(.095*(fiber.g-.5),.072*(filaments-.5),0.));
	ROUGHNESS = clamp(.657-.239*filaments+.093*fiber.b,.46,.72);
	SPECULAR = .343;
	RIM = .094;
	RIM_TINT = .45;
}
