shader_type spatial;
// See-through shell: bright where the surface turns away from you, like an X-ray scan.
render_mode blend_add, unshaded, cull_back, depth_draw_never, shadows_disabled;

uniform vec3 tint : source_color = vec3(0.25, 0.65, 1.0);
uniform float edge = 0.55;
uniform float fill = 0.012;
uniform float sharpness = 2.6;
// How strongly it flashes, for parts that are waiting to be fitted.
uniform float pulse = 0.0;
// A bright line that sweeps from nose to tail when the view turns on. 1 is finished.
uniform float sweep = 1.0;
uniform vec3 nose;
uniform vec3 way;
uniform float reach = 5.0;

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float facing = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float glow = fill + pow(1.0 - facing, sharpness) * edge;
	glow *= 1.0 + pulse * (0.5 + 0.5 * sin(TIME * 4.0));
	if (sweep < 1.0) {
		float line = dot(world - nose, way) - sweep * reach;
		glow = glow * step(line, 0.0) + 0.7 * exp(-abs(line) * 22.0) + 0.05 * step(0.0, line);
	}
	ALBEDO = tint * glow;
	ALPHA = 1.0;
}
