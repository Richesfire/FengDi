shader_type canvas_item;
render_mode unshaded;
// 旧绢上的墨线与分染。世界纹理给出山势，细看时使用实景高程，城、河的投影不加扰动。
uniform sampler2D dem_tex : filter_linear, repeat_disable;
uniform sampler2D hill_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D noise_tex : filter_linear, repeat_enable;
uniform sampler2D detail_tex : filter_linear, repeat_disable;
uniform vec2 dem_size;
uniform float lat_limit=85.;
uniform float zoom=16.;
uniform float political=0.;
uniform float dbg2=0.;
uniform vec2 detail_org;
uniform vec2 detail_span=vec2(1.);
uniform float detail_on=0.;
float grain(vec2 p){
	vec3 q=fract(p.xyx*.1031);
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float dye(vec2 p){
	return texture(noise_tex,p).r;
}
float height_at(vec2 uv){
	return texture(dem_tex,uv).r*20000.-11000.;
}
void fragment(){
	vec2 uv=vec2(UV.x,.5+(UV.y-.5)*lat_limit/90.);
	vec2 unit=1./dem_size;
	vec2 page=uv*vec2(2.,1.);
	float h=height_at(uv);
	float east=(height_at(uv+vec2(unit.x,0.))-height_at(uv-vec2(unit.x,0.)));
	float south=(height_at(uv+vec2(0.,unit.y))-height_at(uv-vec2(0.,unit.y)));
	float sh=texture(hill_tex,uv).r;
	float shadow=clamp(.54-sh,-.42,.58)+clamp((east*.55+south*.75)*.00052,-.27,.4);
	float slope=length(vec2(east,south))*.001;
	vec2 duv=(uv-detail_org)/detail_span;
	vec2 bounds=min(duv,1.-duv);
	float inside=detail_on*smoothstep(.0,.055,min(bounds.x,bounds.y));
	if(inside>.001){
		vec2 tx=1./vec2(textureSize(detail_tex,0));
		float a=texture(detail_tex,duv).r;
		vec2 x=vec2(tx.x,0.),y=vec2(0.,tx.y);
		float b=texture(detail_tex,duv+x).r-texture(detail_tex,duv-x).r;
		float d=texture(detail_tex,duv+y).r-texture(detail_tex,duv-y).r;
		vec2 km=max(tx*detail_span*vec2(40075.*cos((uv.y-.5)*3.14159),20004.),vec2(.02));
		vec2 g=.5*vec2(b,d)/km;
		shadow=mix(shadow,clamp(dot(g,vec2(.52,.76))*.003,-.38,.56),inside);
		slope=mix(slope,length(g)*.0034,inside);
		h=mix(h,a,inside);
	}
	float fine=dye(page*561.+.13);
	float wash=dye(page*53.2)*.52+dye(page*147.+.55)*.29+fine*.19;
	float ink=clamp(.38*smoothstep(.07,1.3,slope)+.22*smoothstep(355.,3950.,h)+shadow*.9,0.,.85);
	ink=clamp(ink*(.80+.44*fine)+.16*(wash-.5),0.,1.);
	float feather=mix(ink,floor(ink*7.)/7.,.22);
	// 贴着真实山脊的断笔。只在高倍近看时出现，不切成等距色带。
	float brush = h*.0075 + (fine-.5)*.13;
	float lip = abs(fract(brush+.5)-.5)/max(.012,fwidth(brush));
	float strokes = (1.-smoothstep(.12,1.17,lip))*smoothstep(.12,.53,slope);
	feather=clamp(feather+inside*strokes*smoothstep(.31,.73,fine)*.30,0.,1.);
	vec3 silk=mix(vec3(.762,.662,.475), vec3(.93,.848,.667),wash);
	vec3 hills=mix(vec3(.438,.398,.295),vec3(.238,.284,.256),smoothstep(.13,.8,slope));
	vec3 c=mix(silk,hills,feather*(.84-political*.21));
	float coast=max(fwidth(h),1.55);
	float sea=1.-smoothstep(-coast,coast,h);
	vec3 lake=mix(vec3(.562,.597,.508),vec3(.366,.472,.442),smoothstep(.0,3470.,-h));
	float ripples=dye(page*vec2(130.,1600.))-.5;
	c=mix(c,lake+vec3(.082*(wash-.5)+.028*ripples),sea);
	c*=1.-.24*(1.-smoothstep(.0,1.1,abs(h)/coast));
	// 细纤维和绢纹用像素尺度贴合画幅，避免近看出现大色块。
	vec2 px=floor(FRAGCOORD.xy);
	float threads=(grain(px)-.5)*.052+(grain(floor(px*vec2(.16,.75)))-.5)*.018;
	float mist=(dye(page*1512.)-.5)*smoothstep(25.,125.,zoom);
	c+=vec3(threads+mist*(.031+ink*.12));
	vec2 frame=SCREEN_UV*(1.-SCREEN_UV);
	c*=.88+.12*pow(clamp(16.*frame.x*frame.y,0.,1.),.39);
	if(dbg2>.5)c=dbg2>1.5?vec3(duv,0.):vec3(inside,0.,0.);
	COLOR=vec4(c,COLOR.a);
}
