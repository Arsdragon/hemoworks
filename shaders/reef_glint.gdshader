shader_type canvas_item;
render_mode unshaded;

// Light travels through a colony, picking out scattered translucent tips.
uniform float t;
uniform float pulse;
varying vec2 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	float sparkle = 0.5 + 0.5 * sin(world.x * 0.047 + world.y * 0.026 + t * 1.2);
	float lum = dot(COLOR.rgb, vec3(0.4, 0.4, 0.2));
	vec3 shine = vec3(1.0, 0.89, 0.69) * smoothstep(0.56, 0.91, lum) * (0.11 * pulse + 0.26 * sparkle);
	COLOR.rgb = COLOR.rgb * (0.80 + 0.19 * sparkle) + shine;
}
