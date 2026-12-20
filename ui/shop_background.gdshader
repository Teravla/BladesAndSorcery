shader_type canvas_item;

// Center the counter in the opening between the two panels.
void fragment() {
	vec2 sample_uv = UV + vec2(0.19, 0.0);
	float edge = smoothstep(0.78, 0.99, sample_uv.x);
	COLOR = mix(texture(TEXTURE, sample_uv), vec4(0.027, 0.043, 0.063, 1.0), edge);
}
