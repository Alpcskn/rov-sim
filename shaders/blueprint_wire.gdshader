shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque, blend_mix;

uniform vec4 line_color : source_color = vec4(0.32, 0.88, 1.0, 1.0);
uniform vec4 fill_color : source_color = vec4(0.05, 0.24, 0.36, 0.42);
uniform float fresnel_power : hint_range(0.5, 6.0) = 2.0;
uniform float grid_scale : hint_range(4.0, 80.0) = 26.0;
uniform float edge_boost : hint_range(0.5, 4.0) = 1.65;

varying vec3 v_local_pos;
varying vec3 v_local_nrm;

void vertex() {
	v_local_pos = VERTEX;
	v_local_nrm = normalize(NORMAL);
}

void fragment() {
	// Crisp Fresnel holographic silhouette rim
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float rim = pow(clamp(1.0 - ndv, 0.0, 1.0), fresnel_power) * edge_boost;

	// Subtle local-space engineering contour lines (works on ANY GLB or custom STEP CAD mesh!)
	vec3 g = abs(fract(v_local_pos * grid_scale - 0.5) - 0.5) / max(fwidth(v_local_pos * grid_scale), vec3(0.0008));
	float grid_x = 1.0 - clamp(min(g.y, g.z), 0.0, 1.0);
	float grid_y = 1.0 - clamp(min(g.x, g.z), 0.0, 1.0);
	float grid_z = 1.0 - clamp(min(g.x, g.y), 0.0, 1.0);
	vec3 an = abs(v_local_nrm);
	float contour = grid_x * an.x + grid_y * an.y + grid_z * an.z;
	contour = clamp(contour * 0.55, 0.0, 0.75);

	// Fine sharp crease highlight from normal derivative (approximates CAD edge lines)
	float crease = clamp((length(fwidth(NORMAL)) - 0.055) * 4.5, 0.0, 1.0);

	float line_mix = clamp(max(max(rim, contour * 0.85), crease * 0.95), 0.0, 1.0);
	vec3 col = mix(fill_color.rgb, line_color.rgb * 1.18, line_mix);
	float alpha = clamp(fill_color.a + line_mix * 0.72, 0.18, 0.98);

	ALBEDO = col;
	ALPHA = alpha;
}
