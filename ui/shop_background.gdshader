shader_type canvas_item;

uniform float shift = 0.0;

void fragment() {
	vec2 sample_uv = UV - vec2(shift, 0.0);
	float edge = smoothstep(0.0, 0.16, sample_uv.x);
	COLOR = mix(vec4(0.027, 0.043, 0.063, 1.0), texture(TEXTURE, sample_uv), edge);
}
