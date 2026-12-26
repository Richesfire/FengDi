shader_type spatial;
render_mode cull_disabled, skip_vertex_transform, diffuse_burley, specular_disabled;

// 同一树形的四个投影各自拥有完整缩小链，采样不会从相邻树种借色。
// 对远景按树干到镜头的方向选层。来自地块的变换仍决定树根、朝向和缩放。
uniform sampler2DArray views : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2DArray relief : filter_linear_mipmap, repeat_disable;
#include "res://shaders/forest_fade.gdshaderinc"
varying flat float coverage;
varying flat float layer;
varying flat vec3 tint;
varying flat float limit;
varying flat vec3 tangent_x;
varying flat vec3 tangent_y;
varying flat vec3 tangent_z;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec3 scale = vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),length(MODEL_MATRIX[2].xyz));
	mat3 frame = mat3(MODEL_MATRIX[0].xyz/scale.x,MODEL_MATRIX[1].xyz/scale.y,MODEL_MATRIX[2].xyz/scale.z);
	vec3 centre = root + MODEL_MATRIX[1].xyz*UV2.y;
	vec3 delta = CAMERA_POSITION_WORLD - centre;
	float metres = max(.01,length(delta));
	vec3 look = delta/metres;
	vec3 view_dir = transpose(frame)*look;
	vec3 axis = frame[1];
	vec3 side = frame[0];
	float level = view_dir.y;
	tint = INSTANCE_CUSTOM.rgb;
	layer = UV2.x;
	limit = mix(.43,.246,smoothstep(275.,2050.,metres));
	float radius = VERTEX.x*scale.x;
	float y = (VERTEX.y-UV2.y)*scale.y;
	float flip = 1.;
	vec3 p = root;
	coverage = INSTANCE_CUSTOM.a>.5 ? 1. : tree_transition(distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz,root),tint);
	if (coverage>0. && metres<2600.+535.*fract(tint.g*13.+tint.r*61.)) {
		if (level>.91) {
			layer += 3.;
			axis = -frame[2];
		} else {
			side = normalize(cross(axis,look));
			if (level>.392) {
				layer += 2.;
				axis = normalize(cross(look,side));
			} else {
				bool flank = abs(view_dir.x)>abs(view_dir.z);
				if (flank) {layer += 1.;}
				if ((flank ? view_dir.x : view_dir.z)<0.) {UV.x=1.-UV.x;flip=-1.;}
			}
		}
		p = centre + side*radius + axis*y;
	}
	// 从树背面看时反转横向法线，避免光照方向随投影翻转。
	tangent_x = mat3(VIEW_MATRIX)*(side*flip);
	tangent_y = mat3(VIEW_MATRIX)*axis;
	tangent_z = mat3(VIEW_MATRIX)*cross(side,axis);
	VERTEX = (VIEW_MATRIX*vec4(p,1.)).xyz;
}

void fragment() {
	vec2 dx=clamp(dFdx(UV),vec2(-.105),vec2(.105));
	vec2 dy=clamp(dFdy(UV),vec2(-.105),vec2(.105));
	vec4 tex=textureGrad(views,vec3(UV,layer),dx,dy);
	if (tex.a<limit || (coverage<1. && tree_threshold(FRAGCOORD.xy)>=coverage)) {discard;}
	ALBEDO = tex.rgb*tint*vec3(.92,1.,1.08);
	vec2 rg = textureGrad(relief,vec3(UV,layer),dx,dy).rg*2.-1.;
	float shell = min(1.,dot(rg,rg));
	vec3 local = vec3(2.*sqrt(1.-shell)*rg,1.-2.*shell);
	NORMAL = normalize(mat3(tangent_x,tangent_y,tangent_z)*local);
	ROUGHNESS = .94;
	BACKLIGHT = ALBEDO*vec3(.43,.55,.27);
}
