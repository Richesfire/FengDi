shader_type spatial;
render_mode cull_disabled;
uniform vec3 silk : source_color = vec3(.165,.15,.135);
uniform vec3 hem : source_color = vec3(.59,.145,.081);
uniform vec3 thread : source_color = vec3(.768,.557,.29);
uniform float strength=1.;
varying float fold;

void vertex(){
	float x=UV.x;
	float phase=TIME*2.0+MODEL_MATRIX[3].x*.6;
	float f=sin(x*7.0-phase+UV.y*1.6)+sin(x*14.0-phase*1.19-UV.y*1.4)*.38;
	VERTEX.z+=x*f*.31*strength;
	VERTEX.y+=x*(.065*sin(x*9.0-phase*1.04)-.17)*(1.+.20*UV.y);
	VERTEX.x-=x*x*(.17+.13*sin(phase));
	NORMAL=normalize(vec3(-x*(cos(x*7.0-phase+UV.y*1.6)*.9+cos(x*14.0-phase*1.19-UV.y*1.4)*.56),.13,1.));
	fold=f;
}
float line(vec2 p,vec2 a,vec2 b){
	vec2 v=p-a,d=b-a;
	return length(v-d*clamp(dot(v,d)/dot(d,d),0.,1.));
}
void fragment(){
	vec2 p=(UV-.5)*vec2(1.13,1.);
	float border=min(min(UV.x,1.-UV.x),min(UV.y,1.-UV.y));
	float weave=sin(UV.x*739.)*sin(UV.y*582.);
	float cut=fract(sin(dot(floor(UV*vec2(160.,170.)),vec2(72.61,27.381)))*465.1);
	if(UV.x>.983+.009*sin(UV.y*335.)+.008*cut)discard;
	vec3 dye=mix(hem,silk,smoothstep(.040,.045,border));
	if(abs(border-.062)<.005||abs(border-.079)<.0025)dye=thread;
	// 篆意秦字，随旗面逐顶点起伏。
	float d=line(p,vec2(-.16,-.233),vec2(.16,-.233));
	d=min(d,line(p,vec2(-.138,-.157),vec2(.138,-.157)));
	d=min(d,line(p,vec2(-.218,-.082),vec2(.218,-.082)));
	d=min(d,line(p,vec2(.014,-.31),vec2(-.042,-.082)));
	d=min(d,line(p,vec2(-.036,-.091),vec2(-.253,.081)));
	d=min(d,line(p,vec2(.053,-.086),vec2(.245,.061)));
	d=min(d,line(p,vec2(-.117,.046),vec2(.122,-.004)));
	d=min(d,line(p,vec2(-.18,.125),vec2(.18,.125)));
	d=min(d,line(p,vec2(0.,.025),vec2(0.,.315)));
	d=min(d,line(vec2(abs(p.x),p.y),vec2(.006,.115),vec2(.204,.277)));
	dye=mix(dye,thread,1.-smoothstep(.011,.019,d));
	ALBEDO=dye*(.81+.08*weave+.14*fold+.048*cut);
	ROUGHNESS=.82;
	BACKLIGHT=dye*.40;
}
