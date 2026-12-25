shader_type canvas_item;
render_mode unshaded;
uniform vec4 shape;
uniform vec2 frame_size;
uniform float grid_step;
uniform vec2 grid_origin;
uniform vec2 scroll;
uniform vec2 heading = vec2(1.,0.);
uniform vec2 tilt;
// 固定在画幅上的渗边、飞白和零星墨点，镜头转向时不重新撒点。
float seed(vec2 p){
	vec3 n=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
	n+=dot(n,n.yzx+33.33);
	return fract((n.x+n.y)*n.z);
}
float wash(vec2 p){
	vec2 a=floor(p), f=fract(p);
	f=f*f*(3.-2.*f);
	return mix(mix(seed(a),seed(a+vec2(1.,0.)),f.x),
		mix(seed(a+vec2(0.,1.)),seed(a+1.),f.x),f.y);
}
// 团墨边缘以纸面为中心，玩家略偏下。
float ink_mask(vec2 p, inout vec3 rgb){
	float grain=wash(p*.115)-.5;
	float fibers=wash(p*vec2(.057,.72))-.5;
	float fleck=seed(floor(p))-.5;
	float rag=grain*.075+fibers*.048+fleck*.022;
	vec2 uv=p/vec2(130.,86.);
	float angle=atan(uv.y,uv.x);
	float r=length(uv);
	float d=r+rag+.018*sin(angle*5.);
	float arc=sin(angle-.38)*.5+.5;
	float border=(1.-smoothstep(.008,.046,abs(r-.92+rag*.42)))*smoothstep(.09,.62,arc+grain*.26);
	rgb=mix(rgb,vec3(.10,.15,.13),border*.81);
	return (1.-smoothstep(.79,1.045,d))*.98+border*.12;
}
void fragment(){
	vec2 q=UV*frame_size-shape.xy;
	vec2 v=q/vec2(1.,tilt.x);
	v/=1.+tilt.y*v.y/shape.z;
	vec2 x=mat2(vec2(heading.x,-heading.y),vec2(heading.y,heading.x))*v;
	vec3 base=texture(TEXTURE,.5+(x+scroll)*TEXTURE_PIXEL_SIZE).rgb;
	if (grid_step > 0.) {
		vec2 grid = (x + scroll + grid_origin) / grid_step;
		vec2 dist = abs(fract(grid + .5) - .5) / max(fwidth(grid),vec2(.001));
		float line = 1. - smoothstep(.12,.85,min(dist.x,dist.y));
		base = mix(base,vec3(.91,.80,.59),.14);
		base = mix(base,vec3(.27,.21,.14),line*.105);
	}
	vec2 paper=UV*frame_size-.5*frame_size;
	float edge=min(1.,ink_mask(paper,base))*(1.-smoothstep(237.,254.,length(x)));
	float fiber=wash(paper*vec2(.055,.56))-.5;
	base+=.033*fiber+.044*(wash(paper*.073)-.5);
	float dust=fract(52.982*fract(dot(floor(q*1.3),vec2(.06711056,.00583715))));
	float far_side=1.-smoothstep(-.90,.0,q.y/shape.w);
	base=mix(base,vec3(.84,.77,.61),far_side*.32)+.042*(dust-.5);
	COLOR=vec4(base,edge*(.99-.14*far_side));
}
