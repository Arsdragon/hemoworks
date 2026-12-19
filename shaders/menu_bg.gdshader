shader_type canvas_item;
// Main-menu backdrop: dark plum space with slowly drifting bioluminescent cells,
// tiny drifting plankters and a soft pink heart glow (~70 bpm) on the right side.
// Calm and subtle: no hard edges, everything is a soft pastel halo.

uniform vec2 viewport_size = vec2(1600.0, 900.0);
uniform float time_s = 0.0;
uniform float beat_clock = 0.0;
uniform float high_contrast = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
			mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	float aspect = viewport_size.x / max(viewport_size.y, 1.0);
	vec2 p = (UV - vec2(0.5)) * vec2(aspect, 1.0);
	float t = time_s;

	// ------------------------------------------------------------- space
	vec3 col = mix(vec3(0.042, 0.028, 0.082), vec3(0.105, 0.052, 0.155), UV.y);
	col += vec3(0.030, 0.014, 0.030) * smoothstep(0.45, 1.0, UV.x);
	float n1 = vnoise(p * 1.6 + vec2(t * 0.012, -t * 0.009));
	float n2 = vnoise(p * 3.4 - vec2(t * 0.020, t * 0.014));
	col += vec3(0.055, 0.030, 0.085) * smoothstep(0.38, 0.95, n1 * 0.62 + n2 * 0.46);

	// ------------------------------------------------- low drifting cells
	float cell = 0.17;
	vec2 gcell = p / cell;
	vec2 gi = floor(gcell);
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 id = gi + vec2(float(i), float(j));
			vec2 h = hash22(id + 11.3);
			float pick = hash12(id + 4.7);
			if (pick > 0.52) {
				continue;
			}
			vec2 c = (id + 0.16 + 0.68 * h) * cell;
			c += vec2(sin(t * 0.13 + h.x * 31.0), cos(t * 0.11 + h.y * 27.0)) * 0.034;
			float r = (0.013 + 0.048 * h.x) * (0.75 + 0.55 * hash12(id + 9.1));
			float d = length(p - c);
			vec3 tint;
			if (h.y < 0.34) {
				tint = vec3(0.96, 0.55, 0.66);          // coral pink
			} else if (h.y < 0.68) {
				tint = vec3(0.45, 0.92, 0.86);          // turquoise
			} else {
				tint = vec3(0.72, 0.66, 1.0);           // lavender
			}
			float halo = 1.0 - smoothstep(r * 0.65, r * 3.0, d);
			float core = 1.0 - smoothstep(r * 0.72, r, d);
			float rim = 1.0 - smoothstep(0.0, 0.008, abs(d - r * 0.92));
			col += tint * halo * 0.095;
			col += tint * core * 0.085;
			col += tint * rim * 0.30;
		}
	}

	// ------------------------------------------------- tiny drifting motes
	float mote = 0.046;
	vec2 smote = p / mote;
	vec2 si = floor(smote);
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 id = si + vec2(float(i), float(j));
			vec2 h = hash22(id + 71.7);
			if (hash12(id + 3.3) > 0.34) {
				continue;
			}
			vec2 c = (id + 0.14 + 0.72 * h) * mote;
			c += vec2(cos(t * 0.09 + h.y * 20.0), sin(t * 0.07 + h.x * 18.0)) * 0.018;
			float d = length(p - c);
			float tw = 0.55 + 0.45 * sin(t * 0.9 + h.x * 40.0);
			float a = 1.0 - smoothstep(0.0, 0.005 + 0.006 * h.y, d);
			col += vec3(0.78, 0.86, 1.0) * a * tw * 0.50;
		}
	}

	// ----------------------------------------------------- heart glow (70 bpm)
	float bt = fract(beat_clock);
	float lub = exp(-pow((bt - 0.055) / 0.075, 2.0));
	float dub = exp(-pow((bt - 0.255) / 0.105, 2.0));
	float pulse = clamp(lub + 0.60 * dub, 0.0, 1.0);

	vec2 hp = vec2(aspect * 0.16, 0.01);
	float hd = length((p - hp) * vec2(1.0, 1.08));
	float halo = 1.0 - smoothstep(0.02, 0.34, hd);
	float core = 1.0 - smoothstep(0.0, 0.13, hd);
	col += vec3(1.0, 0.36, 0.52) * halo * (0.13 + 0.30 * pulse);
	col += vec3(1.0, 0.68, 0.74) * core * (0.09 + 0.20 * pulse);
	// two soft lobes make the glow read as a heart without drawing a hard shape
	float lobe = (1.0 - smoothstep(0.0, 0.055, length(p - hp - vec2(-0.048, 0.028))))
			+ (1.0 - smoothstep(0.0, 0.055, length(p - hp - vec2(0.048, 0.028))));
	col += vec3(1.0, 0.55, 0.63) * lobe * (0.035 + 0.10 * pulse);
	// faint ring drifting out on every other beat
	float rt = fract(beat_clock * 0.5);
	float rr = rt * 0.50;
	col += vec3(1.0, 0.45, 0.58) * (1.0 - smoothstep(0.0, 0.012, abs(hd - rr))) * (1.0 - rt) * 0.085;

	// ------------------------------------------------------------- finishing
	col *= 1.0 - 0.38 * smoothstep(0.42, 1.22, length(p));
	col += (hash12(UV * viewport_size) - 0.5) * 0.012;
	if (high_contrast > 0.5) {
		col = mix(vec3(dot(col, vec3(0.3, 0.59, 0.11))), col, 1.35);
	}
	COLOR = vec4(clamp(col, vec3(0.0), vec3(1.0)), 1.0);
}
