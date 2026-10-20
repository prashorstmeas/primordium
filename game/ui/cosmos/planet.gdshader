// The young ocean planet, about 4.2 billion years ago: mostly ocean, dark volcanic islands with a
// little glowing lava (M12 opening). Pure procedural fBm on the sphere; seed varies the layout.
shader_type spatial;
#include "res://ui/cosmos/noise.gdshaderinc"

uniform float seed = 0.0;
uniform float sea_level = 0.6;
uniform vec3 deep : source_color = vec3(0.015, 0.06, 0.16);
uniform vec3 shallow : source_color = vec3(0.04, 0.27, 0.36);
uniform vec3 land : source_color = vec3(0.22, 0.19, 0.17);
uniform vec3 lava : source_color = vec3(1.0, 0.32, 0.06);

varying vec3 p;

void vertex() {
	p = VERTEX;
}

void fragment() {
	vec3 d = normalize(p);
	float h = fbm(d * 2.1 + vec3(seed), 6);
	if (h < sea_level) {
		float depth = clamp((sea_level - h) / 0.1, 0.0, 1.0);
		ALBEDO = mix(shallow, deep, depth);
		ROUGHNESS = 0.42;
		SPECULAR = 0.3;
	} else {
		float k = clamp((h - sea_level) / 0.12, 0.0, 1.0);
		ALBEDO = mix(land * 1.3, land * 0.55, k);
		ROUGHNESS = 0.95;
		float v = fbm(d * 18.0 + vec3(seed * 3.0), 3);
		EMISSION = lava * smoothstep(0.7, 0.78, v) * k * 2.0;
	}
}
