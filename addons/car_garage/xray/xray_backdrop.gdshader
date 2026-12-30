shader_type spatial;
// Darkens everything behind the car while the garage shows an X-ray, so the glow stands out.
render_mode blend_mix, unshaded, cull_front, depth_draw_never, shadows_disabled;

uniform float dark = 0.74;

void fragment() {
	ALBEDO = vec3(0.012, 0.02, 0.035);
	ALPHA = dark;
}
