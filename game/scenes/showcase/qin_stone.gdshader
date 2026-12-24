shader_type spatial;
uniform sampler2D strata: source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D grain: hint_normal, filter_linear_mipmap, repeat_disable;
uniform vec2 cell=vec2(1.,1.);
uniform float size_m = 2.1;
uniform vec3 tint: source_color = vec3(.81,.78,.72);
void vertex(){
	vec3 pt=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	vec3 n=abs(MODEL_NORMAL_MATRIX*NORMAL);
	UV = (n.x>.5?pt.zy:n.y>.5?pt.xz:pt.xy)/size_m;
}
void fragment(){
	// 彩色图集是六列，法线图集四列。以同一材质编号分别查找。
	float id=cell.x+cell.y*4.;
	vec2 square=vec2(mod(id,6.),floor(id/6.));
	vec2 tile=.012+.976*fract(UV);
	vec2 uv=(square+tile)/6.;
	vec2 dx=dFdx(UV)*.244, dy=dFdy(UV)*.244;
	vec3 rock=textureGrad(strata,uv,dx*.6667,dy*.6667).rgb;
	float detail=textureGrad(strata,(square+.012+fract(UV*.19)*.976)/6.,dx*.1267,dy*.1267).r;
	ALBEDO=(rock*.58+.087)*tint*(.89+detail*.75);
	NORMAL_MAP=textureGrad(grain,(cell+tile)*.25,dx,dy).rgb;
	NORMAL_MAP_DEPTH=.36;
	ROUGHNESS=.87;
}
