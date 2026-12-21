shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// 旧建筑的第一套 UV 同时标识材料种类。细节用实尺投射，相邻的夯土板不会重复拉伸一张纹理。
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform sampler2D original : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 local_point;
varying vec3 local_normal;
varying vec3 world;
varying float tint;
varying vec3 across_view;

void vertex() {
	local_point = VERTEX;
	local_normal = NORMAL;
	world = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	tint = fract(float(INSTANCE_ID) * 0.618034);
	vec3 across = abs(NORMAL.x)>0.7 ? vec3(0.,0.,1.) : vec3(1.,0.,0.);
	across_view = normalize((MODELVIEW_MATRIX * vec4(across,0.)).xyz);
}

float seam(float x, float width) {
	float w = max(0.01,fwidth(x));
	float edge = min(fract(x),1.-fract(x));
	return (1.0-smoothstep(width,width+w,edge))*(1.-smoothstep(.25,.75,w));
}

void fragment() {
	vec3 p = local_point;
	vec3 n = abs(normalize(local_normal));
	vec2 plane = vec2(n.x > 0.70 ? p.z : p.x, p.y);
	vec2 base = vec2(world.x + world.z, world.y + world.z*.13);
	float detail = 1.0-smoothstep(65.0,150.0,length(VERTEX));
	float coarse = texture(grain,base / 14.7).r-.5;
	float fine = texture(grain,base / 2.5).r-.5;
	float grit = texture(grain,base*.92).r-.5;
	vec3 color = texture(original,UV).rgb;
	float slope = 0.;
	float spec = .22;
	float rough = .87;
	ivec2 id = ivec2(floor(UV*4.));
	if (id.y == 0 && id.x == 0) {
		// 版筑墙，错开的夯层、雨痕、脚部泛潮和粗石基座。
		float row = p.y*2.36 + .045*coarse + .021*fine;
		float joint = seam(row,.027);
		float seam_x = seam(plane.x*.53 + mod(floor(row),2.)*.5,.009);
		float streak = texture(grain,vec2(base.x*.84,base.y*.046)).r-.5;
		float age = .88 + .62*coarse + .36*fine + .30*grit + streak*.20;
		float damp = 1.0-smoothstep(.0,.91,p.y+.24*fine+.3*coarse);
		float warm = smoothstep(.18,.8,tint);
		vec3 loam = mix(vec3(.305,.224,.144),vec3(.42,.326,.211),warm);
		color = loam * age * (1.0-.43*damp-(.105*joint+.058*seam_x)*detail);
		float base_h = 1.-smoothstep(.29,.325,p.y+.022*fine);
		float mortar = seam(plane.x*1.6+mod(floor(p.y*6.8),2.)*.41,.022);
		color = mix(color,vec3(.132,.121,.107)*age*(1.0-.36*max(mortar,seam(p.y*6.8,.05))),base_h);
		slope = (.13*grit+.09*streak-.035*seam_x)*detail;
	} else if (id.y == 0 && id.x == 1) {
		// 筒瓦沿屋脊排布，屋面由一行行下压的板瓦覆盖。远处收起细小瓦缝。
		vec2 roof = vec2(p.x,p.z+p.y*.25*sign(p.z));
		float rib = roof.x*3.56;
		float wave = .5+.5*cos(6.2831853*rib);
		float roll = smoothstep(.75,.98,wave);
		float courses = roof.y*3.08 + .011*fine;
		float lip = seam(courses,.044);
		float groove = seam(rib+.18,.021)+seam(rib-.18,.021);
		float visibility = (1.-smoothstep(.21,.76,fwidth(rib)))*detail;
		float line = .14*roll-.21*lip*(1.-roll)-.25*groove-.075*fract(courses);
		vec3 fired = mix(vec3(.073,.078,.079),vec3(.139,.126,.114),tint);
		color = fired*(.90+.41*coarse+.32*fine+.13*grit+line*visibility);
		slope = .52*sin(rib*6.2831853)*smoothstep(.15,.92,wave)*visibility;
		spec = .31;
		rough = .70;
	} else if (id.y == 0 && id.x == 2) {
		float streak = texture(grain,vec2(base.x*2.7,base.y*.088)).r-.5;
		vec3 wood = mix(vec3(.096,.048,.021),vec3(.164,.064,.033),tint);
		color = wood*(.90+.4*coarse+.53*fine+.76*streak+.16*grit);
		color *= .6+.4*smoothstep(.0,.65,p.y);
		slope = (.08*streak+.13*grit)*detail;
		rough = .78;
	} else if (id.y == 1 && id.x == 0) {
		float joint = max(seam(plane.x*1.21+mod(floor(p.y*3.1),2.)*.47,.016),seam(p.y*3.1,.042));
		color = vec3(.155,.148,.128)*(.87+.54*coarse+.39*fine+.36*grit-.26*joint*detail);
		slope = .21*grit*detail;
	} else if (id.y == 1 && id.x == 1) {
		float lattice = max(seam(plane.x*6.3,.043),seam(plane.y*4.75,.043));
		color = mix(vec3(.42,.324,.207)*(.83+.44*fine), vec3(.079,.04,.02),lattice);
	} else {
		color *= .86+.28*coarse+.16*fine;
	}
	NORMAL = normalize(NORMAL + across_view*slope);
	ALBEDO = max(color,vec3(.008));
	SPECULAR = spec;
	ROUGHNESS = rough;
}
