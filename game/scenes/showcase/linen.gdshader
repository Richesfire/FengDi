shader_type spatial;
render_mode cull_disabled;
uniform vec3 linen:source_color = vec3(.895,.818,.665);
uniform vec3 edge:source_color = vec3(.423,.11,.052);
uniform float taper=0.;
void vertex(){
	float middle=sin(UV.y*3.14159);
	float gust=TIME*1.26+MODEL_MATRIX[3].x;
	VERTEX.x*=mix(1.,.06+.94*UV.y,taper);
	VERTEX.z+=middle*(.57+.13*sin(gust+UV.x*4.))+.046*sin(21.*UV.x-gust)*UV.y;
	NORMAL=normalize(vec3(.083*cos(21.*UV.x-gust),.42*cos(3.14159*UV.y),1.));
}
void fragment(){
	float b=min(min(UV.x,1.-UV.x),min(UV.y,1.-UV.y));
	float cord=smoothstep(.021,.044,abs(fract(6.*UV.x)-.5));
	vec3 dye=mix(edge,linen,smoothstep(.026,.035,b));
	ALBEDO=dye*(.80+.16*cord+.038*sin(UV.x*115.));
	ROUGHNESS=.86;
	BACKLIGHT=dye*.54;
}
