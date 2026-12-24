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
// 三道宽窄不同的斜笔，留出中心和图记的读图区。笔尾按纤维方向断开。
float stroke(vec2 p, vec2 center, vec2 radius, float slant) {
	vec2 d = p-center;
	d.y += slant*d.x;
	d /= radius;
	return length(d);
}
float ink_mask(vec2 p) {
	vec2 grain = vec2(p.x,p.y+.265*p.x+.00085*p.x*p.x);
	float soak = wash(p*.074+vec2(2.,5.));
	float split = wash(grain*vec2(.031,.46)+vec2(2.,.14*soak));
	float rag = wash(grain*vec2(.15,.23)+vec2(3.,6.));
	float tooth = seed(floor(p));
	float brush = (soak-.5)*.15 + (rag-.5)*.13 + (split-.5)*.24 + (tooth-.5)*.065;
	float wide = stroke(p,vec2(2.,0.),vec2(124.,64.),.14);
	float crown = stroke(p,vec2(-5.,-29.),vec2(112.,42.),.27);
	float tail = stroke(p,vec2(6.,31.),vec2(113.,39.),.32);
	float body = min(wide,min(crown,tail));
	float edge = body+brush;
	float wet = (1.-smoothstep(.49,1.15,edge))*.69+(1.-smoothstep(.76,1.,edge))*.31;
	float streak = min(stroke(p,vec2(-23.,-47.),vec2(108.,21.),.30),
	                   stroke(p,vec2(8.,52.),vec2(115.,16.),.29));
	float dry = (1.-smoothstep(.42,1.15,streak+brush))*smoothstep(.36,.78,split)*.55;
	float drops = smoothstep(.76,.97,rag+.115*tooth)*smoothstep(.94,1.09,body)*.39;
	vec2 border = smoothstep(vec2(115.,75.),vec2(139.,95.),abs(p));
	return max(max(wet,dry),drops)*(1.-max(border.x,border.y));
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
		base = mix(base,vec3(.055,.115,.108),.38);
		base = mix(base,vec3(.94,.80,.51),line*.19);
	}
	float edge=ink_mask(q)*(1.-smoothstep(201.,215.,length(x)));
	float dust=fract(52.982*fract(dot(floor(q*1.3),vec2(.06711056,.00583715))));
	float far_side=1.-smoothstep(-.90,.0,q.y/shape.w);
	base=mix(base,vec3(.84,.77,.61),far_side*.26)+.042*(dust-.5);
	COLOR=vec4(base,edge*(.99-.14*far_side));
}
