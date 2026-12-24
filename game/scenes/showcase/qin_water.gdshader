shader_type spatial;
uniform sampler2D current:filter_linear_mipmap,repeat_enable;
void fragment(){
	vec2 uv=UV*vec2(4.,18.);
	float a=texture(current,uv+vec2(TIME*.018,0)).r;
	float b=texture(current,uv*2.3-vec2(.03,TIME*.034)).r;
	NORMAL_MAP=vec3(.51+(a-.5)*.20,.52+(b-.5)*.32,.99);
	ALBEDO=mix(vec3(.055,.127,.136),vec3(.17,.223,.225),a*.75+b*.25);
	ROUGHNESS=.23;
	METALLIC=.43;
}
