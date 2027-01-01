shader_type canvas_item;
varying vec2 local;
void vertex() {
	local = VERTEX;
}
void fragment() {
	float h = clamp((local.y - 16.0) / 119.0, 0.0, 1.0);
	float crest = .49 + .018 * sin(local.x * .05) + .01 * cos(local.x * .12);
	vec3 sky = mix(vec3(.56,.80,.94),vec3(1.0),smoothstep(.0,.44,h));
	vec3 ocean = mix(vec3(.05,.38,.51),vec3(.74,.95,1.0),smoothstep(.5,1.05,h));
	vec3 metal = mix(sky,ocean,smoothstep(crest-.01,crest+.01,h));
	metal += .045*cos(local.x*.18+h*9.0) + .035*sin(local.y*3.0);
	COLOR.rgb *= metal;
}
