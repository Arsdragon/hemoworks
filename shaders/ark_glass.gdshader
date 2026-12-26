shader_type canvas_item;
render_mode unshaded;
uniform sampler2D scene : hint_screen_texture, filter_linear_mipmap, repeat_disable;

void fragment() {
	vec3 under = textureLod(scene, SCREEN_UV, 1.7).rgb;
	float edge = smoothstep(0.15, 0.7, distance(SCREEN_UV, vec2(0.5)));
	vec3 tint = mix(under, vec3(0.024, 0.034, 0.105), 0.58 + 0.21 * edge);
	COLOR = vec4(tint, COLOR.a);
}
