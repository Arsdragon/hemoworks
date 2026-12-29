shader_type canvas_item;
// Light follows the branching vessels in the key art. Keep the silhouette stationary.
uniform float t = 0.0;
uniform float reveal = 1.0;
uniform vec2 rect_size = vec2(1600.0, 900.0);
uniform bool portrait = false;
uniform float high_contrast = 0.0;
varying vec2 screen_coord;

void vertex() {
	screen_coord = VERTEX / max(vec2(1.), rect_size);
}

float point_seed(vec2 cell) {
	vec3 p = fract(vec3(cell.xyx) * vec3(.1031, .1030, .0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void fragment() {
	vec3 ink = vec3(.022, .023, .079);
	vec3 c = texture(TEXTURE, UV).rgb;
	vec2 uv = screen_coord;
	float column = 1.0 - smoothstep(0.18, 0.415, uv.x);
	vec2 d = (UV - vec2(.509, .419)) * vec2(1.78, 1.0);
	float distance_from_heart = length(d);
	float phase = fract(1.14 * t - distance_from_heart * .93);
	float beat = pow(1.0 - phase, 6.0) + .42 * pow(1.0 - abs(phase - .235), 27.0);
	float glint = smoothstep(.5, .97, c.r) * smoothstep(.12, .6, c.g);
	c += glint * vec3(.105, .085, .038) * beat;
	c += vec3(.095, .024, .006) * beat * (1. - smoothstep(.02, .36, distance_from_heart));
	// Slow dust motes cross the light, without scrolling the artwork or affecting the UI.
	vec2 field = uv * vec2(18., 11.) + vec2(-.2, .19) * t;
	vec2 id = floor(field);
	float n = point_seed(id);
	vec2 p = fract(field) - .18 - .64 * vec2(n, fract(n * 28.6));
	float twinkle = pow(.5 + .5 * sin(5.9 * n + t * (1. + n)), 3.);
	float dust = (1. - smoothstep(.006, .021, length(p))) + .12 * (1. - smoothstep(.025, .11, length(p)));
	c += mix(vec3(.18, .69, .97), vec3(1., .76, .4), n) * dust * twinkle;
	c = mix(c, ink, column * (.30 + high_contrast * .45));
	float fade = portrait ? (1.0 - smoothstep(.44, 1., uv.y)) : 1.0;
	COLOR = vec4(c, reveal * fade);
}
