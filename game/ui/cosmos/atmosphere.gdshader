// Thin atmosphere: a bright rim on the lit limb (M12 opening).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back;

uniform vec3 tint : source_color = vec3(0.35, 0.6, 1.0);
uniform float strength = 1.4;

void fragment() {
	float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = tint * pow(rim, 3.0) * strength;
}
