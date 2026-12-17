shader_type canvas_item;

uniform float dust_opacity : hint_range(0.0, 1.0) = 0.24;
uniform float shimmer_opacity : hint_range(0.0, 1.0) = 0.14;
uniform vec4 dust_color : source_color = vec4(1.0, 0.78, 0.42, 1.0);
uniform vec4 haze_color : source_color = vec4(0.96, 0.62, 0.28, 1.0);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float dust_layer(vec2 uv, float scale, vec2 speed, float seed_shift) {
	vec2 p = uv * scale + speed * TIME + vec2(seed_shift, seed_shift * 0.73);
	vec2 cell = floor(p);
	vec2 local = fract(p) - 0.5;
	float rnd = hash21(cell);
	if (rnd < 0.72) {
		return 0.0;
	}
	vec2 jitter = (vec2(hash21(cell + 13.1), hash21(cell + 29.7)) - 0.5) * 0.62;
	float dist = length(local - jitter);
	float r = mix(0.03, 0.09, fract(rnd * 17.3));
	float pulse = 0.55 + 0.45 * sin(TIME * (1.2 + rnd * 2.1) + rnd * 6.283);
	return smoothstep(r, 0.0, dist) * pulse;
}

void fragment() {
	vec2 uv = UV;
	// Subtle diagonal wind-driven sand haze focused around lower/right desert air.
	vec2 haze_uv = vec2(uv.x * 2.6 - TIME * 0.035, uv.y * 1.9 + TIME * 0.012);
	float n1 = value_noise(haze_uv);
	float n2 = value_noise(haze_uv * 2.1 + vec2(4.2, -TIME * 0.02));
	float haze = smoothstep(0.38, 0.88, n1 * 0.65 + n2 * 0.35);
	float desert_mask = smoothstep(0.18, 0.85, uv.y) * smoothstep(0.05, 0.62, uv.x);
	float haze_alpha = haze * desert_mask * shimmer_opacity;

	// Warm sunlit dust motes & ember sparks drifting across the dune battle.
	float m_near = dust_layer(vec2(uv.x * 1.78, uv.y), 11.0, vec2(-0.22, 0.06), 1.7);
	float m_far = dust_layer(vec2(uv.x * 1.78, uv.y), 20.0, vec2(-0.34, 0.09), 9.4);
	float sparks = (m_near * 0.85 + m_far * 0.55) * smoothstep(0.12, 0.55, uv.x) * dust_opacity;

	vec3 out_col = mix(haze_color.rgb, dust_color.rgb, clamp(sparks * 2.2, 0.0, 1.0));
	float out_alpha = clamp(haze_alpha + sparks, 0.0, 0.42);
	COLOR = vec4(out_col, out_alpha);
}
