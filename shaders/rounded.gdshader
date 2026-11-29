shader_type canvas_item;
// Rounded-corner mask for TextureRects. Works in local (pixel) space, so it is
// independent of stretch mode / texture region.

uniform vec2 rect_size = vec2(100.0, 100.0);
uniform float radius = 8.0;

varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec2 half_size = rect_size * 0.5;
	float r = min(radius, min(half_size.x, half_size.y));
	vec2 q = abs(local_pos - half_size) - (half_size - vec2(r));
	float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
	float aa = max(fwidth(d), 0.0001);
	COLOR.a *= clamp(0.5 - d / aa, 0.0, 1.0);
}
