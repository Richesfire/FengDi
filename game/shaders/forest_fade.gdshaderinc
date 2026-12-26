// CPU 按 125 米小格维护近树，实际交接逐株错开。两种网格共用屏幕覆盖率，
// 相同像素只让一档通过深度测试。颜色和阴影都以主相机距离为准。
global uniform int fd_detail;

float tree_transition(float metres, vec3 hue) {
	float spread = fract(dot(hue,vec3(59.37,19.17,31.78)));
	float start = (fd_detail==0 ? 71. : (fd_detail==1 ? 98. : 110.)) + spread*17.;
	return smoothstep(start,start+17.,metres);
}

float tree_threshold(vec2 pixel) {
	return fract(52.982 * fract(dot(floor(pixel),vec2(.06711056,.00583715))));
}
