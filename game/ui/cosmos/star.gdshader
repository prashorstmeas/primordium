// The star: self-lit, granulated surface with limb darkening (M12 opening).
shader_type spatial;
render_mode unshaded;
#include "res://ui/cosmos/noise.gdshaderinc"

uniform vec3 core : source_color = vec3(1.0, 0.86, 0.6);
uniform vec3 edge : source_color = vec3(1.0, 0.45, 0.15);

varying vec3 p;

void vertex() {
	p = VERTEX;
}

void fragment() {
	float mu = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float g = fbm(normalize(p) * 9.0 + vec3(TIME * 0.05), 4);
	vec3 c = mix(edge, core, pow(mu, 0.6)) * (0.8 + 0.45 * g);
	ALBEDO = c * 1.6;
}
