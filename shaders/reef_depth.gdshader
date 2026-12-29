shader_type canvas_item;
render_mode unshaded;

// A single static painting drifts with the CAMERA. A second, nearer layer
// of suspended plankton has its own parallax and is drawn procedurally.
// The direction of the composition follows the long axis of the phone.
uniform sampler2D basin : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 camera_offset = vec2(0.0);
uniform vec2 aspect = vec2(1.0);
uniform vec3 glint : source_color = vec3(0.71, 0.94, 1.0);
uniform float clock_sec = 0.0;
uniform float heartbeat = 0.0;
uniform float contrast = 0.0;
uniform float light_level = 1.0;

vec3 random_cell(vec2 coord) {
	vec3 q = fract(vec3(coord.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yxz + 31.32);
	return fract((q.xxy + q.yzz) * q.zyx);
}

vec3 floaters(vec2 uv, float t, float depth) {
	vec2 field = uv * depth + vec2(t * 0.067, t * 0.137);
	vec2 tile = floor(field);
	vec3 seed = random_cell(tile);
	vec2 offset = seed.xy * 0.63 + 0.185;
	offset.x += 0.095 * sin(t * 0.83 + seed.y * 6.283185);
	vec2 diff = fract(field) - offset;
	float d = length(diff);
	float twinkle = 0.59 + 0.41 * sin(t + seed.z * 57.0);
	float core = 1.0 - smoothstep(0.0, 0.018 + seed.z * 0.026, d);
	float halo = 1.0 - smoothstep(0.0, 0.14, d);
	float light = core * 0.79 + halo * halo * 0.48;
	if (seed.z > 0.91 && depth < 10.0) {
		// Small hollow globules, bright on the lit edge only.
		float radius = 0.048 + 0.067 * seed.x;
		float rim = 1.0 - smoothstep(0.001, 0.013, abs(d - radius));
		float shine = 1.0 - smoothstep(0.0, 0.028, length(diff + vec2(0.48, 0.61) * radius));
		light = (0.25 - diff.y * 1.9) * rim + shine + halo * 0.15;
	}
	return mix(glint, vec3(1.0, 0.74, 0.65), seed.x) * light * twinkle * smoothstep(0.37, 0.86, seed.z);
}

void fragment() {
	vec2 centered = UV - 0.5;
	vec2 scene = (centered * aspect + camera_offset) * 0.911;
	if (SCREEN_PIXEL_SIZE.x > SCREEN_PIXEL_SIZE.y) {
		scene = vec2(scene.y, -scene.x);
	}
	vec3 paint = texture(basin, scene + 0.5).rgb;
	vec3 ink = vec3(0.022, 0.022, 0.084);
	float shimmer = 0.5 + 0.5 * sin(scene.x * 17.0 + scene.y * 9.0 + clock_sec * 0.31);
	vec3 color = ink + paint * (0.61 + 0.055 * shimmer + heartbeat * 0.032) * light_level;
	vec2 p = centered * max(vec2(1.0), SCREEN_PIXEL_SIZE.yx / SCREEN_PIXEL_SIZE);
	color += floaters(p + camera_offset * 1.8, clock_sec * 0.36, 16.0) * 0.42;
	color += floaters(p + camera_offset * 2.85, clock_sec, 7.0) * 0.52;
	color *= 1.0 - 0.27 * smoothstep(0.42, 0.7, length(centered));
	COLOR = vec4(mix(color, ink, 0.78 * contrast), 1.0);
}
