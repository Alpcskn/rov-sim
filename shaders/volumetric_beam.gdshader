shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

uniform vec4 beam_color : source_color = vec4(0.88, 0.96, 0.90, 1.0);
uniform float opacity : hint_range(0.0, 1.0) = 0.16;
uniform float scroll_speed : hint_range(0.0, 4.0) = 0.45;

void fragment() {
	// UV.y = 0 at source, 1 at far tip
	float near_fade = smoothstep(0.0, 0.28, UV.y);
	float far_fade = pow(clamp(1.0 - UV.y, 0.0, 1.0), 1.95);
	// Soft Fresnel edge falloff so cone edges never look sharp
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge_fade = pow(clamp(ndv, 0.0, 1.0), 2.1);

	// Subtle suspended particulate shimmer flowing through beam
	float shimmer = 0.84 + 0.16 * sin(UV.x * 18.84 + TIME * scroll_speed) * cos(UV.y * 12.0 - TIME * scroll_speed * 1.4);
	float alpha = near_fade * far_fade * edge_fade * opacity * shimmer;

	ALBEDO = beam_color.rgb * (1.25 - UV.y * 0.45);
	ALPHA = clamp(alpha, 0.0, 0.85);
}
