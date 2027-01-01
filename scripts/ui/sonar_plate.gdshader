shader_type canvas_item;
render_mode unshaded;

float signal_at(vec4 s) {
	return (0.5 + dot(s.rgb, vec3(0.23, 0.55, 0.22))) * s.a;
}

void fragment() {
	vec2 d = TEXTURE_PIXEL_SIZE * 2.0;
	float gx = signal_at(texture(TEXTURE,UV+vec2(d.x,0.0))) - signal_at(texture(TEXTURE,UV-vec2(d.x,0.0)));
	float gy = signal_at(texture(TEXTURE,UV+vec2(0.0,d.y))) - signal_at(texture(TEXTURE,UV-vec2(0.0,d.y)));
	float edge = smoothstep(0.04,0.47,length(vec2(gx,gy)));
	COLOR = vec4(0.4,0.87,1.0, min(1.0,edge + 0.19 * signal_at(texture(TEXTURE,UV))));
}
