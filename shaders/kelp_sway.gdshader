shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform vec4 kelp_base_color : source_color = vec4(0.24, 0.34, 0.26, 1.0);
uniform vec4 kelp_tip_color : source_color = vec4(0.36, 0.50, 0.38, 1.0);
uniform vec3 current_vec = vec3(0.2, 0.0, 0.0);
uniform float sway_strength : hint_range(0.0, 0.8) = 0.24;

varying float v_height;
varying vec2 v_uv;

void vertex() {
	v_uv = UV;
	v_height = clamp(1.0 - UV.y, 0.0, 1.0);
	float taper = sin(clamp(v_height * 0.88 + 0.10, 0.05, 0.99) * PI);
	float ruffle = sin(v_height * 18.0 + TIME * 2.0) * 0.025;
	VERTEX.x *= max(0.14, taper);
	VERTEX.z += ruffle * (UV.x - 0.5);

	vec3 wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = TIME * 1.75 + wpos.x * 0.65 + wpos.z * 0.55 + VERTEX.y * 1.3;
	float bend = v_height * v_height;
	vec3 local_cur = (inverse(MODEL_MATRIX) * vec4(current_vec, 0.0)).xyz;
	VERTEX.x += (sin(phase) * sway_strength + local_cur.x * 0.52) * bend;
	VERTEX.z += (cos(phase * 0.82) * sway_strength * 0.72 + local_cur.z * 0.52) * bend;
}

void fragment() {
	float center_rib = exp(-pow((v_uv.x - 0.5) * 7.0, 2.0));
	vec3 col = mix(kelp_base_color.rgb, kelp_tip_color.rgb, v_height);
	col += vec3(0.08, 0.12, 0.08) * center_rib;
	ALBEDO = col;
	ROUGHNESS = 0.62;
	METALLIC = 0.02;
}
