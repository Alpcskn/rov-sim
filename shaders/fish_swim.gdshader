shader_type spatial;
render_mode specular_schlick_ggx;

uniform vec4 back_color : source_color = vec4(0.18, 0.28, 0.22, 1.0);
uniform vec4 belly_color : source_color = vec4(0.76, 0.80, 0.72, 1.0);
uniform vec4 stripe_color : source_color = vec4(0.86, 0.34, 0.16, 1.0);
uniform float swim_speed : hint_range(1.0, 18.0) = 9.5;
uniform float swim_amp : hint_range(0.0, 0.12) = 0.028;

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
	// Tail (+Z) undulates strongly while nose (-Z) stays relatively steady
	float tail_w = clamp((VERTEX.z + 0.14) / 0.28, 0.0, 1.0);
	float phase = float(INSTANCE_ID) * 1.73;
	float wave = sin(TIME * swim_speed + phase - VERTEX.z * 16.0);
	VERTEX.x += wave * swim_amp * tail_w * tail_w;
}

void fragment() {
	float dorsal_t = smoothstep(-0.04, 0.045, local_pos.y);
	vec3 col = mix(belly_color.rgb, back_color.rgb, dorsal_t);
	// Subtle vertical tiger stripes & iridescent scale sheen
	float stripe = smoothstep(0.55, 0.88, sin(local_pos.z * 78.0));
	col = mix(col, stripe_color.rgb, stripe * 0.45 * dorsal_t);
	ALBEDO = col;
	METALLIC = 0.48;
	ROUGHNESS = 0.24;
}
