shader_type spatial;
render_mode diffuse_burley, specular_disabled;
uniform sampler2DArray stone_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2DArray stone_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
varying vec3 world_p;
varying vec3 face;
varying vec3 stone_tint;
varying float root;
void vertex() {
	world_p = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
	// 实例沿岩层拉伸。用逆转置的等价形式补偿三个方向不同的缩放。
	mat3 b = mat3(MODEL_MATRIX);
	vec3 scale2 = vec3(dot(b[0],b[0]),dot(b[1],b[1]),dot(b[2],b[2]));
	face = normalize(b*(NORMAL/max(scale2,vec3(0.001))));
	stone_tint = INSTANCE_CUSTOM.rgb;
	root = VERTEX.y;
}
void fragment() {
	vec3 p = world_p;
	float coarse = texture(noise_tex,(p.xz+vec2(0.71,-0.38)*p.y)*0.031).r;
	float grain = texture(noise_tex,(p.xy+p.z*0.64)*0.46).r;
	p.y += 0.10*sin(p.x*0.83+p.z*0.56)+coarse*0.36;
	vec3 n = normalize(face);
	vec3 w = pow(abs(n),vec3(4.0));
	w /= max(dot(w,vec3(1.0)),0.001);
	vec3 x = vec3(p.zy*0.21,6.0);
	vec3 y = vec3(p.xz*0.19,5.0);
	vec3 z = vec3(p.xy*0.21,6.0);
	vec3 a = texture(stone_tex,x).rgb*w.x + texture(stone_tex,y).rgb*w.y + texture(stone_tex,z).rgb*w.z;
	vec2 nx = texture(stone_normal,x).xy*2.0-1.0;
	vec2 ny = texture(stone_normal,y).xy*2.0-1.0;
	vec2 nz = texture(stone_normal,z).xy*2.0-1.0;
	vec3 relief = vec3(0.0,nx.y,nx.x)*w.x+vec3(ny.x,0.0,ny.y)*w.y+vec3(nz,0.0)*w.z;
	float bed = fract(p.y*0.91+0.073*p.x-0.105*p.z+grain*0.055);
	float joint = (1.0-smoothstep(0.015,0.093,min(bed,1.0-bed)))*smoothstep(0.23,0.61,coarse);
	vec3 rock = mix(vec3(0.149,0.130,0.112),vec3(0.31,0.282,0.249),coarse);
	rock = mix(rock,a*1.32,0.53)*(0.85+0.31*grain)*(1.0-0.26*joint);
	float earth = (1.0-smoothstep(0.12,0.58,root+0.18*(grain-0.5)))*smoothstep(-0.12,0.65,n.y);
	ALBEDO = mix(rock,vec3(0.131,0.112,0.068)*(0.72+grain*0.55),earth*0.53)*stone_tint;
	NORMAL = normalize(mat3(VIEW_MATRIX)*(n+0.40*relief+vec3(0.0,0.12,0.0)));
	ROUGHNESS = 0.93;
}
