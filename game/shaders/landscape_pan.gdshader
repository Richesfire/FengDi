shader_type canvas_item;
render_mode unshaded;
uniform float slide = 0.0;

// 延展画幅最左侧的暗部，让三张画保持原构图和不同景深，超宽屏也不露底。
void fragment() {
	vec2 uv = vec2(abs(UV.x - slide), UV.y);
	COLOR = texture(TEXTURE, uv);
}
