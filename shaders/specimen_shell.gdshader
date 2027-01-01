shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled, fog_disabled;

// A pale outline in front of the active anatomy. Opaque tissues still
// write depth normally and remain fully lit during rotation and scrubbing.
void fragment() {
	float edge = pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 2.45);
	vec3 tint = mix(vec3(0.18, 0.41, 0.64), vec3(0.54, 0.90, 1.0), edge);
	ALBEDO = OUTPUT_IS_SRGB ? tint : pow(tint, vec3(2.2));
	ALPHA = 0.052 + 0.52 * edge;
}
