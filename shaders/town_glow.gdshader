shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform float glow_energy = 0.0;

varying vec3 v_col;

void vertex() {
	v_col = COLOR.rgb;
}

void fragment() {
	vec3 c = v_col;
	ALBEDO = c;
	ROUGHNESS = 0.92;
	METALLIC = 0.02;

	// Town palette: warm/cool window glass, lamp lenses and PSS amber/cyan trim glow at dusk/night.
	float warm = smoothstep(0.86, 0.90, c.r)
		* smoothstep(0.60, 0.64, c.g)
		* (1.0 - smoothstep(0.74, 0.79, c.g))
		* (1.0 - smoothstep(0.38, 0.46, c.b));
	float cool = (1.0 - smoothstep(0.28, 0.34, c.r))
		* smoothstep(0.43, 0.46, c.g)
		* (1.0 - smoothstep(0.52, 0.56, c.g))
		* smoothstep(0.56, 0.60, c.b);
	float mask = max(warm, cool);
	EMISSION = c * mask * glow_energy * 2.6;
}
