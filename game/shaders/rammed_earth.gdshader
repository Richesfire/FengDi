shader_type spatial;
// 表面编号由 Blender 材质的 fd_finish 设置。全城共用同一个材质，不给墙段逐件贴图。
render_mode diffuse_burley,specular_schlick_ggx;
uniform sampler2D grain : repeat_enable,filter_linear_mipmap;
varying vec3 pos;
varying vec3 orient;
varying vec3 home;
varying float scale_y;

void vertex() {
	pos = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	orient = MODEL_NORMAL_MATRIX*NORMAL;
	home = VERTEX;
	scale_y = length(MODEL_MATRIX[1].xyz);
}

float noise2(vec2 uv) {
	return texture(grain,uv).r - .5;
}
float course(float v,float spread) {
	float aa = max(.001, fwidth(v));
	float bar = abs(fract(v)-.5);
	return (1.-smoothstep(spread,spread+aa,bar)) * (1.-smoothstep(.16,.55,aa));
}

void fragment() {
	vec3 n = abs(orient);
	bool top = n.y>max(n.x,n.z);
	bool flank = n.x>n.z;
	vec2 plane = top ? pos.xz : flank ? pos.zy : pos.xy;
	float far_fade = 1.0-smoothstep(40.,190.,length(VERTEX));
	float broad = noise2(plane * vec2(.013,.021));
	float fine = noise2(plane * .180);
	float stain = noise2(plane * vec2(.12,.016));
	float mixvalue = 1. + .40*broad + .35*fine;
	float hard = .9;
	float metal = .0;
	int group = int(round(UV.x * 8.));
	if (group==1) {
		float tier = home.y*scale_y;
		float level = tier*3.13+.37*broad+.13*fine;
		float ram = noise2(vec2(plane.x*.032,floor(level)*.18));
		float lifts = course(level+.5,.021);
		float mottling = noise2(plane*vec2(.029,.17));
		mixvalue = .92 + .44*broad + .56*fine + .27*mottling + stain*.116;
		if (!top) {
			mixvalue += far_fade*(.196*ram-.092*lifts);
			mixvalue *= .73+.27*smoothstep(.0,2.95,tier+.2*stain);
			float drain = 1.-smoothstep(0.,2.55,abs(home.y-10.3));
			mixvalue -= drain*max(stain+.25,.0)*.21;
		}
	} else if (group==2) {
		vec2 grid = plane * (top ? vec2(.85,1.67) : vec2(.92,2.5));
		grid.x += mod(floor(grid.y),2.)*.5;
		float mortar = max(course(grid.x+.5,.015),course(grid.y+.5,.035));
		float unit = noise2(floor(grid)*.135);
		mixvalue = .91+.37*fine+.41*broad+far_fade*(unit*.45-.29*mortar);
	} else if (group==3 || group==4) {
		float f = noise2(plane * vec2(.037,.345));
		mixvalue = .96+.26*broad+.19*fine+f*(group==3?.42:.13);
		hard = group==4 ? .61 : .80;
	} else if (group==5) {
		vec2 dir = abs(orient.x)>abs(orient.z) ? home.zx : home.xz;
		float roll = dir.x*3.15;
		float rows = dir.y*3.9;
		float raised = sin(roll * 6.28318)*(1.-smoothstep(.12,.49,fwidth(roll)));
		mixvalue = .85 + .31*broad+.29*fine + far_fade*(.26*raised-.15*course(rows,.03));
		hard = .76;
	} else {
		hard = .55;
		metal = .08;
	}
	ALBEDO = COLOR.rgb*max(.29,mixvalue);
	ROUGHNESS = hard;
	METALLIC = metal;
	SPECULAR = .24;
}
