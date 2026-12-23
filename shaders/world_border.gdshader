shader_type spatial;
render_mode blend_mix, cull_disabled, unshaded, depth_draw_never;

uniform vec3 rov_world_pos = vec3(0.0, -2.0, 0.0);
uniform float show_dist : hint_range(2.0, 30.0) = 12.0;
uniform float warn_dist : hint_range(0.5, 8.0) = 2.5;
uniform vec4 safe_color : source_color = vec4(0.18, 0.78, 0.86, 1.0);
uniform vec4 warn_color : source_color = vec4(1.0, 0.68, 0.14, 1.0);
uniform vec4 crit_color : source_color = vec4(1.0, 0.16, 0.18, 1.0);
uniform float stripe_scale : hint_range(0.5, 8.0) = 1.8;
uniform float scroll_speed : hint_range(0.1, 4.0) = 1.2;

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float dist = distance(v_world_pos, rov_world_pos);
	if (dist >= show_dist) {
		discard;
	}

	// Proximity fade: invisible at >= 12 m, ramps smoothly as ROV approaches
	float prox = 1.0 - smoothstep(0.0, show_dist, dist);
	float local_fade = smoothstep(0.0, 1.0, prox);

	// Diagonal scrolling Minecraft-style tactical chevrons / stripes
	vec2 p = vec2(v_world_pos.x + v_world_pos.z, v_world_pos.y);
	float diag = fract((p.x + p.y) * stripe_scale * 0.45 - TIME * scroll_speed * 0.35);
	float stripe = smoothstep(0.46, 0.54, diag) * (1.0 - smoothstep(0.84, 0.92, diag));
	float grid_x = 1.0 - smoothstep(0.0, 0.055, abs(fract((v_world_pos.x + v_world_pos.z) * 0.5) - 0.5) * 2.0);
	float grid_y = 1.0 - smoothstep(0.0, 0.055, abs(fract(v_world_pos.y * 0.5) - 0.5) * 2.0);
	float pattern = clamp(stripe * 0.78 + max(grid_x, grid_y) * 0.36 + 0.10, 0.0, 1.0);

	// Color shift: calm tactical teal -> amber -> crimson pulse under 2.5 m
	vec3 col = safe_color.rgb;
	float pulse = 1.0;
	if (dist < warn_dist) {
		float w_t = 1.0 - clamp(dist / warn_dist, 0.0, 1.0);
		col = mix(warn_color.rgb, crit_color.rgb, smoothstep(0.25, 0.92, w_t));
		pulse = 0.86 + 0.24 * sin(TIME * (5.0 + w_t * 9.0));
	}

	float alpha = clamp(pattern * local_fade * (0.28 + 0.56 * smoothstep(0.0, 1.0, 1.0 - dist / show_dist)) * pulse, 0.0, 0.78);
	ALBEDO = col;
	ALPHA = alpha;
}
