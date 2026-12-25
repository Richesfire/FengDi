shader_type spatial;
render_mode cull_disabled;
uniform vec3 deep : source_color=vec3(.065,.32,.42);
uniform vec3 shine : source_color=vec3(.65,.86,.89);
uniform float scale=1.;
varying vec2 pt;
void vertex(){
	pt=(MODEL_MATRIX*vec4(VERTEX,1.)).xz*scale;
}
void fragment(){
	vec2 p=pt;
	float t=TIME*.74;
	float long_wave=sin(.48*p.x+1.2*p.y+t)*.45+sin(.8*p.x-.26*p.y-t*.83)*.4;
	float w=sin(p.y*3.8+long_wave*2.1+t*1.2+sin(p.x*.8))*.39
		+sin(p.x*1.05-p.y*6.2+t*1.82+long_wave*3.6)*.32+sin(p.y*13.+p.x*2.3-t*1.7)*.26;
	float fleck=smoothstep(.54,.91,w)*smoothstep(-.36,.34,long_wave);
	vec3 n=normalize(vec3(.1*long_wave,1.,.19*w));
	NORMAL=mat3(VIEW_MATRIX)*n;
	float edge=1.-max(0.,dot(NORMAL,VIEW));
	ALBEDO=mix(deep,shine,.045+.082*long_wave+.098*w+.19*pow(edge,3.)+.55*fleck);
	EMISSION=shine*fleck*.66;
	ROUGHNESS=.41;
	SPECULAR=.44;
}
