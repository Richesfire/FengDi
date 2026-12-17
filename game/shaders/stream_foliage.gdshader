shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;
uniform sampler2D leaf_tex : source_color, filter_linear_mipmap, repeat_disable;
varying float range_m;
varying float height;
varying vec3 hue;
void vertex(){
	range_m = distance(CAMERA_POSITION_WORLD,MODEL_MATRIX[3].xyz);
	height = VERTEX.y;
	hue = INSTANCE_CUSTOM.rgb;
	// 近格用原树的高模，隐藏同一位置的中模。两者互换不影响其他实例。
	if (INSTANCE_CUSTOM.a < 0.5) { VERTEX = vec3(0.0); }
}
void fragment(){
	vec4 texel = texture(leaf_tex,UV);
	float distant = smoothstep(80.0,980.0,range_m);
	if (texel.a < mix(0.38,0.22,distant)) { discard; }
	vec3 c = texel.rgb;
	float leaf = max(smoothstep(0.003,0.040,c.g-c.r),0.62*smoothstep(1.5,5.5,height));
	float light = smoothstep(0.2,7.0,height);
	vec3 green = mix(vec3(0.074,0.098,0.036),vec3(0.129,0.163,0.061),light);
	vec3 bark = c*1.14+vec3(0.028,0.019,0.012);
	vec3 blade = mix(c*1.23,green,0.69)*(0.81+0.28*light);
	ALBEDO = mix(mix(bark,blade,leaf),green,distant*0.73)*hue;
	vec3 up = mat3(VIEW_MATRIX)*vec3(0.0,1.0,0.0);
	vec3 n = FRONT_FACING ? NORMAL : -NORMAL;
	// 叶卡两面均按冠层受光，避免背光面变成纯黑剪影。
	NORMAL = normalize(mix(n,up,0.35+0.33*leaf+0.15*distant));
	BACKLIGHT = vec3(0.084,0.088,0.039)*leaf;
	ROUGHNESS = 0.94;
}
