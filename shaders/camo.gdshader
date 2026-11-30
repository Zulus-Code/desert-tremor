shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler3D u_noise_3d : filter_linear, repeat_enable;
uniform vec3 u_color_a : source_color = vec3(0.784, 0.682, 0.502);
uniform vec3 u_color_b : source_color = vec3(0.639, 0.502, 0.306);
uniform vec3 u_color_c : source_color = vec3(0.875, 0.816, 0.682);
uniform vec3 u_color_d : source_color = vec3(0.424, 0.325, 0.220);
uniform vec3 u_dust_color : source_color = vec3(0.824, 0.725, 0.541);
uniform float u_scale = 2.9;
uniform float u_camo_strength = 1.0;
uniform float u_dust_strength = 0.36;
uniform float u_dust_height = 0.78;
uniform float u_sharpness = 0.075;
uniform float u_seed_offset = 2.1;
uniform float u_metallic = 0.08;
uniform float u_roughness = 0.68;

varying vec3 v_camo_pos;

void vertex() {
	v_camo_pos = CUSTOM0.xyz;
}

void fragment() {
	vec3 p = v_camo_pos * (u_scale * 0.21) + vec3(u_seed_offset * 0.13, u_seed_offset * 0.07, -u_seed_offset * 0.11);

	vec4 warp_sample = texture(u_noise_3d, p * 0.8 + vec3(0.17, 0.43, 0.29));
	vec3 q = p + (warp_sample.agb - 0.5) * 0.34;
	vec4 n = texture(u_noise_3d, q);

	float edge_lo = 0.5 - u_sharpness;
	float edge_hi = 0.5 + u_sharpness;

	vec3 camo_col = u_color_a;
	camo_col = mix(camo_col, u_color_b, smoothstep(edge_lo + 0.02, edge_hi + 0.02, n.r));
	camo_col = mix(camo_col, u_color_c, smoothstep(edge_lo + 0.14, edge_hi + 0.14, n.g));
	camo_col = mix(camo_col, u_color_d, smoothstep(edge_lo + 0.19, edge_hi + 0.19, n.b));

	float grain = (warp_sample.a - 0.5) * 0.055;
	camo_col = clamp(camo_col + grain, 0.0, 1.0);

	vec3 base_painted = mix(clamp(u_color_a + grain * 0.5, 0.0, 1.0), camo_col, u_camo_strength);

	// Ground dust / mud splash on lower vehicle surfaces
	float height_factor = 1.0 - smoothstep(0.15, u_dust_height, v_camo_pos.y);
	float dust_patch = smoothstep(0.32, 0.78, warp_sample.r);
	float dust_mask = clamp(height_factor * dust_patch * u_dust_strength, 0.0, 0.75);

	ALBEDO = mix(base_painted, u_dust_color, dust_mask);
	METALLIC = u_metallic;
	ROUGHNESS = u_roughness;
}
