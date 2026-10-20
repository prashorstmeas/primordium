// Cloud layer just above the planet surface, drifting slowly (M12 opening).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
#include "res://ui/cosmos/noise.gdshaderinc"

uniform float seed = 0.0;
uniform float cover = 0.55;

varying vec3 p;

void vertex() {
	p = VERTEX;
}

void fragment() {
	vec3 d = normalize(p);
	float c = fbm(d * 3.2 + vec3(seed + TIME * 0.012, seed * 0.5, TIME * 0.006), 5);
	ALBEDO = vec3(0.92, 0.93, 0.95);
	ALPHA = smoothstep(cover, cover + 0.2, c) * 0.85;
	ROUGHNESS = 1.0;
}
