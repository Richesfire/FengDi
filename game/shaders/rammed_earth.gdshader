shader_type spatial;
// Blender 的 fd_finish 标明夯土、石、木、漆、瓦、金属。墙段伸缩拼接，夯层沿世界坐标连续。
render_mode diffuse_burley,specular_schlick_ggx;
global uniform vec4 fd_sun;
uniform sampler2D grain : repeat_enable,filter_linear_mipmap_anisotropic;
varying vec3 pos;
varying vec3 orient;
varying vec3 home;
varying float scale_y;

void vertex() {
	pos = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	orient = MODEL_NORMAL_MATRIX*NORMAL;
	home = VERTEX;
	scale_y = length(MODEL_MATRIX[1].xyz);
}

float noise2(vec2 uv) {
	return texture(grain,uv).r-.5;
}
float course(float v,float spread) {
	float aa = max(.001,fwidth(v));
	float edge = abs(fract(v+.5)-.5);
	return (1.-smoothstep(spread-.4*aa,spread+.62*aa,edge))*(1.-smoothstep(.16,.55,aa));
}

void fragment() {
	vec3 n = abs(orient);
	bool top = n.y>max(n.x,n.z);
	bool flank = n.x>n.z;
	vec2 plane = top ? pos.xz : flank ? pos.zy : pos.xy;
	float far_fade = 1.-smoothstep(43.,184.,length(VERTEX));
	float broad = noise2(plane*vec2(.008,.014));
	float fine = noise2(plane*.148);
	float grit = noise2(vec2(plane.x*.91+plane.y*.37,plane.y*.91-plane.x*.37));
	float stain = noise2(plane*vec2(.19,.018)+.016*broad);
	float factor = .93+.45*broad+.25*fine;
	float hard = .91;
	float metal = .0;
	vec2 relief = vec2(0.);
	vec3 glow = vec3(.0);
	vec3 base = COLOR.rgb;
	float night = 1.-smoothstep(.12,.75,fd_sun.w);
	int group = int(round(UV.x*8.));
	if (group==1) {
		// 木板模的撞土层、留痕和表皮是三个独立尺度。大雨在压顶下和墙脚留下深色水线。
		float tier = home.y*scale_y;
		float level = tier*3.25+.19*broad+.058*fine+.047*grit;
		float row = floor(level);
		float ram = noise2(vec2(plane.x*.026,row*.166));
		float lifts = course(level,.022);
		float mottling = noise2(plane*vec2(.026,.318)+.008*fine);
		float run = smoothstep(.15,.37,stain+.12*fine+.14*grit);
		float foot = 1.-smoothstep(.52,3.68,tier+.53*stain+1.40*broad+.51*fine);
		float cap = 1.-smoothstep(.12,2.68,abs(home.y-10.40)+.57*stain+.4*fine);
		float worn = smoothstep(.19,.66,.39+.87*broad+.49*fine+.28*grit+.36*run+.23*foot);
		// 错位的版筑接缝只在裸露夯土处显现，压顶和水平面不画竖向雨痕。
		float board = floor((level+.32)/3.);
		float tendons = course(plane.x*.39+floor(board)*.379+.014*fine,.006);
		base *= mix(vec3(.88,.94,1.12),vec3(.61,.63,.65),worn);
		factor = .94+.54*broad+.35*fine+.35*mottling+.39*grit;
		if (!top) {
			factor += far_fade*(.32*ram-.18*lifts-.109*tendons)*(.36+.85*worn);
			factor *= 1.-.27*foot-.19*cap-run*(.07+.3*cap+.09*foot);
			base = mix(base,vec3(.118,.098,.049),.31*foot*smoothstep(.04,.31,stain+.23*fine));
		}
		relief = vec2(.31*grit+.15*stain-.055*tendons,.17*fine+.22*mottling-.16*grit-.101*lifts);
	} else if (group==2) {
		vec2 grid = plane*(top ? vec2(1.1,1.78) : vec2(1.24,3.01));
		grid.y += .019*grit+.024*fine;
		grid.x += .46*mod(floor(grid.y),2.)+.023*grit+.018*fine;
		vec2 joint = vec2(course(grid.x,.015),course(grid.y,.038));
		float mortar = max(joint.x,joint.y);
		float block = noise2(floor(grid)*.135);
		float foot = 1.-smoothstep(.0,1.47,home.y+.37*fine+.41*broad);
		factor = (.9+.37*fine+.41*broad+.42*grit+far_fade*(block*.62-.32*mortar))*(1.-.37*foot);
		base = mix(base,vec3(.133,.134,.122),.23);
		relief = vec2(.26*grit+.18*fine,-.21*grit+.19*stain)+sign(fract(grid)-.5)*joint*(1.-joint)*1.3;
	} else if (group==3 || group==4) {
		bool vertical = home.y<7.45 || abs(home.z)<4.5;
		vec2 uv = vertical ? plane : plane.yx;
		float knots = noise2(uv*vec2(.08,.04));
		float grain_m = noise2(uv*vec2(1.51,.052)+vec2(.096*knots,.0));
		float fibers = noise2(uv*vec2(3.21,.092)+vec2(.17*knots+.016*grain_m,.0));
		float board = course(uv.x*2.82+.017*knots,.012);
		factor = .89+.36*broad+.21*fine+(grain_m*.66+fibers*.47-.29*board)*(group==3?1.:.35);
		factor *= .53+.47*smoothstep(.0,1.15,home.y);
		hard = group==4 ? .61 : .78;
		relief = vec2(.17*grain_m+.18*fibers,.10*grit);
		if (!vertical) { relief = relief.yx; }
		// 门楼托臂下悬的四对红纱灯。阙的旌旗、漆栏、灯框也用红漆，不可一同发亮。
		if (group==4 && home.y>8.55 && home.y<9.95 && abs(home.z)>6.29 && base.r>.27 && base.r<.32 && base.g<.043) {
			float wick = .85+.05*sin(TIME*3.8+home.x);
			glow = vec3(1.21,.255,.032)*night*wick*(1.-.24*course(home.y*6.4,.029));
		}
	} else if (group==5) {
		vec2 local = abs(orient.x)>abs(orient.z) ? home.zx : home.xz;
		float roll = local.x*3.57;
		float rows = abs(local.y)*3.68;
		float visible = (1.-smoothstep(.13,.58,fwidth(roll)))*far_fade;
		float raised = .5+.5*cos(roll*6.28318);
		float seam = course(rows,.048);
		float fired = noise2(vec2(floor(roll+.5),floor(rows))*.17);
		factor = .89+.35*broad+.25*fine+visible*(.22*raised-.23*seam+.36*fired);
		hard = .77-.09*raised*visible;
		relief = vec2(.38*sin(roll*6.28318),.13*seam)*visible;
		if (flank) { relief = relief.yx; }
	} else if (base.r<.025 && home.y>11.) {
		float bars = max(course(plane.x*5.6,.065),course(plane.y*3.8,.064));
		glow = vec3(.79,.262,.058)*night*(.57+.45*broad+.24*fine)*(1.-bars);
	} else {
		hard = .49;
		metal = .48;
		base *= vec3(.91,.93,.85);
	}
	vec3 bump = top ? vec3(relief.x,0.,relief.y) : (flank ? vec3(0.,relief.y,relief.x) : vec3(relief,0.));
	NORMAL = normalize(NORMAL+mat3(VIEW_MATRIX)*bump*far_fade);
	ALBEDO = base*max(.26,factor);
	EMISSION = glow;
	ROUGHNESS = hard;
	METALLIC = metal;
	SPECULAR = .26;
}
