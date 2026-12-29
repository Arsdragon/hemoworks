shader_type canvas_item;
render_mode unshaded;

// R silhouette, G remaining food, B infection, A cartilage. Single source for
// both monitor sizes. The pattern lives in grid space and never moves on zoom.
uniform sampler2D cells : filter_linear, repeat_disable;
uniform vec2 grid_size;
uniform vec3 tissue : source_color = vec3(1.0, 0.65, 0.63);
uniform vec3 rim_hue : source_color;
uniform int lens = 0;
uniform bool mini = false;
uniform bool contrast = false;

// Distance to a rounded hexagonal membrane using two offset lattices.
float membrane(vec2 p) {
	vec2 step_size = vec2(1.0, 1.73205);
	vec2 a = mod(p, step_size) - step_size * 0.5;
	vec2 b = mod(p + step_size * 0.5, step_size) - step_size * 0.5;
	vec2 h = abs(dot(a, a) < dot(b, b) ? a : b);
	return max(h.x, dot(h, vec2(0.5, 0.866025)));
}

void fragment() {
	vec2 p = UV * grid_size;
	vec2 drift = vec2(sin(p.y * 0.86 + p.x * 0.55), cos(p.x * 0.84 - p.y * 0.52));
	vec2 coord = UV + 0.075 * drift / grid_size;
	vec4 mask = texture(cells, coord);
	float inside = smoothstep(0.34, 0.59, mask.r);
	float rim = 1.0 - smoothstep(0.48, 0.98, mask.r);
	float warm = 0.5 + 0.22 * sin(p.x * 0.24 + p.y * 0.16) + 0.22 * sin(p.y * 0.37 - p.x * 0.12);
	vec3 base = mix(tissue * 0.87, mix(tissue, vec3(1.0,0.96,0.97), 0.42), warm);
	if (lens == 1) {
		base = mix(vec3(0.10,0.19,0.31), vec3(0.20,0.38,0.48), warm);
	}
	if (lens == 2) {
		base = mix(vec3(0.27,0.18,0.33), vec3(0.53,0.31,0.42), warm);
	}
	if (!mini && !contrast) {
		float d = membrane((p + drift * 0.18) * 0.78);
		base += 0.038 * (1.0 - smoothstep(0.0, 0.44, d));
		base -= 0.064 * smoothstep(0.37,0.49,d);
		base += 0.075 * smoothstep(0.445, 0.5, d);
	}
	float food = smoothstep(0.12, 0.85, mask.g);
	vec3 honey = mix(vec3(1.0,0.47,0.12),vec3(1.0,0.88,0.28),mask.g);
	base = mix(base, honey, food * (lens == 1 ? 0.19 : (lens == 0 && !mini ? 0.30 : 0.83)));
	base = mix(base, vec3(0.21,0.07,0.39), smoothstep(0.035,0.88,mask.b) * (lens == 0 ? 1.0 : 0.54));
	base = mix(base, vec3(0.075,0.073,0.175), smoothstep(0.14,0.70,mask.a));
	base += vec3(0.17,0.25,0.23) * rim;
	if (contrast && lens != 0) {
		base *= 0.78;
	}
	vec3 contour = lens == 1 ? vec3(0.32,0.95,0.98) : rim_hue;
	vec3 ink = mix(contour, base, inside);
	COLOR = vec4(ink, smoothstep(0.0,0.41,mask.r));
}
