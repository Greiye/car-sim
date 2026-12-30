shader_type spatial;
// Drawn over a part: rust as it wears, a condition colour in X-ray, and a highlight.
render_mode blend_mix, cull_back, depth_draw_never;

uniform float wear : hint_range(0.0, 1.0) = 0.0;
uniform vec3 glow : source_color = vec3(0.2, 1.0, 0.5);
uniform float glow_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec3 mark : source_color = vec3(1.0, 0.8, 0.2);
uniform float mark_amount : hint_range(0.0, 1.0) = 0.0;

varying vec3 spot;

float hash(vec3 p) {
	p = fract(p * 0.3183 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x),
			mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x),
			mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	spot = VERTEX;
}

void fragment() {
	float grain = noise(spot * 34.0) * 0.6 + noise(spot * 95.0) * 0.4;
	float rust = smoothstep(1.0 - wear, 1.15 - wear, grain * 0.75 + 0.2) * 0.9 * step(0.01, wear);
	vec3 rusty = mix(vec3(0.20, 0.075, 0.03), vec3(0.42, 0.17, 0.06), noise(spot * 150.0));
	float edge = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.2);
	float shine = glow_amount * (0.10 + 0.75 * edge);
	float lit = mark_amount * (0.22 + 0.6 * edge);
	ALBEDO = rusty;
	ROUGHNESS = 0.95;
	EMISSION = (glow * shine + mark * lit) * 1.4;
	ALPHA = clamp(max(rust, max(shine, lit)), 0.0, 1.0);
	ALBEDO = mix(vec3(0.0), rusty, rust / max(ALPHA, 0.001));
}
