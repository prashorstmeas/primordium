// Soft additive billboard points for the cosmic web, galaxy and star fields (M12 opening).
// One quad per MultiMesh instance; instance colour in COLOR, size in the instance scale.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform float brightness = 1.0;
uniform float near_fade = 0.0;  // points closer to the camera than this fade out (no blurry blobs)

varying vec4 tint;

void vertex() {
	tint = COLOR;
	float s = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * s, INV_VIEW_MATRIX[1] * s, INV_VIEW_MATRIX[2] * s,
			MODEL_MATRIX[3]);
	float dist = length((MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz);
	float keep = smoothstep(near_fade * 0.5, near_fade, dist);
	tint.a *= keep;
	if (keep <= 0.0) {
		VERTEX = vec3(0.0);  // collapse the quad: nothing to shade
	}
}

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float a = clamp(1.0 - d, 0.0, 1.0);
	a = a * a;
	ALBEDO = tint.rgb * a * tint.a * brightness;
}
