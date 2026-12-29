shader_type canvas_item;
render_mode unshaded;

// Only the patch of the real world under the active finger is copied.
// A second camera would redraw every enemy and organ while dragging.
uniform sampler2D field : hint_screen_texture, filter_linear, repeat_disable;
uniform vec2 focus;
uniform vec2 span;
uniform float mark_size;
uniform vec3 ink : source_color;
uniform float steady = 0.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float px = max(fwidth(p.x), 0.002);
	float trim = 1.0 - smoothstep(0.94 - px, 0.94 + px, r);
	vec2 at = focus + 0.5 * span * p;
	vec3 color = texture(field, clamp(at, vec2(0.0), vec2(1.0))).rgb;
	if (at.x < 0.0 || at.x > 1.0 || at.y < 0.0 || at.y > 1.0) {
		color = vec3(0.045, 0.066, 0.14);
	}
	// Four elbows point at the exact cell used on finger release. Their
	// centre is left unobstructed, with a second ink for bright areas.
	vec2 q = abs(p) - mark_size;
	float d = abs(max(q.x, q.y));
	float ends = smoothstep(-0.15, -0.105, min(q.x, q.y));
	float leg = (1.0 - smoothstep(px * 0.46, 1.2 * px, d)) * ends;
	float shadow = (1.0 - smoothstep(1.32 * px, 2.1 * px, d)) * ends;
	color = mix(color, vec3(0.022, 0.027, 0.097), shadow);
	color = mix(color, vec3(1.0, 0.99, 0.9), leg);
	// A glass bead around an undistorted window. Subtle inner shade.
	float inset = smoothstep(0.73, 0.91, r);
	color *= 1.0 - 0.37 * inset;
	float ridge = 1.0 - smoothstep(0.012, 0.021 + px, abs(r - 0.885));
	vec3 lip = mix(ink * 0.71, vec3(1.0), clamp(-p.y * 0.54 - p.x * 0.34 + 0.25, 0.0, 1.0));
	color = mix(color, vec3(0.027, 0.026, 0.096), smoothstep(0.83, 0.86, r));
	color = mix(color, lip, ridge);
	float glint = 1.0 - smoothstep(0.0, 0.059, length(p + vec2(0.53, 0.697)));
	color = mix(color, vec3(1.0), glint);
	COLOR = vec4(color, trim * steady);
}
