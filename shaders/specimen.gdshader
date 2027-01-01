shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, fog_disabled;

// Pigment is linear COLOR_0 exported by Blender. The studio moves with the
// viewer, so that a full turn exposes form on the back of the specimen too.
uniform vec3 light_tint = vec3(0.0);
uniform float gloss : hint_range(0.0,1.0) = 0.6;
uniform float metal : hint_range(0.0,1.0) = 0.0;

float lobe(vec3 n, vec3 axis, float softness, float stretch) {
    vec3 d = normalize(axis);
    vec3 u = normalize(cross(d, vec3(0.0, 1.0, 0.0)));
    vec3 v = cross(d, u);
    vec2 h = vec2(dot(n, u), dot(n, v) * stretch);
    return exp(-dot(h, h) * softness) * smoothstep(0.25, 0.9, dot(n,d));
}

void fragment() {
    vec3 n = normalize(NORMAL);
    vec3 dye = COLOR.rgb;
    float rim = pow(1.0 - clamp(dot(n, VIEW), 0.0, 1.0), 2.85);
    float key = max(dot(n,normalize(vec3(-0.65,0.78,1.0))),0.0);
    float fill = max(dot(n,normalize(vec3(0.62,-0.5,0.5))),0.0);
    vec3 color = dye * (vec3(0.31,0.28,0.40) + key*vec3(0.91,0.85,0.80) + fill*vec3(0.45,0.37,0.49));
    color += light_tint * 0.68;
    float sharpness = 21.0 + gloss * 82.0;
    vec3 refl = vec3(1.0,0.94,0.80) * (lobe(n,vec3(-0.43,0.45,1.0),sharpness,1.8)*.70 +
                                      lobe(n,vec3(-0.43,0.45,1.0),11.0,1.5)*.11);
    refl += vec3(0.38,0.87,1.00)*lobe(n,vec3(0.83,0.78,0.8),sharpness*.43,.56)*.58;
    refl += vec3(1.0,0.44,0.53)*lobe(n,vec3(-.2,-1.0,.58),sharpness*.44,1.8)*.53;
    refl += vec3(.87,.75,1.0)*lobe(n,vec3(.69,-.61,1.0),sharpness*1.24,2.1)*.34;
    color += refl * (0.25 + 0.88 * gloss + metal * 0.29);
    color += (vec3(.26,.26,.56) + dye*.63) * rim;
    color = max(vec3(0.0),color);
    // Compress just the highlights before output into an 8-bit SubViewport.
    color = mix(color, .76 + .24 * (1.0 - exp(-max(color-.76,vec3(0.0))/.24)),step(.76,color));
    ALBEDO = OUTPUT_IS_SRGB ? pow(color,vec3(1.0/2.2)) : color;
}
