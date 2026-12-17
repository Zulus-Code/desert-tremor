shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear, repeat_disable;
uniform vec4 tint_color : source_color = vec4(0.035, 0.05, 0.075, 0.46);
uniform vec4 border_color : source_color = vec4(1.0, 1.0, 1.0, 0.13);
uniform vec4 accent_color : source_color = vec4(0.98, 0.75, 0.32, 0.90);
uniform float blur_radius : hint_range(0.0, 24.0) = 10.0;
uniform float corner_radius : hint_range(0.0, 24.0) = 7.0;
uniform float accent_width : hint_range(0.0, 8.0) = 2.5;
uniform vec2 box_size = vec2(336.0, 88.0);

float sd_rounded_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + vec2(r);
	return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

void fragment() {
	vec2 safe_size = max(box_size, vec2(4.0));
	vec2 px = UV * safe_size;
	vec2 half_b = safe_size * 0.5;
	float d = sd_rounded_box(px - half_b, half_b, corner_radius);
	if (d > 0.5) {
		discard;
	}

	vec2 step_uv = SCREEN_PIXEL_SIZE * blur_radius;
	vec2 uv_min = SCREEN_PIXEL_SIZE;
	vec2 uv_max = vec2(1.0) - SCREEN_PIXEL_SIZE;
	vec3 blur = texture(screen_texture, clamp(SCREEN_UV, uv_min, uv_max)).rgb * 0.16;
	for (int i = 0; i < 8; i++) {
		float a1 = float(i) * 0.78539816;
		float a2 = a1 + 0.39269908;
		vec2 u1 = clamp(SCREEN_UV + vec2(cos(a1), sin(a1)) * step_uv, uv_min, uv_max);
		vec2 u2 = clamp(SCREEN_UV + vec2(cos(a2), sin(a2)) * step_uv * 0.52, uv_min, uv_max);
		blur += texture(screen_texture, u1).rgb * 0.055;
		blur += texture(screen_texture, u2).rgb * 0.050;
	}

	vec3 col = mix(blur, tint_color.rgb, tint_color.a);
	float alpha = 1.0 - smoothstep(-0.8, 0.5, d);

	if (px.x <= accent_width) {
		col = mix(col, accent_color.rgb, accent_color.a);
	} else if (d > -1.0 && border_color.a > 0.01) {
		col = mix(col, border_color.rgb, border_color.a);
	}

	COLOR = vec4(col, alpha);
}
